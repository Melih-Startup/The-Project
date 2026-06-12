//
//  PaywallView.swift
//  PantryPal · Features/Paywall
//
//  The "entitlement bouncer" front door (Decision #7). Presented as a sheet
//  from any gated surface. All purchase logic lives in PaywallViewModel /
//  StoreKitEntitlementService — this view only renders state and intents.
//

import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    private var vm: PaywallViewModel { env.paywallVM }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PPTheme.Space.xxl) {
                    hero
                    comparison
                    purchaseSection
                    footnotes
                }
                .padding(PPTheme.Space.xl)
            }
            .background(PPTheme.Palette.charcoal)
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(PPTheme.Palette.warmGray)
                }
            }
            .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .task { await vm.refresh() }
        .onChange(of: vm.state.isPremium) { _, isPremium in
            if isPremium { dismiss() }      // purchase landed — get out of the way
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: PPTheme.Space.m) {
            Image(systemName: "crown.fill")
                .font(.system(size: 36))
                .foregroundStyle(PPTheme.Palette.goldGradient)

            EyebrowLabel(text: "PantryPal Premium")

            Text("Cook the whole week\nfrom one scan")
                .font(PPTheme.Typo.display(30))
                .foregroundStyle(PPTheme.Palette.offWhite)
                .fixedSize(horizontal: false, vertical: true)

            Text("Unlock Haul & Plan, unlimited scanning, and unlimited instant recipes — built around what's actually in your kitchen.")
                .font(PPTheme.Typo.secondary)
                .foregroundStyle(PPTheme.Palette.warmGray)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, PPTheme.Space.s)
    }

    // MARK: Free vs Premium comparison

    private var comparison: some View {
        PPCard(padding: 0) {
            VStack(spacing: 0) {
                comparisonHeader
                Divider().overlay(PPTheme.Palette.hairline)
                comparisonRow("Instant Snack recipes", free: "3 / day", premium: "Unlimited")
                comparisonRow("Haul & Plan mode", free: nil, premium: "Included")
                comparisonRow("Grocery haul scanning", free: nil, premium: "Unlimited")
                comparisonRow("Barcode scanning", free: nil, premium: "Unlimited")
                comparisonRow("1–7 day dinner plans", free: nil, premium: "Included")
                comparisonRow("Expiring-soon prioritization", free: nil, premium: "Included", isLast: true)
            }
        }
    }

    private var comparisonHeader: some View {
        HStack {
            Text("Feature")
                .font(.system(size: 11, weight: .semibold))
                .kerning(1.2)
                .textCase(.uppercase)
                .foregroundStyle(PPTheme.Palette.warmGray)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Free")
                .font(.system(size: 11, weight: .semibold))
                .kerning(1.2)
                .textCase(.uppercase)
                .foregroundStyle(PPTheme.Palette.warmGray)
                .frame(width: 74)
            Text("Premium")
                .font(.system(size: 11, weight: .bold))
                .kerning(1.2)
                .textCase(.uppercase)
                .foregroundStyle(PPTheme.Palette.gold)
                .frame(width: 84)
        }
        .padding(.horizontal, PPTheme.Space.l)
        .padding(.vertical, PPTheme.Space.m)
    }

    private func comparisonRow(_ feature: String, free: String?, premium: String, isLast: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(feature)
                    .font(.system(size: 13.5))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Group {
                    if let free {
                        Text(free)
                            .font(.system(size: 12.5))
                            .foregroundStyle(PPTheme.Palette.warmGray)
                    } else {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PPTheme.Palette.warmGray.opacity(0.4))
                    }
                }
                .frame(width: 74)

                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PPTheme.Palette.gold)
                    Text(premium)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(PPTheme.Palette.goldLight)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: 84)
            }
            .padding(.horizontal, PPTheme.Space.l)
            .padding(.vertical, 11)

            if !isLast {
                Divider().overlay(PPTheme.Palette.hairline).padding(.leading, PPTheme.Space.l)
            }
        }
    }

    // MARK: Purchase

    private var purchaseSection: some View {
        VStack(spacing: PPTheme.Space.m) {
            if let error = vm.errorMessage {
                ErrorBanner(message: error)
            }

            Button {
                Task { await vm.purchase() }
            } label: {
                if vm.isPurchasing {
                    ProgressView().tint(PPTheme.Palette.charcoal)
                } else {
                    Label("Start monthly membership", systemImage: "crown.fill")
                }
            }
            .buttonStyle(GoldButtonStyle())
            .disabled(vm.isPurchasing)

            Button("Restore purchases") {
                Task { await vm.restore() }
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(vm.isPurchasing)
        }
    }

    private var footnotes: some View {
        Text("Billed monthly through your App Store account. Cancel anytime in Settings → Subscriptions. Price shown at checkout.")
            .font(.system(size: 11))
            .foregroundStyle(PPTheme.Palette.warmGray.opacity(0.75))
            .frame(maxWidth: .infinity, alignment: .center)
            .multilineTextAlignment(.center)
            .padding(.bottom, PPTheme.Space.xl)
    }
}
