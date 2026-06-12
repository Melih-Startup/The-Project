//
//  PantryView.swift
//  PantryPal · Features/Pantry
//
//  The "smart visual chip system" (Decision #4): quantity-less chips,
//  long-press toggles the gold expiring-soon priority ring, tap × removes.
//

import SwiftUI

struct PantryView: View {
    @EnvironmentObject private var env: AppEnvironment
    private var vm: PantryViewModel { env.pantryVM }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
                header
                addField

                if vm.items.isEmpty && !vm.isLoading {
                    emptyState
                } else {
                    if vm.items.contains(where: \.isExpiringSoon) {
                        legend
                    }
                    ChipFlowLayout(spacing: 9) {
                        ForEach(vm.expiringFirst) { item in
                            IngredientChip(
                                title: item.name,
                                isExpiring: item.isExpiringSoon,
                                onDelete: { Task { await vm.remove(item) } }
                            )
                            .onLongPressGesture {
                                Task { await vm.toggleExpiring(item) }
                            }
                            .sensoryFeedback(.impact(weight: .medium), trigger: item.isExpiringSoon)
                        }
                    }
                    .animation(.spring(duration: 0.25), value: vm.items)
                }

                if let error = vm.errorMessage { ErrorBanner(message: error) }
            }
            .padding(PPTheme.Space.xl)
        }
        .background(PPTheme.Palette.charcoal)
        .scrollIndicators(.hidden)
        .navigationTitle("Pantry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        .task { await vm.load() }
        .refreshable { await vm.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            EyebrowLabel(text: "\(vm.items.count) ingredients")
            Text("Your kitchen")
                .font(PPTheme.Typo.display(26))
                .foregroundStyle(PPTheme.Palette.offWhite)
            Text("Hold any item to flag it as expiring soon — the planner will use it first.")
                .font(.system(size: 13))
                .foregroundStyle(PPTheme.Palette.warmGray)
        }
        .padding(.top, PPTheme.Space.s)
    }

    private var addField: some View {
        HStack(spacing: PPTheme.Space.s) {
            TextField("Add an ingredient…", text: Bindable(vm).draft)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Color.white.opacity(0.05), in: .rect(cornerRadius: PPTheme.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                    .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1))
                .foregroundStyle(PPTheme.Palette.offWhite)
                .submitLabel(.done)
                .onSubmit { Task { await vm.addDraft() } }
            Button {
                Task { await vm.addDraft() }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(PPTheme.Palette.charcoal)
                    .frame(width: 44, height: 44)
                    .background(PPTheme.Palette.goldGradient, in: .rect(cornerRadius: PPTheme.Radius.control))
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 11))
                .foregroundStyle(PPTheme.Palette.gold)
            Text("Expiring soon — prioritized in meal plans")
                .font(.system(size: 11.5))
                .foregroundStyle(PPTheme.Palette.warmGray)
        }
    }

    private var emptyState: some View {
        VStack(spacing: PPTheme.Space.l) {
            Image(systemName: "basket")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(PPTheme.Palette.gold)
                .frame(width: 76, height: 76)
                .background(PPTheme.Palette.gold.opacity(0.1), in: .circle)
            Text("Your pantry is empty")
                .font(PPTheme.Typo.title(18))
                .foregroundStyle(PPTheme.Palette.offWhite)
            Text("Add ingredients above, or scan a grocery haul to fill it instantly.")
                .font(.system(size: 13))
                .foregroundStyle(PPTheme.Palette.warmGray)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, PPTheme.Space.xxl * 2)
    }
}
