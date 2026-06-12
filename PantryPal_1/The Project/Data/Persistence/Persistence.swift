//
//  Persistence.swift
//  PantryPal · Data/Persistence  (iOS ADAPTER — SwiftData)
//
//  Entities are deliberately flat and scalar-typed (Decision #3): every
//  property below is a TEXT/INT/REAL/BLOB-compatible column, so the schema
//  transposes directly to SQLite for the Windows port. Complex values
//  (recipe arrays) are stored as JSON strings rather than relationships.
//
//  Mapping discipline: SwiftData @Model classes NEVER leave this file.
//  Repositories translate to/from the pure domain structs at the boundary.
//

import Foundation
import SwiftData

// MARK: - Entities

@Model
final class PantryItemEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var normalizedKey: String          // indexed dedupe key
    var categoryRaw: String
    var sourceRaw: String
    var isExpiringSoon: Bool
    var addedAt: Date

    init(from item: PantryItem) {
        self.id = item.id
        self.name = item.name
        self.normalizedKey = item.normalizedKey
        self.categoryRaw = item.category.rawValue
        self.sourceRaw = item.source.rawValue
        self.isExpiringSoon = item.isExpiringSoon
        self.addedAt = item.addedAt
    }

    func toDomain() -> PantryItem {
        PantryItem(
            id: id, name: name,
            category: IngredientCategory(rawValue: categoryRaw) ?? .other,
            source: ItemSource(rawValue: sourceRaw) ?? .manual,
            isExpiringSoon: isExpiringSoon, addedAt: addedAt
        )
    }
}

@Model
final class RecipeEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var cuisine: String
    var minutes: Int
    var calories: Int
    var proteinGrams: Int
    var servings: Int
    var difficultyRaw: String
    var ingredientsJSON: String        // JSON-encoded [String] → SQLite TEXT
    var stepsJSON: String
    var isAIGenerated: Bool
    var createdAt: Date

    init(from r: Recipe) {
        self.id = r.id
        self.name = r.name
        self.cuisine = r.cuisine
        self.minutes = r.minutes
        self.calories = r.calories
        self.proteinGrams = r.proteinGrams
        self.servings = r.servings
        self.difficultyRaw = r.difficulty.rawValue
        self.ingredientsJSON = JSONColumn.encode(r.ingredients)
        self.stepsJSON = JSONColumn.encode(r.steps)
        self.isAIGenerated = r.isAIGenerated
        self.createdAt = r.createdAt
    }

    func toDomain() -> Recipe {
        Recipe(
            id: id, name: name, cuisine: cuisine, minutes: minutes,
            calories: calories, proteinGrams: proteinGrams, servings: servings,
            difficulty: Recipe.Difficulty(rawValue: difficultyRaw) ?? .easy,
            ingredients: JSONColumn.decode(ingredientsJSON),
            steps: JSONColumn.decode(stepsJSON),
            isAIGenerated: isAIGenerated, createdAt: createdAt
        )
    }
}

@Model
final class MealPlanEntity {
    @Attribute(.unique) var id: UUID
    var title: String
    var daysJSON: String               // whole-plan JSON blob — plans are read/replaced atomically
    var createdAt: Date

    init(from plan: MealPlan) {
        self.id = plan.id
        self.title = plan.title
        self.daysJSON = JSONColumn.encode(plan.days)
        self.createdAt = plan.createdAt
    }

    func toDomain() -> MealPlan {
        MealPlan(id: id, title: title, days: JSONColumn.decode(daysJSON), createdAt: createdAt)
    }
}

@Model
final class ProfileEntity {
    @Attribute(.unique) var id: String     // singleton row, id == "profile"
    var dietRaw: String
    var allergiesJSON: String
    var dislikesJSON: String

    init(from p: DietaryProfile) {
        self.id = "profile"
        self.dietRaw = p.diet.rawValue
        self.allergiesJSON = JSONColumn.encode(p.allergies)
        self.dislikesJSON = JSONColumn.encode(p.dislikes)
    }

    func apply(_ p: DietaryProfile) {
        dietRaw = p.diet.rawValue
        allergiesJSON = JSONColumn.encode(p.allergies)
        dislikesJSON = JSONColumn.encode(p.dislikes)
    }

    func toDomain() -> DietaryProfile {
        DietaryProfile(
            diet: DietType(rawValue: dietRaw) ?? .none,
            allergies: JSONColumn.decode(allergiesJSON),
            dislikes: JSONColumn.decode(dislikesJSON)
        )
    }
}

enum JSONColumn {
    static func encode<T: Encodable>(_ value: T) -> String {
        (try? String(data: JSONEncoder().encode(value), encoding: .utf8)) ?? "[]"
    }
    static func decode<T: Decodable>(_ json: String) -> T where T: ExpressibleByArrayLiteral {
        (try? JSONDecoder().decode(T.self, from: Data(json.utf8))) ?? []
    }
}

// MARK: - Stack

enum SwiftDataStack {
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema([
            PantryItemEntity.self, RecipeEntity.self, MealPlanEntity.self, ProfileEntity.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A corrupt store on launch is unrecoverable in-place; fall back
            // to memory so the app still opens, and surface telemetry here.
            return try! ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
            )
        }
    }
}

// MARK: - Repositories
// @ModelActor gives each repository its own serial executor + context,
// keeping SwiftData access off the main thread and thread-safe.

@ModelActor
actor SwiftDataPantryRepository: PantryRepositoryProtocol {
    func allItems() async throws -> [PantryItem] {
        let descriptor = FetchDescriptor<PantryItemEntity>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)])
        return try modelContext.fetch(descriptor).map { $0.toDomain() }
    }

    func upsert(_ items: [PantryItem]) async throws {
        let keys = Set(items.map(\.normalizedKey))
        let existing = try modelContext.fetch(FetchDescriptor<PantryItemEntity>())
            .filter { keys.contains($0.normalizedKey) }
        let existingKeys = Set(existing.map(\.normalizedKey))
        for item in items where !existingKeys.contains(item.normalizedKey) {
            modelContext.insert(PantryItemEntity(from: item))
        }
        try modelContext.save()
    }

    func delete(ids: [UUID]) async throws {
        let idSet = Set(ids)
        let victims = try modelContext.fetch(FetchDescriptor<PantryItemEntity>())
            .filter { idSet.contains($0.id) }
        victims.forEach { modelContext.delete($0) }
        try modelContext.save()
    }

    func setExpiringSoon(_ flag: Bool, id: UUID) async throws {
        let descriptor = FetchDescriptor<PantryItemEntity>(predicate: #Predicate { $0.id == id })
        guard let entity = try modelContext.fetch(descriptor).first else { return }
        entity.isExpiringSoon = flag
        try modelContext.save()
    }
}

@ModelActor
actor SwiftDataRecipeRepository: RecipeRepositoryProtocol {
    func savedRecipes() async throws -> [Recipe] {
        let descriptor = FetchDescriptor<RecipeEntity>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return try modelContext.fetch(descriptor).map { $0.toDomain() }
    }

    func save(_ recipe: Recipe) async throws {
        let rid = recipe.id
        let exists = try modelContext.fetch(
            FetchDescriptor<RecipeEntity>(predicate: #Predicate { $0.id == rid })
        ).first
        guard exists == nil else { return }
        modelContext.insert(RecipeEntity(from: recipe))
        try modelContext.save()
    }

    func delete(id: UUID) async throws {
        let descriptor = FetchDescriptor<RecipeEntity>(predicate: #Predicate { $0.id == id })
        try modelContext.fetch(descriptor).forEach { modelContext.delete($0) }
        try modelContext.save()
    }
}

@ModelActor
actor SwiftDataMealPlanRepository: MealPlanRepositoryProtocol {
    func currentPlan() async throws -> MealPlan? {
        let descriptor = FetchDescriptor<MealPlanEntity>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return try modelContext.fetch(descriptor).first?.toDomain()
    }

    func save(_ plan: MealPlan) async throws {
        // Single active plan: replace any previous plan(s).
        try modelContext.fetch(FetchDescriptor<MealPlanEntity>()).forEach { modelContext.delete($0) }
        modelContext.insert(MealPlanEntity(from: plan))
        try modelContext.save()
    }

    func deletePlan(id: UUID) async throws {
        let descriptor = FetchDescriptor<MealPlanEntity>(predicate: #Predicate { $0.id == id })
        try modelContext.fetch(descriptor).forEach { modelContext.delete($0) }
        try modelContext.save()
    }

    func deleteDay(planID: UUID, dayID: UUID) async throws {
        let descriptor = FetchDescriptor<MealPlanEntity>(predicate: #Predicate { $0.id == planID })
        guard let entity = try modelContext.fetch(descriptor).first else { return }
        var plan = entity.toDomain()
        plan.days.removeAll { $0.id == dayID }
        entity.daysJSON = JSONColumn.encode(plan.days)
        try modelContext.save()
    }
}

@ModelActor
actor SwiftDataProfileRepository: ProfileRepositoryProtocol {
    func dietaryProfile() async throws -> DietaryProfile {
        try modelContext.fetch(FetchDescriptor<ProfileEntity>()).first?.toDomain() ?? .default
    }

    func save(_ profile: DietaryProfile) async throws {
        if let existing = try modelContext.fetch(FetchDescriptor<ProfileEntity>()).first {
            existing.apply(profile)
        } else {
            modelContext.insert(ProfileEntity(from: profile))
        }
        try modelContext.save()
    }
}
