//
//  HaulPlanView.swift
//  PantryPal · Features/HaulPlan
//
//  The premium flagship flow (Decision #7): locked → capture (photo and/or
//  barcode) → chip review → pantry merge → day-count config → plan.
//

import SwiftUI

struct HaulPlanView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var showCamera = false
    @State private var showBarcodeScanner = false
    @State private var showPaywall = false
    @State private var manualBarcodeName = ""

    private var vm: HaulPlanViewModel { env.haulVM }

    var body: some View {
        ZStack {
            PPTheme.Palette.charcoal.ignoresSafeArea()

            switch vm.phase {
            case .locked:                       lockedPhase
            case .capture:                      capturePhase
            case .detecting:                    GeneratingOverlay(message: "Cataloguing your haul…")
            case .review:                       reviewPhase
            case .merged(let added, let skipped): mergedPhase(added: added, skipped: skipped)
            case .configurePlan:                configurePhase
            case .planning:                     GeneratingOverlay(message: "Designing your week of dinners…")
            case .plan(let plan):               planPhase(plan)
            }
        }
        .navigationTitle("Haul & Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        .task { await vm.start() }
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
        .sheet(isPresented: $showBarcodeScanner) {
            BarcodeScannerSheet { code in
                Task { await vm.processBarcode(code) }
            }
        }
        .sheet(isPresented: $showPaywall, onDismiss: { Task { await vm.start() } }) {
            PaywallView()
        }
        // Manual-entry fallback when OFF + AI guess both miss (Decision #5)
        .alert(
            "Unrecognized barcode",
            isPresented: Binding(
                get: { vm.unresolvedBarcode != nil },
                set: { if !$0 { vm.unresolvedBarcode = nil; manualBarcodeName = "" } }
            )
        ) {
            TextField("Product name", text: $manualBarcodeName)
            Button("Add") {
                vm.resolveManually(name: manualBarcodeName)
                manualBarcodeName = ""
            }
            Button("Skip", role: .cancel) { vm.unresolvedBarcode = nil }
        } message: {
            Text("We couldn't identify \(vm.unresolvedBarcode ?? ""). What is it?")
        }
    }

    // MARK: Locked (free user)

    private var lockedPhase: some View {
        VStack(spacing: PPTheme.Space.xl) {
            Spacer()
            Image(systemName: "crown.fill")
                .font(.system(size: 44))
                .foregroundStyle(PPTheme.Palette.goldGradient)
            VStack(spacing: PPTheme.Space.s) {
                Text("Plan your whole week")
                    .font(PPTheme.Typo.display(26))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                Text("Scan your entire grocery haul — photos or barcodes — and get a custom multi-day dinner plan built around what you actually bought.")
                    .font(PPTheme.Typo.secondary)
                    .foregroundStyle(PPTheme.Palette.warmGray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, PPTheme.Space.xxl)
            }
            Spacer()
            Button { showPaywall = true } label: {
                Label("Unlock Haul & Plan", systemImage: "crown.fill")
            }
            .buttonStyle(GoldButtonStyle())
            .padding(.horizontal, PPTheme.Space.xl)
            .padding(.bottom, PPTheme.Space.xl)
        }
    }

    // MARK: Capture

    private var capturePhase: some View {
        VStack(spacing: PPTheme.Space.xl) {
            VStack(alignment: .leading, spacing: 6) {
                EyebrowLabel(text: "New haul")
                Text("Unload your groceries")
                    .font(PPTheme.Typo.display(26))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                Text("Spread everything out and photograph it — take as many shots as you need. Packaged goods? Scan the barcode instead.")
                    .font(PPTheme.Typo.secondary)
                    .foregroundStyle(PPTheme.Palette.warmGray)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let error = vm.errorMessage { ErrorBanner(message: error) }

            captureButtons
            Spacer()
        }
        .padding(PPTheme.Space.xl)
    }

    private var captureButtons: some View {
        VStack(spacing: PPTheme.Space.m) {
            Button { showCamera = true } label: {
                Label("Photograph haul", systemImage: "camera.fill")
            }
            .buttonStyle(GoldButtonStyle())

            Button { showBarcodeScanner = true } label: {
                Label("Scan a barcode", systemImage: "barcode.viewfinder")
            }
            .buttonStyle(GhostButtonStyle())
        }
    }

    // MARK: Review (chips + merge)

    private var reviewPhase: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
                VStack(alignment: .leading, spacing: 6) {
                    EyebrowLabel(text: "\(vm.detected.count) items found")
                    Text("Review your haul")
                        .font(PPTheme.Typo.title())
                        .foregroundStyle(PPTheme.Palette.offWhite)
                    Text("Remove mistakes or keep scanning. Duplicates already in your pantry are skipped automatically.")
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
                    TextField("Add something I missed…", text: Bindable(vm).manualAddition)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: PPTheme.Radius.control))
                        .overlay(RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                            .strokeBorder(PPTheme.Palette.hairline, lineWidth: 1))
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

                HStack(spacing: PPTheme.Space.m) {
                    Button { showCamera = true } label: { Label("More photos", systemImage: "camera") }
                        .buttonStyle(GhostButtonStyle())
                    Button { showBarcodeScanner = true } label: { Label("Barcode", systemImage: "barcode.viewfinder") }
                        .buttonStyle(GhostButtonStyle())
                }

                if let error = vm.errorMessage { ErrorBanner(message: error) }

                Button {
                    Task { await vm.commitToPantry() }
                } label: {
                    Label("Add \(vm.detected.count) items to pantry", systemImage: "basket.fill")
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(vm.detected.isEmpty)
            }
            .padding(PPTheme.Space.xl)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Merged confirmation

    private func mergedPhase(added: Int, skipped: Int) -> some View {
        VStack(spacing: PPTheme.Space.xl) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(PPTheme.Palette.success)
            VStack(spacing: 6) {
                Text("Pantry updated")
                    .font(PPTheme.Typo.title(24))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                Text(skipped > 0
                     ? "\(added) new items added · \(skipped) duplicates skipped"
                     : "\(added) new items added")
                    .font(PPTheme.Typo.secondary)
                    .foregroundStyle(PPTheme.Palette.warmGray)
            }
            Spacer()
            VStack(spacing: PPTheme.Space.m) {
                Button { vm.proceedToPlanConfig() } label: {
                    Label("Build my meal plan", systemImage: "calendar.badge.plus")
                }
                .buttonStyle(GoldButtonStyle())
                Button("Scan more first") { vm.startNewHaul() }
                    .buttonStyle(GhostButtonStyle())
            }
            .padding(.horizontal, PPTheme.Space.xl)
            .padding(.bottom, PPTheme.Space.xl)
        }
    }

    // MARK: Plan configuration (1–7 days, Decision #6)

    private var configurePhase: some View {
        VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
            VStack(alignment: .leading, spacing: 6) {
                EyebrowLabel(text: "Meal plan")
                Text("How many dinners?")
                    .font(PPTheme.Typo.display(26))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                Text("I'll build one dinner per day from your pantry, using anything you've flagged as expiring soon first, and respecting your dietary profile.")
                    .font(PPTheme.Typo.secondary)
                    .foregroundStyle(PPTheme.Palette.warmGray)
            }

            HStack(spacing: PPTheme.Space.s) {
                ForEach(Array(MealPlanUseCase.dayRange), id: \.self) { day in
                    Button {
                        vm.planDays = day
                    } label: {
                        Text("\(day)")
                            .font(PPTheme.Typo.statNumeral(18))
                            .foregroundStyle(vm.planDays == day ? PPTheme.Palette.charcoal : PPTheme.Palette.offWhite)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                vm.planDays == day
                                    ? AnyShapeStyle(PPTheme.Palette.goldGradient)
                                    : AnyShapeStyle(Color.white.opacity(0.05)),
                                in: .rect(cornerRadius: PPTheme.Radius.control)
                            )
                            .overlay(RoundedRectangle(cornerRadius: PPTheme.Radius.control)
                                .strokeBorder(vm.planDays == day ? .clear : PPTheme.Palette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(.spring(duration: 0.2), value: vm.planDays)

            if let error = vm.errorMessage { ErrorBanner(message: error) }

            Button {
                Task { await vm.generatePlan() }
            } label: {
                Label("Generate \(vm.planDays)-day plan", systemImage: "sparkles")
            }
            .buttonStyle(GoldButtonStyle())

            Spacer()
        }
        .padding(PPTheme.Space.xl)
    }

    // MARK: Plan result (List for native swipe-to-delete, Decision #6)

    private func planPhase(_ plan: MealPlan) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    EyebrowLabel(text: "Your plan")
                    Text(plan.title)
                        .font(PPTheme.Typo.display(24))
                        .foregroundStyle(PPTheme.Palette.offWhite)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            ForEach(plan.days) { day in
                Section {
                    NavigationLink {
                        RecipeDetailView(recipe: day.dinner)
                    } label: {
                        VStack(alignment: .leading, spacing: PPTheme.Space.s) {
                            EyebrowLabel(text: "Day \(day.dayIndex) · Dinner", color: PPTheme.Palette.warmGray)
                            Text(day.dinner.name)
                                .font(PPTheme.Typo.title(18))
                                .foregroundStyle(PPTheme.Palette.offWhite)
                            RecipeStatStrip(recipe: day.dinner)
                            if let note = day.chefNote {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "leaf.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(PPTheme.Palette.gold)
                                        .padding(.top, 2)
                                    Text(note)
                                        .font(.system(size: 12.5))
                                        .italic()
                                        .foregroundStyle(PPTheme.Palette.goldLight.opacity(0.9))
                                }
                            }
                        }
                        .padding(.vertical, PPTheme.Space.xs)
                    }
                    .listRowBackground(PPTheme.Palette.surface)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        Task { await vm.deleteDay(day) }
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }

            Section {
                Button("Start a new haul") { vm.startNewHaul() }
                    .buttonStyle(GhostButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(PPTheme.Palette.charcoal)
    }
}

// MARK: - Barcode scanner sheet wrapper

struct BarcodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onScan: (String) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if BarcodeScannerView.isSupported {
                    BarcodeScannerView(
                        onScan: { code in onScan(code) },   // stays open: rapid-fire scanning
                        onUnavailable: { dismiss() }
                    )
                } else {
                    ContentUnavailableView(
                        "Scanner unavailable",
                        systemImage: "barcode.viewfinder",
                        description: Text("Barcode scanning requires a device with a camera and Neural Engine support.")
                    )
                }
            }
            .navigationTitle("Scan barcodes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
