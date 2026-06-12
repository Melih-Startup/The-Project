//
//  ViewModels.swift
//  PantryPalKit · Core/ViewModels
//
//  Imports Foundation + Observation ONLY — never SwiftUI/UIKit.
//  @Observable is the Swift analogue of C#'s INotifyPropertyChanged, so each
//  class below transliterates directly to a WinUI 3 ViewModel.
//
//  Pattern: ViewModels expose *state* + *intents*; UseCases own rules;
//  Views are dumb renderers.
//

import Foundation
import Observation

// MARK: - Pantry

@Observable
@MainActor
public final class PantryViewModel {
    public private(set) var items: [PantryItem] = []
    public private(set) var isLoading = false
    public var draft: String = ""
    public var errorMessage: String?

    private let repo: PantryRepositoryProtocol

    public init(repo: PantryRepositoryProtocol) { self.repo = repo }

    public var expiringFirst: [PantryItem] {
        items.sorted {
            if $0.isExpiringSoon != $1.isExpiringSoon { return $0.isExpiringSoon }
            return $0.addedAt > $1.addedAt
        }
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do { items = try await repo.allItems() }
        catch { errorMessage = error.localizedDescription }
    }

    public func addDraft() async {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !name.isEmpty else { return }
        let key = name.lowercased()
        guard !items.contains(where: { $0.normalizedKey == key }) else { return }
        let item = PantryItem(name: name, source: .manual)
        items.insert(item, at: 0)                                  // optimistic
        do { try await repo.upsert([item]) } catch { await load() } // reconcile on failure
    }

    public func remove(_ item: PantryItem) async {
        items.removeAll { $0.id == item.id }
        try? await repo.delete(ids: [item.id])
    }

    public func toggleExpiring(_ item: PantryItem) async {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isExpiringSoon.toggle()
        try? await repo.setExpiringSoon(items[idx].isExpiringSoon, id: item.id)
    }
}

// MARK: - Instant Snack flow

@Observable
@MainActor
public final class InstantSnackViewModel {
    public enum Phase: Equatable {
        case capture                       // camera / photo picker
        case detecting                     // vision call in flight
        case review                        // chips, editable
        case generating                    // recipe call in flight
        case result(Recipe)
    }

    public private(set) var phase: Phase = .capture
    public private(set) var detected: [DetectedIngredient] = []
    public var manualAddition: String = ""
    public var errorMessage: String?
    public private(set) var remainingFree: Int = 0
    public private(set) var isPremium = false

    private let useCase: InstantSnackUseCase
    private let entitlements: EntitlementProviding
    private let meter: UsageMetering
    private let recipeRepo: RecipeRepositoryProtocol

    public init(useCase: InstantSnackUseCase,
                entitlements: EntitlementProviding,
                meter: UsageMetering,
                recipeRepo: RecipeRepositoryProtocol) {
        self.useCase = useCase
        self.entitlements = entitlements
        self.meter = meter
        self.recipeRepo = recipeRepo
    }

    public func refreshQuota() async {
        let state = await entitlements.currentState()
        isPremium = state.isPremium
        remainingFree = meter.remainingToday()
    }

    public func processCapturedImage(_ jpegData: Data) async {
        phase = .detecting
        errorMessage = nil
        do {
            detected = try await useCase.detect(from: jpegData)
            phase = .review
        } catch {
            errorMessage = error.localizedDescription
            phase = .capture
        }
    }

    public func addManualIngredient() {
        let name = manualAddition.trimmingCharacters(in: .whitespacesAndNewlines)
        manualAddition = ""
        guard !name.isEmpty,
              !detected.contains(where: { $0.name.lowercased() == name.lowercased() }) else { return }
        detected.append(DetectedIngredient(name: name, confidence: 1.0))
    }

    public func removeIngredient(_ ing: DetectedIngredient) {
        detected.removeAll { $0.id == ing.id }
    }

    public func generate() async {
        guard case .review = phase, !detected.isEmpty else { return }
        phase = .generating
        errorMessage = nil
        do {
            let recipe = try await useCase.generate(from: detected.map(\.name))
            phase = .result(recipe)
            await refreshQuota()
        } catch let err as PantryPalError where err == .quotaExhausted {
            errorMessage = err.localizedDescription
            phase = .review
            await refreshQuota()
        } catch {
            errorMessage = error.localizedDescription
            phase = .review
        }
    }

    public func saveResult() async {
        guard case .result(let recipe) = phase else { return }
        try? await recipeRepo.save(recipe)
    }

    public func reset() {
        phase = .capture
        detected = []
        errorMessage = nil
    }
}

// MARK: - Haul & Plan flow (premium)

@Observable
@MainActor
public final class HaulPlanViewModel {
    public enum Phase: Equatable {
        case locked                        // free user — show paywall entry
        case capture
        case detecting
        case review                        // chip review + merge preview
        case merged(added: Int, skipped: Int)
        case configurePlan                 // day-count picker
        case planning
        case plan(MealPlan)
    }

    public private(set) var phase: Phase = .capture
    public private(set) var detected: [DetectedIngredient] = []
    public var manualAddition: String = ""
    public var planDays: Int = 3
    public var errorMessage: String?

    /// Pending barcode that missed both Open Food Facts and the AI guess —
    /// the View observes this to present the manual-entry sheet.
    public var unresolvedBarcode: String?

    private let haul: HaulScanUseCase
    private let planner: MealPlanUseCase
    private let entitlements: EntitlementProviding

    public init(haul: HaulScanUseCase, planner: MealPlanUseCase, entitlements: EntitlementProviding) {
        self.haul = haul
        self.planner = planner
        self.entitlements = entitlements
    }

    public func start() async {
        let state = await entitlements.currentState()
        if !FeatureGate.haulAndPlan.isUnlocked(for: state) {
            phase = .locked
            return
        }
        if let existing = try? await planner.current() {
            phase = .plan(existing)
        } else {
            phase = .capture
        }
    }

    public func processCapturedImage(_ jpegData: Data) async {
        phase = .detecting
        errorMessage = nil
        do {
            let newOnes = try await haul.detect(from: jpegData)
            mergeIntoReview(newOnes)
            phase = .review
        } catch let err as PantryPalError where err == .premiumRequired {
            phase = .locked
        } catch {
            errorMessage = error.localizedDescription
            phase = detected.isEmpty ? .capture : .review
        }
    }

    public func processBarcode(_ code: String) async {
        do {
            if let product = try await haul.resolveBarcode(code) {
                mergeIntoReview([DetectedIngredient(name: product.name, category: product.category, confidence: 1)])
                if phase == .capture || phase == .detecting { phase = .review }
            } else {
                unresolvedBarcode = code            // → manual-entry sheet
            }
        } catch let err as PantryPalError where err == .premiumRequired {
            phase = .locked
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func resolveManually(name: String) {
        unresolvedBarcode = nil
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mergeIntoReview([DetectedIngredient(name: trimmed, confidence: 1)])
        if phase == .capture { phase = .review }
    }

    public func addManualIngredient() {
        resolveManually(name: manualAddition)
        manualAddition = ""
    }

    public func removeIngredient(_ ing: DetectedIngredient) {
        detected.removeAll { $0.id == ing.id }
    }

    public func commitToPantry() async {
        do {
            let result = try await haul.commit(detected)
            detected = []
            phase = .merged(added: result.added.count, skipped: result.skipped)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func proceedToPlanConfig() { phase = .configurePlan }

    public func generatePlan() async {
        phase = .planning
        errorMessage = nil
        do {
            let plan = try await planner.generate(days: planDays)
            phase = .plan(plan)
        } catch let err as PantryPalError where err == .premiumRequired {
            phase = .locked
        } catch {
            errorMessage = error.localizedDescription
            phase = .configurePlan
        }
    }

    public func deleteDay(_ day: MealPlanDay) async {
        guard case .plan(var plan) = phase else { return }
        plan.days.removeAll { $0.id == day.id }
        phase = .plan(plan)
        try? await planner.removeDay(planID: plan.id, dayID: day.id)
    }

    public func startNewHaul() {
        detected = []
        phase = .capture
    }

    private func mergeIntoReview(_ incoming: [DetectedIngredient]) {
        let existing = Set(detected.map { $0.name.lowercased() })
        detected.append(contentsOf: incoming.filter { !existing.contains($0.name.lowercased()) })
    }
}

// MARK: - Paywall

@Observable
@MainActor
public final class PaywallViewModel {
    public private(set) var state: EntitlementState = .freshFree
    public private(set) var isPurchasing = false
    public var errorMessage: String?

    private let entitlements: EntitlementProviding
    private var updatesTask: Task<Void, Never>?

    public init(entitlements: EntitlementProviding) {
        self.entitlements = entitlements
        updatesTask = Task { [weak self] in
            for await newState in entitlements.stateUpdates {
                self?.state = newState
            }
        }
    }

    deinit { updatesTask?.cancel() }

    public func refresh() async { state = await entitlements.currentState() }

    public func purchase() async {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        do { state = try await entitlements.purchasePremium() }
        catch let err as PantryPalError where err == .cancelled { /* silent */ }
        catch { errorMessage = error.localizedDescription }
    }

    public func restore() async {
        do { state = try await entitlements.restorePurchases() }
        catch { errorMessage = error.localizedDescription }
    }
}

// MARK: - Saved recipes / Profile

@Observable
@MainActor
public final class RecipeLibraryViewModel {
    public private(set) var saved: [Recipe] = []
    private let repo: RecipeRepositoryProtocol

    public init(repo: RecipeRepositoryProtocol) { self.repo = repo }

    public func load() async { saved = (try? await repo.savedRecipes()) ?? [] }
    public func delete(_ recipe: Recipe) async {
        saved.removeAll { $0.id == recipe.id }
        try? await repo.delete(id: recipe.id)
    }
}

@Observable
@MainActor
public final class ProfileViewModel {
    public var profile: DietaryProfile = .default
    public var newAllergy: String = ""
    private let repo: ProfileRepositoryProtocol

    public init(repo: ProfileRepositoryProtocol) { self.repo = repo }

    public func load() async { profile = (try? await repo.dietaryProfile()) ?? .default }
    public func persist() async { try? await repo.save(profile) }

    public func addAllergy() async {
        let a = newAllergy.trimmingCharacters(in: .whitespacesAndNewlines)
        newAllergy = ""
        guard !a.isEmpty, !profile.allergies.contains(where: { $0.lowercased() == a.lowercased() }) else { return }
        profile.allergies.append(a)
        await persist()
    }

    public func removeAllergy(_ a: String) async {
        profile.allergies.removeAll { $0 == a }
        await persist()
    }
}
