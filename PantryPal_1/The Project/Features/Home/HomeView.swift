//
//  HomeView.swift
//  PantryPal · Features/Home
//

import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var showInstantSnack = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xxl) {
                header
                instantSnackHero
                haulPlanCard
                recentCreations
            }
            .padding(.horizontal, PPTheme.Space.xl)
            .padding(.bottom, PPTheme.Space.xxl)
        }
        .background(PPTheme.Palette.charcoal)
        .scrollIndicators(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        .fullScreenCover(isPresented: $showInstantSnack) {
            InstantSnackFlowView()
        }
        .task {
            await env.instantVM.refreshQuota()
            await env.libraryVM.load()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            EyebrowLabel(text: greetingEyebrow)
            Text("What's cooking\ntonight?")
                .font(PPTheme.Typo.display())
                .foregroundStyle(PPTheme.Palette.offWhite)
        }
        .padding(.top, PPTheme.Space.l)
    }

    private var greetingEyebrow: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12:  return "Good morning"
        case 12..<17: return "Good afternoon"
        default:      return "Good evening"
        }
    }

    // ── Instant Snack Mode entry ──
    private var instantSnackHero: some View {
        Button {
            env.instantVM.reset()
            showInstantSnack = true
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: PPTheme.Radius.hero)
                    .fill(PPTheme.Palette.surface)
                    .overlay(
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 84, weight: .ultraLight))
                            .foregroundStyle(PPTheme.Palette.gold.opacity(0.18))
                            .offset(x: 110, y: -34),
                        alignment: .trailing
                    )
                    .clipShape(.rect(cornerRadius: PPTheme.Radius.hero))

                VStack(alignment: .leading, spacing: PPTheme.Space.s) {
                    EyebrowLabel(text: "Instant Snack Mode")
                    Text("Point. Shoot. Eat.")
                        .font(PPTheme.Typo.title(24))
                        .foregroundStyle(PPTheme.Palette.offWhite)
                    Text("Snap a few ingredients and get one perfect recipe, right now.")
                        .font(PPTheme.Typo.secondary)
                        .foregroundStyle(PPTheme.Palette.warmGray)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Label("Scan ingredients", systemImage: "sparkles")
                            .font(PPTheme.Typo.buttonLabel)
                            .kerning(1.2)
                            .textCase(.uppercase)
                            .foregroundStyle(PPTheme.Palette.charcoal)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(PPTheme.Palette.goldGradient, in: .capsule)
                        Spacer()
                        quotaPill
                    }
                    .padding(.top, PPTheme.Space.s)
                }
                .padding(PPTheme.Space.xl)
            }
            .overlay(
                RoundedRectangle(cornerRadius: PPTheme.Radius.hero)
                    .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var quotaPill: some View {
        if env.instantVM.isPremium {
            Label("Unlimited", systemImage: "infinity")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(PPTheme.Palette.goldLight)
        } else {
            Text("\(env.instantVM.remainingFree)/3 free today")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(env.instantVM.remainingFree > 0 ? PPTheme.Palette.warmGray : PPTheme.Palette.danger)
        }
    }

    // ── Haul & Plan Mode entry ──
    private var haulPlanCard: some View {
        NavigationLink {
            HaulPlanView()
        } label: {
            PPCard {
                HStack(spacing: PPTheme.Space.l) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(PPTheme.Palette.gold)
                        .frame(width: 52, height: 52)
                        .background(PPTheme.Palette.gold.opacity(0.12), in: .circle)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Haul & Plan")
                                .font(PPTheme.Typo.title(18))
                                .foregroundStyle(PPTheme.Palette.offWhite)
                            PremiumBadge()
                        }
                        Text("Scan your whole grocery haul, build a multi-day dinner plan.")
                            .font(.system(size: 13))
                            .foregroundStyle(PPTheme.Palette.warmGray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PPTheme.Palette.warmGray)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // ── Recent AI creations ──
    @ViewBuilder private var recentCreations: some View {
        if !env.libraryVM.saved.isEmpty {
            VStack(alignment: .leading, spacing: PPTheme.Space.m) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(PPTheme.Palette.gold)
                    EyebrowLabel(text: "Your creations")
                }
                ForEach(env.libraryVM.saved.prefix(4)) { recipe in
                    NavigationLink {
                        RecipeDetailView(recipe: recipe)
                    } label: {
                        RecipeRow(recipe: recipe)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Compact recipe row (serif title + stat strip), mirrors web RecipeRowMob.
struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: PPTheme.Space.l) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(PPTheme.Palette.surface2)
                Image(systemName: recipe.isAIGenerated ? "sparkles" : "fork.knife")
                    .foregroundStyle(PPTheme.Palette.gold)
            }
            .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.name)
                    .font(PPTheme.Typo.title(16))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                    .lineLimit(1)
                Text("\(recipe.cuisine) · \(recipe.minutes) min · \(recipe.calories) cal")
                    .font(.system(size: 12))
                    .foregroundStyle(PPTheme.Palette.warmGray)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PPTheme.Palette.warmGray.opacity(0.6))
        }
        .padding(.vertical, PPTheme.Space.s)
        .contentShape(.rect)
    }
}
