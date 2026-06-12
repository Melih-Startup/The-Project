//
//  Monetization.swift
//  PantryPal · Data/Store  (iOS ADAPTERS — StoreKit 2 + UserDefaults metering)
//
//  Decision #7:
//    Free      → Instant Snack, 3 generations / calendar day
//    Premium   → unlimited Instant Snack + entire Haul & Plan mode
//
//  Windows port: this file maps to Microsoft.StoreContext APIs behind the
//  same EntitlementProviding interface. Nothing above this layer changes.
//

import Foundation
import StoreKit

// MARK: - StoreKit 2 entitlement service

public final class StoreKitEntitlementService: EntitlementProviding, @unchecked Sendable {

    public enum ProductID {
        public static let premiumMonthly = "com.pantrypal.premium.monthly"
    }

    private let meter: UsageMetering
    private var continuation: AsyncStream<EntitlementState>.Continuation?
    public let stateUpdates: AsyncStream<EntitlementState>
    private var transactionListener: Task<Void, Never>?

    public init(meter: UsageMetering) {
        self.meter = meter
        var cont: AsyncStream<EntitlementState>.Continuation!
        self.stateUpdates = AsyncStream { cont = $0 }
        self.continuation = cont

        // Listen for renewals, refunds, Ask-to-Buy approvals, revocations.
        transactionListener = Task.detached { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                let state = await self.currentState()
                self.continuation?.yield(state)
            }
        }
    }

    deinit {
        transactionListener?.cancel()
        continuation?.finish()
    }

    public func currentState() async -> EntitlementState {
        var premium = false
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement else { continue }
            if transaction.productID == ProductID.premiumMonthly,
               transaction.revocationDate == nil {
                premium = true
                break
            }
        }
        return EntitlementState(
            tier: premium ? .premium : .free,
            remainingFreeGenerationsToday: meter.remainingToday()
        )
    }

    public func purchasePremium() async throws -> EntitlementState {
        guard let product = try await Product.products(for: [ProductID.premiumMonthly]).first else {
            throw PantryPalError.network("Premium product not found. Check App Store Connect configuration.")
        }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                throw PantryPalError.network("Purchase could not be verified.")
            }
            await transaction.finish()
            let state = await currentState()
            continuation?.yield(state)
            return state
        case .userCancelled:
            throw PantryPalError.cancelled
        case .pending:
            // Ask-to-Buy / SCA: resolves later via Transaction.updates.
            return await currentState()
        @unknown default:
            return await currentState()
        }
    }

    public func restorePurchases() async throws -> EntitlementState {
        try await AppStore.sync()
        let state = await currentState()
        continuation?.yield(state)
        return state
    }
}

// MARK: - Daily usage meter (free tier: 3 Instant Snack generations/day)
//
// Client-side optimistic mirror only — the proxy gateway is the
// authoritative enforcer (it returns HTTP 429 → .quotaExhausted).
// Stored as "yyyy-MM-dd:count" so the counter self-resets at midnight.

public final class DailyUsageMeter: UsageMetering, @unchecked Sendable {
    public static let dailyLimit = 3

    private let defaults: UserDefaults
    private let key = "pp_instant_snack_meter"
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var todayStamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = .current
        return formatter.string(from: .now)
    }

    private func usedToday() -> Int {
        guard let raw = defaults.string(forKey: key) else { return 0 }
        let parts = raw.split(separator: ":")
        guard parts.count == 2, parts[0] == todayStamp, let count = Int(parts[1]) else { return 0 }
        return count
    }

    public func remainingToday() -> Int {
        lock.lock(); defer { lock.unlock() }
        return max(0, Self.dailyLimit - usedToday())
    }

    @discardableResult
    public func consume() throws -> Int {
        lock.lock(); defer { lock.unlock() }
        let used = usedToday()
        guard used < Self.dailyLimit else { throw PantryPalError.quotaExhausted }
        defaults.set("\(todayStamp):\(used + 1)", forKey: key)
        return Self.dailyLimit - used - 1
    }
}
