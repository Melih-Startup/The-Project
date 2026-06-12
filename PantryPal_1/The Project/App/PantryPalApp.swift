//
//  PantryPalApp.swift
//  PantryPal · App
//
//  Composition root: the ONLY place where concrete adapters meet domain
//  protocols. Swap any adapter (e.g., a MockVisionService for previews/tests)
//  here without touching a single feature file.
//

import SwiftUI
import SwiftData

// MARK: - Dependency container

@MainActor
final class AppEnvironment: ObservableObject {

    // Adapters
    let modelContainer: ModelContainer
    let pantryRepo: PantryRepositoryProtocol
    let recipeRepo: RecipeRepositoryProtocol
    let planRepo: MealPlanRepositoryProtocol
    let profileRepo: ProfileRepositoryProtocol
    let entitlements: EntitlementProviding
    let meter: UsageMetering

    // Use cases
    let instantSnack: InstantSnackUseCase
    let haulScan: HaulScanUseCase
    let mealPlanner: MealPlanUseCase

    // ViewModels (long-lived, app-scoped)
    let pantryVM: PantryViewModel
    let instantVM: InstantSnackViewModel
    let haulVM: HaulPlanViewModel
    let paywallVM: PaywallViewModel
    let libraryVM: RecipeLibraryViewModel
    let profileVM: ProfileViewModel

    init() {
        // ── Configuration ──
        // TODO(release): inject from a build-config plist / xcconfig.
        let proxyConfig = ProxyConfiguration(
            baseURL: URL(string: "https://YOUR-PROJECT.supabase.co/functions")!,
            anonKey: "YOUR_SUPABASE_ANON_KEY"
        )

        // ── Persistence ──
        modelContainer = SwiftDataStack.makeContainer()
        pantryRepo  = SwiftDataPantryRepository(modelContainer: modelContainer)
        recipeRepo  = SwiftDataRecipeRepository(modelContainer: modelContainer)
        planRepo    = SwiftDataMealPlanRepository(modelContainer: modelContainer)
        profileRepo = SwiftDataProfileRepository(modelContainer: modelContainer)

        // ── Network / AI gateway ──
        let sessionProvider = AnonymousSessionProvider(config: proxyConfig)
        let proxy = ProxyClient(config: proxyConfig, tokens: sessionProvider)
        let vision: VisionServicing = ProxyVisionService(client: proxy)
        let recipes: RecipeGenerating = ProxyRecipeService(client: proxy)
        let barcodeDB: BarcodeProductLookup = OpenFoodFactsService()

        // ── Monetization ──
        let usageMeter = DailyUsageMeter()
        meter = usageMeter
        entitlements = StoreKitEntitlementService(meter: usageMeter)

        // ── Use cases ──
        instantSnack = InstantSnackUseCase(
            vision: vision, recipes: recipes,
            entitlements: entitlements, meter: meter, profileRepo: profileRepo
        )
        haulScan = HaulScanUseCase(
            vision: vision, barcodeDB: barcodeDB, recipes: recipes,
            pantryRepo: pantryRepo, entitlements: entitlements
        )
        mealPlanner = MealPlanUseCase(
            recipes: recipes, pantryRepo: pantryRepo, planRepo: planRepo,
            profileRepo: profileRepo, entitlements: entitlements
        )

        // ── ViewModels ──
        pantryVM  = PantryViewModel(repo: pantryRepo)
        instantVM = InstantSnackViewModel(useCase: instantSnack, entitlements: entitlements,
                                          meter: meter, recipeRepo: recipeRepo)
        haulVM    = HaulPlanViewModel(haul: haulScan, planner: mealPlanner, entitlements: entitlements)
        paywallVM = PaywallViewModel(entitlements: entitlements)
        libraryVM = RecipeLibraryViewModel(repo: recipeRepo)
        profileVM = ProfileViewModel(repo: profileRepo)
    }
}

// MARK: - App

@main
struct PantryPalApp: App {
    @StateObject private var env = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(env)
                .preferredColorScheme(.dark)        // editorial dark is the brand
                .tint(PPTheme.Palette.gold)
        }
        .modelContainer(env.modelContainer)
    }
}

// MARK: - Root navigation
//
// Responsiveness strategy (Decision #1): one adaptive root, not two forked
// layouts. Compact width → TabView (phone). Regular width → split view
// (iPad today; the same sidebar information architecture becomes WinUI 3's
// NavigationView on Windows).

enum AppSection: String, CaseIterable, Identifiable {
    case home = "Home"
    case haulPlan = "Haul & Plan"
    case pantry = "Pantry"
    case profile = "Profile"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "sparkles"
        case .haulPlan: return "calendar.badge.clock"
        case .pantry: return "basket"
        case .profile: return "person.crop.circle"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var section: AppSection = .home

    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    List(AppSection.allCases, selection: $section) { item in
                        Label(item.rawValue, systemImage: item.icon).tag(item)
                    }
                    .navigationTitle("PantryPal")
                    .listStyle(.sidebar)
                } detail: {
                    sectionView
                }
            } else {
                TabView(selection: $section) {
                    ForEach(AppSection.allCases) { item in
                        NavigationStack { content(for: item) }
                            .tabItem { Label(item.rawValue, systemImage: item.icon) }
                            .tag(item)
                    }
                }
            }
        }
        .background(PPTheme.Palette.charcoal)
    }

    @ViewBuilder private var sectionView: some View {
        NavigationStack { content(for: section) }
    }

    @ViewBuilder private func content(for section: AppSection) -> some View {
        switch section {
        case .home:     HomeView()
        case .haulPlan: HaulPlanView()
        case .pantry:   PantryView()
        case .profile:  ProfileView()
        }
    }
}
