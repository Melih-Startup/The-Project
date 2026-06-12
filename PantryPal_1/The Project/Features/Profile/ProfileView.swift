//
//  ProfileView.swift
//  PantryPal · Features/Profile
//
//  Dietary profile (Decision #6 input) + membership status. Allergies are
//  treated as hard constraints — the promptDescriptor marks them STRICT for
//  every AI generation request.
//

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var showPaywall = false

    private var vm: ProfileViewModel { env.profileVM }
    private var paywall: PaywallViewModel { env.paywallVM }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xxl) {
                membershipCard
                dietSection
                allergySection
                dislikeNote
            }
            .padding(PPTheme.Space.xl)
        }
        .background(PPTheme.Palette.charcoal)
        .scrollIndicators(.hidden)
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .task {
            await vm.load()
            await paywall.refresh()
        }
    }

    // MARK: Membership

    private var membershipCard: some View {
        PPCard {
            HStack(spacing: PPTheme.Space.l) {
                Image(systemName: paywall.state.isPremium ? "crown.fill" : "person.crop.circle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(PPTheme.Palette.gold)
                    .frame(width: 50, height: 50)
                    .background(PPTheme.Palette.gold.opacity(0.12), in: .circle)

                VStack(alignment: .leading, spacing: 3) {
                    Text(paywall.state.isPremium ? "Premium member" : "Free plan")
                        .font(PPTheme.Typo.title(17))
                        .foregroundStyle(PPTheme.Palette.offWhite)
                    Text(paywall.state.isPremium
                         ? "Unlimited everything. Thanks for cooking with us."
                         : "\(paywall.state.remainingFreeGenerationsToday)/3 free recipes left today")
                        .font(.system(size: 12.5))
                        .foregroundStyle(PPTheme.Palette.warmGray)
                }
                Spacer(minLength: 0)
            }

            if !paywall.state.isPremium {
                Button { showPaywall = true } label: {
                    Label("Upgrade to Premium", systemImage: "crown.fill")
                }
                .buttonStyle(GoldButtonStyle())
                .padding(.top, PPTheme.Space.m)
            }
        }
    }

    // MARK: Diet type

    private var dietSection: some View {
        VStack(alignment: .leading, spacing: PPTheme.Space.m) {
            EyebrowLabel(text: "Dietary style")
            ChipFlowLayout(spacing: 8) {
                ForEach(DietType.allCases, id: \.self) { diet in
                    let selected = vm.profile.diet == diet
                    Button {
                        vm.profile.diet = diet
                        Task { await vm.persist() }
                    } label: {
                        Text(diet.displayName)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? PPTheme.Palette.charcoal : PPTheme.Palette.offWhite)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                selected
                                    ? AnyShapeStyle(PPTheme.Palette.goldGradient)
                                    : AnyShapeStyle(Color.white.opacity(0.05)),
                                in: .capsule
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    selected ? .clear : PPTheme.Palette.hairline, lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(.spring(duration: 0.2), value: vm.profile.diet)
        }
    }

    // MARK: Allergies (STRICT constraints)

    private var allergySection: some View {
        VStack(alignment: .leading, spacing: PPTheme.Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                EyebrowLabel(text: "Allergies")
                Text("Never included in any recipe or plan — enforced on every AI request.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(PPTheme.Palette.warmGray)
            }

            if !vm.profile.allergies.isEmpty {
                ChipFlowLayout(spacing: 8) {
                    ForEach(vm.profile.allergies, id: \.self) { allergy in
                        IngredientChip(title: allergy, onDelete: {
                            Task { await vm.removeAllergy(allergy) }
                        })
                    }
                }
                .animation(.spring(duration: 0.25), value: vm.profile.allergies)
            }

            HStack(spacing: PPTheme.Space.s) {
                TextField("Add an allergy (e.g. peanuts)…", text: Bindable(vm).newAllergy)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Color.white.opacity(0.05), in: .rect(cornerRadius: PPTheme.Radius.control))
                    .overlay(RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                        .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                    .submitLabel(.done)
                    .onSubmit { Task { await vm.addAllergy() } }
                Button {
                    Task { await vm.addAllergy() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(PPTheme.Palette.charcoal)
                        .frame(width: 44, height: 44)
                        .background(PPTheme.Palette.goldGradient, in: .rect(cornerRadius: PPTheme.Radius.control))
                }
            }
        }
    }

    private var dislikeNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(PPTheme.Palette.warmGray)
                .padding(.top, 1)
            Text("Your profile travels with every generation: Instant Snack recipes and multi-day plans both respect these settings automatically.")
                .font(.system(size: 12))
                .foregroundStyle(PPTheme.Palette.warmGray)
        }
        .padding(.bottom, PPTheme.Space.xl)
    }
}
