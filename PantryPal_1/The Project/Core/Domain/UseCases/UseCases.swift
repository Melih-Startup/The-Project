//
//  UseCases.swift
//  PantryPalKit · Core/Domain/UseCases
//
//  PURE SWIFT. Use cases own the *business rules*; ViewModels own UI state.
//  Each is a small, testable orchestrator over the service protocols.
//

import Foundation

// MARK: - Instant Snack Mode (free tier, metered at 3/day)

public struct InstantSnackUseCase: Sendable {
    private let vision: VisionServicing
    private let recipes: RecipeGenerating
    private let entitlements: EntitlementProviding
    private let meter: UsageMetering
    private let profileRepo: ProfileRepositoryProtocol

    public init(vision: VisionServicing,
                recipes: RecipeGenerating,
                entitlements: EntitlementProviding,
                meter: UsageMetering,
                profileRepo: ProfileRepositoryProtocol) {
        self.vision = vision
        self.recipes = recipes
        self.entitlements = entitlements
        self.meter = meter
        self.profileRepo = profileRepo
    }

    /// Photo → ingredients. Cheap step; not metered.
    public func detect(from jpegData: Data) async throws -> [DetectedIngredient] {
        let found = try await vision.detectIngredients(in: jpegData)
        guard !found.isEmpty else { throw PantryPalError.visionNoIngredientsFound }
        return found
    }

    /// Ingredients → one recipe. This is the metered, gated step.
    public func generate(from ingredients: [String]) async throws -> Recipe {
        let state = await entitlements.currentState()
        guard FeatureGate.instantSnack.isUnlocked(for: state) else {
            throw PantryPalError.quotaExhausted
        }
        if !state.isPremium { try meter.consume() }   // premium = unmetered
        let profile = (try? await profileRepo.dietaryProfile()) ?? .default
        return try await recipes.generateInstantRecipe(ingredients: ingredients, profile: profile)
    }
}

// MARK: - Haul Scan (premium): photo(s)/barcodes → merged pantry

public struct HaulScanUseCase: Sendable {
    private let vision: VisionServicing
    private let barcodeDB: BarcodeProductLookup
    private let recipes: RecipeGenerating
    private let pantryRepo: PantryRepositoryProtocol
    private let entitlements: EntitlementProviding

    public init(vision: VisionServicing,
                barcodeDB: BarcodeProductLookup,
                recipes: RecipeGenerating,
                pantryRepo: PantryRepositoryProtocol,
                entitlements: EntitlementProviding) {
        self.vision = vision
        self.barcodeDB = barcodeDB
        self.recipes = recipes
        self.pantryRepo = pantryRepo
        self.entitlements = entitlements
    }

    public func assertPremium() async throws {
        let state = await entitlements.currentState()
        guard FeatureGate.haulAndPlan.isUnlocked(for: state) else {
            throw PantryPalError.premiumRequired
        }
    }

    public func detect(from jpegData: Data) async throws -> [DetectedIngredient] {
        try await assertPremium()
        return try await vision.detectIngredients(in: jpegData)
    }

    /// Hybrid fallback chain (Decision #5):
    /// Open Food Facts → AI guess → nil (caller presents manual-entry sheet).
    public func resolveBarcode(_ barcode: String) async throws -> BarcodeProduct? {
        try await assertPremium()
        if let hit = try? await barcodeDB.lookup(barcode: barcode) { return hit }
        return try? await recipes.guessProduct(forBarcode: barcode, hintImage: nil)
    }

    /// Merge-with-dedupe (Decision #4): appends only names not already in
    /// the pantry, compared case/diacritic-insensitively. Returns what was
    /// actually added so the UI can toast "Added 7 items · 3 duplicates skipped".
    @discardableResult
    public func commit(_ reviewed: [DetectedIngredient]) async throws -> (added: [PantryItem], skipped: Int) {
        let existing = try await pantryRepo.allItems()
        let existingKeys = Set(existing.map(\.normalizedKey))

        var added: [PantryItem] = []
        var seenInBatch = Set<String>()
        var skipped = 0

        for det in reviewed {
            let candidate = PantryItem(name: det.name, category: det.category, source: .visionScan)
            let key = candidate.normalizedKey
            guard !key.isEmpty else { continue }
            if existingKeys.contains(key) || seenInBatch.contains(key) {
                skipped += 1
                continue
            }
            seenInBatch.insert(key)
            added.append(candidate)
        }
        if !added.isEmpty { try await pantryRepo.upsert(added) }
        return (added, skipped)
    }
}

// MARK: - Meal Plan generation (premium)

public struct MealPlanUseCase: Sendable {
    private let recipes: RecipeGenerating
    private let pantryRepo: PantryRepositoryProtocol
    private let planRepo: MealPlanRepositoryProtocol
    private let profileRepo: ProfileRepositoryProtocol
    private let entitlements: EntitlementProviding

    public static let dayRange = 1...7   // Decision #6

    public init(recipes: RecipeGenerating,
                pantryRepo: PantryRepositoryProtocol,
                planRepo: MealPlanRepositoryProtocol,
                profileRepo: ProfileRepositoryProtocol,
                entitlements: EntitlementProviding) {
        self.recipes = recipes
        self.pantryRepo = pantryRepo
        self.planRepo = planRepo
        self.profileRepo = profileRepo
        self.entitlements = entitlements
    }

    public func generate(days: Int) async throws -> MealPlan {
        let state = await entitlements.currentState()
        guard FeatureGate.haulAndPlan.isUnlocked(for: state) else {
            throw PantryPalError.premiumRequired
        }
        let clamped = min(max(days, Self.dayRange.lowerBound), Self.dayRange.upperBound)
        let pantry = try await pantryRepo.allItems()
        let profile = (try? await profileRepo.dietaryProfile()) ?? .default
        let plan = try await recipes.generateMealPlan(pantry: pantry, days: clamped, profile: profile)
        try await planRepo.save(plan)
        return plan
    }

    public func current() async throws -> MealPlan? { try await planRepo.currentPlan() }

    public func removeDay(planID: UUID, dayID: UUID) async throws {
        try await planRepo.deleteDay(planID: planID, dayID: dayID)   // no auto-deduct (Decision #6)
    }
}
