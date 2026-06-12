//
//  DomainModels.swift
//  PantryPalKit · Core/Domain/Models
//
//  PURE SWIFT — no SwiftUI, UIKit, SwiftData, or Combine imports.
//  Every type here is a value type, Codable, Sendable, and maps 1:1 to a
//  C# record / SQLite row for the future WinUI 3 port.
//

import Foundation

// MARK: - Pantry

/// A single pantry ingredient. Quantity-less by design (Decision #4):
/// presence is binary, priority is expressed via `isExpiringSoon`.
public struct PantryItem: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var category: IngredientCategory
    public var source: ItemSource
    /// User-toggled priority flag. Meal-plan prompts instruct the AI to
    /// consume these items first.
    public var isExpiringSoon: Bool
    public let addedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        category: IngredientCategory = .other,
        source: ItemSource = .manual,
        isExpiringSoon: Bool = false,
        addedAt: Date = .now
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = category
        self.source = source
        self.isExpiringSoon = isExpiringSoon
        self.addedAt = addedAt
    }

    /// Case/whitespace-insensitive identity used for haul-merge dedupe.
    public var normalizedKey: String {
        name.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .diacriticInsensitive, locale: .current)
    }
}

public enum IngredientCategory: String, Codable, CaseIterable, Sendable {
    case produce, protein, dairy, grain, pantry, spice, frozen, beverage, other

    public var displayName: String { rawValue.capitalized }
}

public enum ItemSource: String, Codable, Sendable {
    case manual          // typed by the user
    case visionScan      // extracted from a photo by the vision model
    case barcode         // resolved via Open Food Facts / AI fallback
}

// MARK: - Dietary Profile

public struct DietaryProfile: Codable, Hashable, Sendable {
    public var diet: DietType
    public var allergies: [String]
    public var dislikes: [String]

    public init(diet: DietType = .none, allergies: [String] = [], dislikes: [String] = []) {
        self.diet = diet
        self.allergies = allergies
        self.dislikes = dislikes
    }

    public static let `default` = DietaryProfile()

    /// Compact, deterministic string injected into AI prompts.
    public var promptDescriptor: String {
        var parts: [String] = []
        if diet != .none { parts.append("Diet: \(diet.rawValue)") }
        if !allergies.isEmpty { parts.append("STRICT allergies (never include): \(allergies.joined(separator: ", "))") }
        if !dislikes.isEmpty { parts.append("Avoid if possible: \(dislikes.joined(separator: ", "))") }
        return parts.isEmpty ? "No dietary restrictions." : parts.joined(separator: ". ")
    }
}

public enum DietType: String, Codable, CaseIterable, Sendable {
    case none, vegetarian, vegan, pescatarian, glutenFree = "gluten-free", dairyFree = "dairy-free"

    public var displayName: String {
        switch self {
        case .none: return "No preference"
        default: return rawValue.capitalized
        }
    }
}

// MARK: - Recipe

public struct Recipe: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var cuisine: String
    public var minutes: Int
    public var calories: Int
    public var proteinGrams: Int
    public var servings: Int
    public var difficulty: Difficulty
    public var ingredients: [String]
    public var steps: [String]
    public var isAIGenerated: Bool
    public var createdAt: Date

    public enum Difficulty: String, Codable, CaseIterable, Sendable {
        case easy, medium, hard
        public var displayName: String { rawValue.capitalized }
    }

    public init(
        id: UUID = UUID(),
        name: String,
        cuisine: String,
        minutes: Int,
        calories: Int,
        proteinGrams: Int,
        servings: Int,
        difficulty: Difficulty = .easy,
        ingredients: [String],
        steps: [String],
        isAIGenerated: Bool = true,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.cuisine = cuisine
        self.minutes = minutes
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.servings = servings
        self.difficulty = difficulty
        self.ingredients = ingredients
        self.steps = steps
        self.isAIGenerated = isAIGenerated
        self.createdAt = createdAt
    }

    /// How many of the user's pantry items this recipe touches — drives the
    /// "Uses N of your items" badge.
    public func matchCount(against pantry: [PantryItem]) -> Int {
        let keys = Set(pantry.map(\.normalizedKey))
        return ingredients.reduce(into: 0) { count, ingredient in
            let key = ingredient.lowercased()
            if keys.contains(where: { key.contains($0) || $0.contains(key) }) { count += 1 }
        }
    }
}

// MARK: - Meal Plan (Haul & Plan mode)

public struct MealPlan: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var days: [MealPlanDay]
    public let createdAt: Date

    public init(id: UUID = UUID(), title: String, days: [MealPlanDay], createdAt: Date = .now) {
        self.id = id
        self.title = title
        self.days = days
        self.createdAt = createdAt
    }
}

/// Dinner-only by product decision #6. The structure deliberately allows a
/// future `lunch`/`breakfast` extension without a schema migration.
public struct MealPlanDay: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var dayIndex: Int           // 1-based
    public var dinner: Recipe
    public var chefNote: String?       // e.g. "Uses your expiring spinach"

    public init(id: UUID = UUID(), dayIndex: Int, dinner: Recipe, chefNote: String? = nil) {
        self.id = id
        self.dayIndex = dayIndex
        self.dinner = dinner
        self.chefNote = chefNote
    }
}

// MARK: - Scanning

/// One ingredient the vision model believes it saw.
public struct DetectedIngredient: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var category: IngredientCategory
    public var confidence: Double      // 0...1

    public init(id: UUID = UUID(), name: String, category: IngredientCategory = .other, confidence: Double = 1.0) {
        self.id = id
        self.name = name
        self.category = category
        self.confidence = confidence
    }
}

public struct BarcodeProduct: Codable, Hashable, Sendable {
    public var barcode: String
    public var name: String
    public var brand: String?
    public var category: IngredientCategory
    public var resolution: Resolution

    public enum Resolution: String, Codable, Sendable {
        case openFoodFacts     // authoritative DB hit
        case aiGuess           // LLM inferred from barcode context — show "best guess" UI
        case manual            // user typed it after both fallbacks failed
    }

    public init(barcode: String, name: String, brand: String? = nil,
                category: IngredientCategory = .other, resolution: Resolution) {
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.category = category
        self.resolution = resolution
    }
}

// MARK: - Entitlements & Metering

public enum SubscriptionTier: String, Codable, Sendable {
    case free, premium
}

/// Snapshot of what the current user may do right now.
public struct EntitlementState: Codable, Sendable, Equatable {
    public var tier: SubscriptionTier
    public var remainingFreeGenerationsToday: Int

    public var isPremium: Bool { tier == .premium }

    public init(tier: SubscriptionTier, remainingFreeGenerationsToday: Int) {
        self.tier = tier
        self.remainingFreeGenerationsToday = remainingFreeGenerationsToday
    }

    public static let freshFree = EntitlementState(tier: .free, remainingFreeGenerationsToday: 3)
}

/// Single source of truth for gating rules (mirrors server-side enforcement).
public enum FeatureGate: Sendable {
    case instantSnack
    case haulAndPlan

    public func isUnlocked(for state: EntitlementState) -> Bool {
        switch self {
        case .instantSnack:
            return state.isPremium || state.remainingFreeGenerationsToday > 0
        case .haulAndPlan:
            return state.isPremium
        }
    }
}

// MARK: - Domain Errors

public enum PantryPalError: Error, LocalizedError, Sendable, Equatable {
    case network(String)
    case decoding(String)
    case visionNoIngredientsFound
    case quotaExhausted
    case premiumRequired
    case barcodeNotFound(String)
    case cameraUnavailable
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .network(let m):            return "Connection problem: \(m)"
        case .decoding(let m):           return "Unexpected response: \(m)"
        case .visionNoIngredientsFound:  return "We couldn't spot any ingredients in that photo. Try better lighting or a closer shot."
        case .quotaExhausted:            return "You've used today's 3 free recipes. Upgrade for unlimited."
        case .premiumRequired:           return "Haul & Plan is a Premium feature."
        case .barcodeNotFound(let code): return "No product found for barcode \(code)."
        case .cameraUnavailable:         return "Camera is unavailable. Check permissions in Settings."
        case .cancelled:                 return "Cancelled."
        }
    }
}
