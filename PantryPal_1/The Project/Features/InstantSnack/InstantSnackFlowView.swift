//
//  InstantSnackFlowView.swift
//  PantryPal · Features/InstantSnack
//
//  Phase-driven flow rendered from InstantSnackViewModel.Phase — the View
//  contains zero business logic; it is a pure function of VM state.
//

import SwiftUI

struct InstantSnackFlowView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var showCamera = false
    @State private var showPaywall = false

    private var vm: InstantSnackViewModel { env.instantVM }

    var body: some View {
        NavigationStack {
            ZStack {
                PPTheme.Palette.charcoal.ignoresSafeArea()

                switch vm.phase {
                case .capture:
                    capturePhase
                case .detecting:
                    GeneratingOverlay(message: "Reading your ingredients…")
                case .review, .generating:
                    reviewPhase
                case .result(let recipe):
                    resultPhase(recipe)
                }

                if vm.phase == .generating {
                    GeneratingOverlay(message: "Inventing your recipe…")
                }
            }
            .navigationTitle("Instant Snack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(PPTheme.Palette.warmGray)
                }
            }
            .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showCamera) {
            CameraCaptureView(
                onCapture: { data in
                    showCamera = false
                    Task { await vm.processCapturedImage(data) }
                },
                onCancel: { showCamera = false }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .task { await vm.refreshQuota() }
    }

    // MARK: Capture

    private var capturePhase: some View {
        VStack(spacing: PPTheme.Space.xl) {
            Spacer()

            Image(systemName: "camera.metering.center.weighted")
                .font(.system(size: 64, weight: .ultraLight))
                .foregroundStyle(PPTheme.Palette.gold)
                .padding(36)
                .background(PPTheme.Palette.gold.opacity(0.08), in: .circle)
                .overlay(Circle().strokeBorder(PPTheme.Palette.gold.opacity(0.25), lineWidth: 1))

            VStack(spacing: PPTheme.Space.s) {
                Text("Show me what you've got")
                    .font(PPTheme.Typo.title(22))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                Text("Lay a few ingredients on the counter and take one photo. I'll figure out the rest.")
                    .font(PPTheme.Typo.secondary)
                    .foregroundStyle(PPTheme.Palette.warmGray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, PPTheme.Space.xxl)
            }

            if let error = vm.errorMessage {
                ErrorBanner(message: error).padding(.horizontal, PPTheme.Space.xl)
            }

            Spacer()

            VStack(spacing: PPTheme.Space.m) {
                if !vm.isPremium && vm.remainingFree == 0 {
                    Button { showPaywall = true } label: {
                        Label("Out of free recipes — go unlimited", systemImage: "crown.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                } else {
                    Button { showCamera = true } label: {
                        Label("Open camera", systemImage: "camera.fill")
                    }
                    .buttonStyle(GoldButtonStyle())
                }

                LibraryPickerView { data in
                    Task { await vm.processCapturedImage(data) }
                }
                .font(PPTheme.Typo.secondary)
                .foregroundStyle(PPTheme.Palette.warmGray)
            }
            .padding(.horizontal, PPTheme.Space.xl)
            .padding(.bottom, PPTheme.Space.xl)
        }
    }

    // MARK: Review

    private var reviewPhase: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
                VStack(alignment: .leading, spacing: 6) {
                    EyebrowLabel(text: "Detected ingredients")
                    Text("Here's what I spotted")
                        .font(PPTheme.Typo.title())
                        .foregroundStyle(PPTheme.Palette.offWhite)
                    Text("Tap × to remove mistakes, or add anything I missed.")
                        .font(.system(size: 13))
                        .foregroundStyle(PPTheme.Palette.warmGray)
                }

                ChipFlowLayout(spacing: 8) {
                    ForEach(vm.detected) { ing in
                        IngredientChip(title: ing.name, onDelete: { vm.removeIngredient(ing) })
                    }
                }
                .animation(.spring(duration: 0.25), value: vm.detected)

                HStack(spacing: PPTheme.Space.s) {
                    TextField("Add an ingredient…", text: Bindable(vm).manualAddition)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: PPTheme.Radius.control))
                        .overlay(
                            RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                                .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1)
                        )
                        .foregroundStyle(PPTheme.Palette.offWhite)
                        .submitLabel(.done)
                        .onSubmit { vm.addManualIngredient() }
                    Button { vm.addManualIngredient() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(PPTheme.Palette.charcoal)
                            .frame(width: 44, height: 44)
                            .background(PPTheme.Palette.goldGradient, in: .rect(cornerRadius: PPTheme.Radius.control))
                    }
                }

                if let error = vm.errorMessage {
                    ErrorBanner(message: error)
                    if error.contains("Upgrade") {
                        Button { showPaywall = true } label: {
                            Label("Unlock unlimited recipes", systemImage: "crown.fill")
                        }
                        .buttonStyle(GoldButtonStyle())
                    }
                }

                Button {
                    Task { await vm.generate() }
                } label: {
                    Label("Create my recipe", systemImage: "sparkles")
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(vm.detected.isEmpty || vm.phase == .generating)

                Button("Retake photo") { vm.reset() }
                    .buttonStyle(GhostButtonStyle())
            }
            .padding(PPTheme.Space.xl)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Result

    private func resultPhase(_ recipe: Recipe) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
                RecipeDetailContent(recipe: recipe)

                Button {
                    Task { await vm.saveResult(); dismiss() }
                } label: {
                    Label("Save to my recipes", systemImage: "bookmark.fill")
                }
                .buttonStyle(GoldButtonStyle())

                Button("Try a different recipe") { vm.reset() }
                    .buttonStyle(GhostButtonStyle())
            }
            .padding(PPTheme.Space.xl)
        }
        .scrollIndicators(.hidden)
    }
}
