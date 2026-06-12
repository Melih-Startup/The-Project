//
//  NetworkAdapters.swift
//  PantryPal · Data/Network  (iOS ADAPTERS)
//

import Foundation

// MARK: - Open Food Facts (Decision #5: first stop in the barcode chain)

public struct OpenFoodFactsService: BarcodeProductLookup {
    private let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    public func lookup(barcode: String) async throws -> BarcodeProduct? {
        let sanitized = barcode.filter(\.isNumber)
        guard (8...14).contains(sanitized.count) else { return nil }

        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(sanitized).json?fields=product_name,brands,categories_tags") else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: 8)   // fast-fail: AI fallback is waiting
        // OFF asks API consumers to identify themselves:
        request.setValue("PantryPal/1.0 (support@pantrypal.app)", forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) }
        catch { throw PantryPalError.network(error.localizedDescription) }

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }

        struct OFFEnvelope: Decodable {
            struct Product: Decodable {
                let product_name: String?
                let brands: String?
                let categories_tags: [String]?
            }
            let status: Int
            let product: Product?
        }

        guard let envelope = try? JSONDecoder().decode(OFFEnvelope.self, from: data),
              envelope.status == 1,
              let name = envelope.product?.product_name,
              !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil   // unindexed → caller falls through to AI guess
        }

        return BarcodeProduct(
            barcode: sanitized,
            name: name,
            brand: envelope.product?.brands?.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces),
            category: Self.mapCategory(envelope.product?.categories_tags ?? []),
            resolution: .openFoodFacts
        )
    }

    private static func mapCategory(_ tags: [String]) -> IngredientCategory {
        let joined = tags.joined(separator: " ")
        if joined.contains("vegetable") || joined.contains("fruit") { return .produce }
        if joined.contains("meat") || joined.contains("fish") || joined.contains("egg") { return .protein }
        if joined.contains("dairies") || joined.contains("cheese") || joined.contains("milk") { return .dairy }
        if joined.contains("cereal") || joined.contains("bread") || joined.contains("pasta") { return .grain }
        if joined.contains("frozen") { return .frozen }
        if joined.contains("beverage") || joined.contains("drink") { return .beverage }
        if joined.contains("spice") || joined.contains("condiment") { return .spice }
        return .pantry
    }
}

// MARK: - Anonymous-first session (Decision #7)
//
// Production: swap the body of `currentAccessToken()` for the Supabase SDK —
//   let session = try await supabase.auth.session  (auto signInAnonymously on first run)
// or Firebase Anonymous Auth. The interface stays identical, which is the
// whole point: the ProxyClient and everything above it never change.

public actor AnonymousSessionProvider: SessionTokenProviding {
    private var cachedToken: String?
    private var expiry: Date = .distantPast
    private let config: ProxyConfiguration

    public init(config: ProxyConfiguration) { self.config = config }

    public func currentAccessToken() async throws -> String {
        if let token = cachedToken, expiry > .now.addingTimeInterval(60) {
            return token
        }
        // ── Supabase anonymous sign-in over the GoTrue REST endpoint ──
        var request = URLRequest(url: config.baseURL.appending(path: "/auth/v1/signup"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = Data("{}".utf8)   // anonymous: no credentials

        struct TokenDTO: Decodable {
            let access_token: String
            let expires_in: Int
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let dto = try? JSONDecoder().decode(TokenDTO.self, from: data) else {
            throw PantryPalError.network("Could not establish a session.")
        }
        cachedToken = dto.access_token
        expiry = .now.addingTimeInterval(TimeInterval(dto.expires_in))
        return dto.access_token
    }
}
