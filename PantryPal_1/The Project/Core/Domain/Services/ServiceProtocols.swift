//
//  ServiceProtocols.swift
//  PantryPalKit · Core/Domain/Services
//
//  PURE SWIFT. These protocols are the "ports" of the hexagonal architecture.
//  iOS adapters: SwiftData, StoreKit 2, AVFoundation, URLSession.
//  Windows port: each protocol becomes a C# interface (IVisionService, …)
//  backed by SQLite, Microsoft Store APIs, MediaCapture, HttpClient.
//

import Foundation

// MARK: - AI / Vision (proxied through your backend — Decision #2)

public protocol VisionServicing: Sendable {
    /// Sends JPEG data to the backend proxy → Claude/GPT-4V → returns the
    /// structured ingredient list. The client never holds an LLM API key.
    func detectIngredients(in jpegData: Data) async throws -> [DetectedIngredient]
}

public protocol RecipeGenerating: Sendable {
    /// Instant Snack Mode: one recipe, right now.
    func generateInstantRecipe(
        ingredients: [String],
        profile: DietaryProfile
    ) async throws -> Recipe

    /// Haul & Plan Mode: N dinners (1...7), prioritizing expiring items.
    func generateMealPlan(
        pantry: [PantryItem],
        days: Int,
        profile: DietaryProfile
    ) async throws -> MealPlan

    /// AI fallback when Open Food Facts has no record for a barcode.
    func guessProduct(forBarcode barcode: String, hintImage: Data?) async throws -> BarcodeProduct?
}

// MARK: - Barcode product database

public protocol BarcodeProductLookup: Sendable {
    /// Authoritative lookup (Open Food Facts). Returns nil when unindexed —
    /// nil is *not* an error; it triggers the AI/manual fallback chain.
    func lookup(barcode: String) async throws -> BarcodeProduct?
}

// MARK: - Persistence (SwiftData on iOS, SQLite on Windows)

public protocol PantryRepositoryProtocol: Sendable {
    func allItems() async throws -> [PantryItem]
    func upsert(_ items: [PantryItem]) async throws
    func delete(ids: [UUID]) async throws
    func setExpiringSoon(_ flag: Bool, id: UUID) async throws
}

public protocol RecipeRepositoryProtocol: Sendable {
    func savedRecipes() async throws -> [Recipe]
    func save(_ recipe: Recipe) async throws
    func delete(id: UUID) async throws
}

public protocol MealPlanRepositoryProtocol: Sendable {
    func currentPlan() async throws -> MealPlan?
    func save(_ plan: MealPlan) async throws
    func deletePlan(id: UUID) async throws
    func deleteDay(planID: UUID, dayID: UUID) async throws   // swipe-to-delete
}

public protocol ProfileRepositoryProtocol: Sendable {
    func dietaryProfile() async throws -> DietaryProfile
    func save(_ profile: DietaryProfile) async throws
}

// MARK: - Monetization (StoreKit 2 on iOS — Decision #7)

public protocol EntitlementProviding: AnyObject, Sendable {
    /// Current snapshot, recomputed from Transaction.currentEntitlements.
    func currentState() async -> EntitlementState
    /// Begins the purchase flow for the monthly membership.
    func purchasePremium() async throws -> EntitlementState
    func restorePurchases() async throws -> EntitlementState
    /// Stream of state changes (renewals, refunds, family-sharing revokes).
    var stateUpdates: AsyncStream<EntitlementState> { get }
}

/// Daily free-tier metering: 3 Instant Snack generations per calendar day.
public protocol UsageMetering: AnyObject, Sendable {
    func remainingToday() -> Int
    /// Decrements and returns the new remainder. Throws `.quotaExhausted`
    /// when nothing is left. NOTE: the backend proxy enforces this limit
    /// authoritatively; this is the optimistic client-side mirror.
    @discardableResult func consume() throws -> Int
}
