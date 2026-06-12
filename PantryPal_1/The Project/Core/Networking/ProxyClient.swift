//
//  ProxyClient.swift
//  PantryPalKit · Core/Networking
//
//  PURE SWIFT (Foundation only — URLSession exists on every Swift platform;
//  on Windows this file's *shape* maps to a C# HttpClient wrapper).
//
//  SECURITY MODEL (Decision #2):
//  The app never holds an Anthropic/OpenAI key. It calls YOUR gateway
//  (Supabase Edge Functions or Firebase Cloud Functions) authenticated with
//  the user's anonymous session token. The gateway holds the LLM key,
//  enforces per-user rate limits, verifies StoreKit receipts for premium
//  endpoints, and returns strictly-typed JSON.
//
//  Expected gateway surface:
//    POST /v1/vision/detect          { imageBase64 }                          → DetectResponseDTO
//    POST /v1/recipes/instant        { ingredients[], profile }               → RecipeDTO
//    POST /v1/recipes/meal-plan      { pantry[], expiring[], days, profile }  → MealPlanDTO   (premium-verified server-side)
//    POST /v1/barcode/guess          { barcode }                              → ProductGuessDTO?
//

import Foundation

// MARK: - Configuration

public struct ProxyConfiguration: Sendable {
    public var baseURL: URL
    public var anonKey: String              // Supabase anon key (publishable; row-level security applies)
    public var timeout: TimeInterval

    public init(baseURL: URL, anonKey: String, timeout: TimeInterval = 60) {
        self.baseURL = baseURL
        self.anonKey = anonKey
        self.timeout = timeout
    }
}

/// Supplies the bearer token for the current (anonymous-first) session.
/// iOS adapter: Supabase signInAnonymously() / Firebase Anonymous Auth.
public protocol SessionTokenProviding: Sendable {
    func currentAccessToken() async throws -> String
}

// MARK: - Client

public actor ProxyClient {
    private let config: ProxyConfiguration
    private let tokens: SessionTokenProviding
    private let session: URLSession

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init(config: ProxyConfiguration, tokens: SessionTokenProviding, session: URLSession = .shared) {
        self.config = config
        self.tokens = tokens
        self.session = session
    }

    public func post<Body: Encodable, Response: Decodable>(
        _ path: String,
        body: Body,
        as type: Response.Type
    ) async throws -> Response {
        var request = URLRequest(url: config.baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = config.timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        let token = try await tokens.currentAccessToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try Self.encoder.encode(body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PantryPalError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw PantryPalError.network("Invalid response.")
        }
        switch http.statusCode {
        case 200...299:
            break
        case 402:  throw PantryPalError.premiumRequired   // gateway-enforced gate
        case 429:  throw PantryPalError.quotaExhausted    // gateway-enforced meter
        default:
            let message = (try? Self.decoder.decode(GatewayErrorDTO.self, from: data))?.error
            throw PantryPalError.network(message ?? "HTTP \(http.statusCode)")
        }

        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw PantryPalError.decoding(String(describing: error))
        }
    }
}

// MARK: - DTOs (wire types are separate from domain types on purpose:
// the gateway contract can evolve without breaking persisted models)

struct GatewayErrorDTO: Decodable { let error: String }

public struct DetectRequestDTO: Encodable, Sendable {
    public let imageBase64: String
    public init(jpegData: Data) { self.imageBase64 = jpegData.base64EncodedString() }
}

public struct DetectResponseDTO: Decodable, Sendable {
    public struct Item: Decodable, Sendable {
        public let name: String
        public let category: String?
        public let confidence: Double?
    }
    public let ingredients: [Item]

    public func toDomain() -> [DetectedIngredient] {
        var seen = Set<String>()
        return ingredients.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = name.lowercased()
            guard !name.isEmpty, !seen.contains(key) else { return nil }
            seen.insert(key)
            return DetectedIngredient(
                name: name,
                category: IngredientCategory(rawValue: item.category ?? "") ?? .other,
                confidence: min(max(item.confidence ?? 1, 0), 1)
            )
        }
    }
}

public struct InstantRecipeRequestDTO: Encodable, Sendable {
    public let ingredients: [String]
    public let profile: String
    public init(ingredients: [String], profile: DietaryProfile) {
        self.ingredients = ingredients
        self.profile = profile.promptDescriptor
    }
}

public struct RecipeDTO: Decodable, Sendable {
    public let name: String
    public let cuisine: String
    public let minutes: Int
    public let calories: Int
    public let proteinGrams: Int
    public let servings: Int
    public let difficulty: String
    public let ingredients: [String]
    public let steps: [String]

    public func toDomain() -> Recipe {
        Recipe(
            name: name, cuisine: cuisine, minutes: minutes, calories: calories,
            proteinGrams: proteinGrams, servings: max(servings, 1),
            difficulty: Recipe.Difficulty(rawValue: difficulty.lowercased()) ?? .easy,
            ingredients: ingredients, steps: steps
        )
    }
}

public struct MealPlanRequestDTO: Encodable, Sendable {
    public let pantry: [String]
    public let expiringSoon: [String]
    public let days: Int
    public let profile: String

    public init(pantry: [PantryItem], days: Int, profile: DietaryProfile) {
        self.pantry = pantry.map(\.name)
        self.expiringSoon = pantry.filter(\.isExpiringSoon).map(\.name)
        self.days = days
        self.profile = profile.promptDescriptor
    }
}

public struct MealPlanDTO: Decodable, Sendable {
    public struct Day: Decodable, Sendable {
        public let dayIndex: Int
        public let chefNote: String?
        public let dinner: RecipeDTO
    }
    public let title: String
    public let days: [Day]

    public func toDomain() -> MealPlan {
        MealPlan(
            title: title,
            days: days
                .sorted { $0.dayIndex < $1.dayIndex }
                .map { MealPlanDay(dayIndex: $0.dayIndex, dinner: $0.dinner.toDomain(), chefNote: $0.chefNote) }
        )
    }
}

public struct ProductGuessRequestDTO: Encodable, Sendable {
    public let barcode: String
}

public struct ProductGuessDTO: Decodable, Sendable {
    public let name: String?
    public let brand: String?
    public let category: String?
}

// MARK: - Gateway-backed service implementations

public struct ProxyVisionService: VisionServicing {
    private let client: ProxyClient
    public init(client: ProxyClient) { self.client = client }

    public func detectIngredients(in jpegData: Data) async throws -> [DetectedIngredient] {
        try await client
            .post("/v1/vision/detect", body: DetectRequestDTO(jpegData: jpegData), as: DetectResponseDTO.self)
            .toDomain()
    }
}

public struct ProxyRecipeService: RecipeGenerating {
    private let client: ProxyClient
    public init(client: ProxyClient) { self.client = client }

    public func generateInstantRecipe(ingredients: [String], profile: DietaryProfile) async throws -> Recipe {
        try await client
            .post("/v1/recipes/instant",
                  body: InstantRecipeRequestDTO(ingredients: ingredients, profile: profile),
                  as: RecipeDTO.self)
            .toDomain()
    }

    public func generateMealPlan(pantry: [PantryItem], days: Int, profile: DietaryProfile) async throws -> MealPlan {
        try await client
            .post("/v1/recipes/meal-plan",
                  body: MealPlanRequestDTO(pantry: pantry, days: days, profile: profile),
                  as: MealPlanDTO.self)
            .toDomain()
    }

    public func guessProduct(forBarcode barcode: String, hintImage: Data?) async throws -> BarcodeProduct? {
        let guess = try await client
            .post("/v1/barcode/guess", body: ProductGuessRequestDTO(barcode: barcode), as: ProductGuessDTO.self)
        guard let name = guess.name, !name.isEmpty else { return nil }
        return BarcodeProduct(
            barcode: barcode, name: name, brand: guess.brand,
            category: IngredientCategory(rawValue: guess.category ?? "") ?? .other,
            resolution: .aiGuess
        )
    }
}
