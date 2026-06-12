# PantryPal — Architecture

Native SwiftUI (iOS 17+) recipe app built on a **hexagonal (ports & adapters)** architecture. The center of the app — models, service protocols, use cases, ViewModels, networking — is pure, platform-agnostic Swift ("PantryPalKit") designed to transliterate directly to C# for a future WinUI 3 port. Everything Apple-specific (SwiftUI, SwiftData, StoreKit 2, AVFoundation/VisionKit) lives at the edges as replaceable adapters.

```
PantryPal/
├── App/                          Composition root + adaptive navigation (iOS shell)
│   └── PantryPalApp.swift          AppEnvironment (DI), @main, RootView (TabView ↔ SplitView)
│
├── Core/                         ★ PURE SWIFT — the portable "brain" ★
│   ├── Domain/
│   │   ├── Models/DomainModels.swift        Value types: PantryItem, Recipe, MealPlan,
│   │   │                                    DietaryProfile, DetectedIngredient, BarcodeProduct,
│   │   │                                    EntitlementState, FeatureGate, PantryPalError
│   │   ├── Services/ServiceProtocols.swift  Ports: VisionServicing, RecipeGenerating,
│   │   │                                    BarcodeProductLookup, *RepositoryProtocol,
│   │   │                                    EntitlementProviding, UsageMetering
│   │   └── UseCases/UseCases.swift          InstantSnackUseCase, HaulScanUseCase, MealPlanUseCase
│   ├── Networking/ProxyClient.swift         Typed gateway client + wire DTOs (separate from domain)
│   └── ViewModels/ViewModels.swift          @Observable VMs (Foundation + Observation only)
│
├── Data/                         iOS ADAPTERS (swap per platform)
│   ├── Persistence/Persistence.swift        SwiftData entities + @ModelActor repositories
│   ├── Network/NetworkAdapters.swift        OpenFoodFactsService, AnonymousSessionProvider
│   ├── Store/Monetization.swift             StoreKitEntitlementService, DailyUsageMeter
│   └── Scanning/Scanning.swift              Camera, photo picker, VisionKit barcode scanner
│
├── DesignSystem/DesignSystem.swift          PPTheme tokens + components (gold/charcoal editorial)
│
└── Features/                     SwiftUI views — pure renderers of ViewModel state
    ├── Home/HomeView.swift
    ├── InstantSnack/InstantSnackFlowView.swift
    ├── HaulPlan/HaulPlanView.swift
    ├── Pantry/PantryView.swift
    ├── Recipe/RecipeDetailView.swift
    ├── Paywall/PaywallView.swift
    └── Profile/ProfileView.swift
```

**Dependency rule:** arrows point inward only. `Features → Core ← Data`. Core imports nothing but Foundation/Observation. Views contain zero business logic; use cases contain zero UI state.

## Decision traceability

| # | Decision | Where it lives |
|---|----------|----------------|
| 1 | Pure-Swift core, SwiftUI shell | `Core/*` has no SwiftUI/UIKit imports; adapters in `Data/*`, `App/`, `Features/*` |
| 2 | Proxy gateway for vision AI | `Core/Networking/ProxyClient.swift` — client never holds an LLM key; 402/429 map to domain errors |
| 3 | SwiftData, SQLite-friendly | `Data/Persistence` — flat scalar columns, JSON-string arrays, no relationship graphs |
| 4 | Quantity-less chips + merge dedupe + isExpiringSoon | `PantryItem.normalizedKey`, `HaulScanUseCase.commit`, `PantryView` long-press toggle |
| 5 | Barcode hybrid fallback | `HaulScanUseCase.resolveBarcode`: Open Food Facts → AI guess → `unresolvedBarcode` → manual alert |
| 6 | 1–7 day dinner-only plans, profile-aware, no auto-deduct | `MealPlanUseCase.dayRange`, `MealPlanRequestDTO` (carries profile + expiring list), swipe-to-delete in `HaulPlanView` |
| 7 | Anonymous-first auth + StoreKit 2 bouncer | `AnonymousSessionProvider`, `StoreKitEntitlementService`, `FeatureGate`, `DailyUsageMeter` (3/day) |

## Entitlement model

`FeatureGate` is the single source of gating truth, evaluated against an `EntitlementState` snapshot:

- **instantSnack** — unlocked if premium OR `remainingFreeGenerationsToday > 0`. Detection (vision) is unmetered; only recipe *generation* consumes quota.
- **haulAndPlan** — premium only. Checked client-side in `HaulScanUseCase` / `MealPlanUseCase` AND enforced server-side (gateway returns HTTP 402 → `.premiumRequired`).

The client meter (`DailyUsageMeter`, UserDefaults, resets at local midnight) is an optimistic mirror; **the gateway is authoritative** (HTTP 429 → `.quotaExhausted`). Verify StoreKit receipts server-side (App Store Server API) before serving premium endpoints.

## Gateway contract (Supabase Edge Functions / Firebase Functions)

All requests: `Authorization: Bearer <anonymous session JWT>`, `apikey: <publishable anon key>`.

| Endpoint | Body | Returns | Notes |
|---|---|---|---|
| `POST /v1/vision/detect` | `{ imageBase64 }` | `{ ingredients: [{name, category?, confidence?}] }` | Images pre-downscaled to ≤1280px JPEG q0.72 client-side |
| `POST /v1/recipes/instant` | `{ ingredients[], profile }` | RecipeDTO | Gateway decrements per-user daily meter; 429 when exhausted |
| `POST /v1/recipes/meal-plan` | `{ pantry[], expiringSoon[], days, profile }` | `{ title, days: [{dayIndex, chefNote?, dinner: RecipeDTO}] }` | Premium-verified; 402 otherwise |
| `POST /v1/barcode/guess` | `{ barcode }` | `{ name?, brand?, category? }` | AI fallback; empty name = unresolved |

`profile` is `DietaryProfile.promptDescriptor` — allergies are marked STRICT in the prompt; the gateway should also post-validate generated ingredients against the allergy list.

## Windows (WinUI 3) port map

| iOS | Windows | Effort |
|---|---|---|
| Core domain models / use cases | C# records + classes, near-mechanical translation | Low |
| `@Observable` ViewModels | `INotifyPropertyChanged` / CommunityToolkit `[ObservableProperty]` | Low |
| Service protocols | C# interfaces (`IVisionService`, `IPantryRepository`, …) | Low |
| `ProxyClient` (URLSession) | `HttpClient` wrapper, identical endpoints/DTOs | Low |
| SwiftData entities | SQLite (Microsoft.Data.Sqlite / EF Core) — schema already flat scalar columns | Low–Med |
| StoreKit 2 | `Windows.Services.Store.StoreContext` behind `IEntitlementProvider` | Med |
| VisionKit / camera representables | `MediaCapture` + barcode decode feeding the same VM intents | Med |
| SwiftUI Features + PPTheme | XAML + ResourceDictionary (tokens transpose 1:1) | Rewrite (by design — thin layer) |

## Setup checklist

1. **Gateway:** deploy the four edge functions; store the LLM key as a server secret. Replace `baseURL`/`anonKey` placeholders in `AppEnvironment` (move to an `.xcconfig` for release).
2. **App Store Connect:** create auto-renewable subscription `com.pantrypal.premium.monthly`; add a local `.storekit` configuration file for simulator testing.
3. **Info.plist:** `NSCameraUsageDescription` ("PantryPal uses the camera to identify ingredients and scan barcodes.").
4. **Capabilities:** In-App Purchase. No push/CloudKit needed for MVP.
5. **Testing seam:** every concrete adapter is constructed in one place (`AppEnvironment`). Inject mocks (e.g., a canned `VisionServicing`) there for previews and unit tests of use cases/VMs — no UI involvement required.

## Design system notes

Visual language carried over from the v2.2 web design and elevated for native: charcoal `#141312` base, surface tiers `#1F1E1D`/`#282623`, gold accent `#C9A96E→#E8D5A8` gradient, off-white `#FAF8F5`, warm-gray `#8A8275`, 7%-white hairlines. Signature elements preserved: uppercase letter-spaced gold eyebrow labels, serif display type (system New York — swap in Playfair Display by bundling the font if brand requires), serif stat numerals, capsule ingredient chips (gold ring + clock icon = expiring soon). Native additions: 4-pt spacing scale, soft elevation shadows, spring micro-interactions, haptic feedback on chip long-press, adaptive TabView/SplitView root.
