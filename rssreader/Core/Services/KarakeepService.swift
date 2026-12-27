import Combine
import Foundation

/// Where the Karakeep API key lives: on this device, as the server address does.
protocol APIKeyStoring {
    func loadLocal() throws -> String?
    /// The iCloud Keychain copy that earlier builds saved. It is only read: other devices may still depend on it.
    func loadShared() throws -> String?
    func saveLocal(_ key: String) throws
    func deleteLocal() throws
}

struct KeychainAPIKeyStore: APIKeyStoring {
    private static let account = "rssreader_karakeep_api_key"

    func loadLocal() throws -> String? { try KeychainHelper.retrieveLocal(key: Self.account) }
    func loadShared() throws -> String? { try KeychainHelper.retrieve(key: Self.account) }
    func saveLocal(_ key: String) throws { try KeychainHelper.saveLocal(key: Self.account, value: key) }
    func deleteLocal() throws { try KeychainHelper.deleteLocal(key: Self.account) }
}

/// For previews, demo mode and tests.
final class InMemoryAPIKeyStore: APIKeyStoring {
    var local: String?
    var shared: String?

    init(local: String? = nil, shared: String? = nil) {
        self.local = local
        self.shared = shared
    }

    func loadLocal() throws -> String? { local }
    func loadShared() throws -> String? { shared }
    func saveLocal(_ key: String) throws { local = key }
    func deleteLocal() throws { local = nil }
}

@MainActor
final class KarakeepService: ObservableObject {
    struct SaveFeedback {
        let id = UUID()
        let message: String
        var bookmarkLinks: KarakeepClient.BookmarkLinks?
        var isError = false
    }

    private static let serverKey = "rssreader_karakeep_server"
    private let defaults: UserDefaults
    private let keys: any APIKeyStoring

    @Published private(set) var serverURL: String
    @Published private(set) var isSaving = false
    @Published var saveFeedback: SaveFeedback?

    var isConfigured: Bool { !serverURL.isEmpty }

    init(defaults: UserDefaults, keys: any APIKeyStoring) {
        self.defaults = defaults
        self.keys = keys
        serverURL = defaults.string(forKey: Self.serverKey) ?? ""
        // Takes this device's copy now, before another device can remove the shared one.
        if isConfigured { _ = try? loadAPIKey() }
    }

    func loadAPIKey() throws -> String {
        if let key = try keys.loadLocal() { return key }
        guard isConfigured, let shared = try keys.loadShared() else { return "" }
        try? keys.saveLocal(shared)
        return shared
    }

    func configure(server: String, apiKey: String) throws {
        let normalizedURL = try KarakeepClient.serverURL(from: server).absoluteString
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw KarakeepClient.APIError.missingAPIKey }
        try keys.saveLocal(trimmedKey)
        defaults.set(normalizedURL, forKey: Self.serverKey)
        serverURL = normalizedURL
    }

    func disconnect() throws {
        try keys.deleteLocal()
        defaults.removeObject(forKey: Self.serverKey)
        serverURL = ""
    }

    func save(_ item: FeedItem) async throws -> KarakeepClient.SaveResult {
        guard let articleURL = item.url else { throw KarakeepClient.APIError.invalidArticleURL }
        isSaving = true
        defer { isSaving = false }
        let request = try KarakeepClient.makeSaveRequest(
            server: serverURL, apiKey: loadAPIKey(), articleURL: articleURL, title: item.title
        )
        return try await KarakeepClient.save(request: request)
    }
}
