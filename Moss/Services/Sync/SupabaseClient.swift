import Foundation

/// Small dependency-free client for the parts of Supabase the app uses: auth
/// (anonymous sign-in + token refresh), PostgREST select/upsert and Storage upload.
actor SupabaseClient {
    struct Session: Codable, Sendable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: String
    }

    enum ClientError: LocalizedError {
        case http(status: Int, body: String)

        var errorDescription: String? {
            switch self {
            case .http(let status, let body):
                "Server error \(status): \(body.prefix(200))"
            }
        }
    }

    private static let sessionAccount = "supabase-session"

    let config: SupabaseConfig
    private let urlSession: URLSession
    private var session: Session?

    init(config: SupabaseConfig) {
        self.config = config
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        urlSession = URLSession(configuration: configuration)
        if let data = Keychain.load(account: Self.sessionAccount) {
            session = try? JSONDecoder().decode(Session.self, from: data)
        }
    }

    // MARK: Auth

    /// A valid session, refreshing or signing in anonymously as needed.
    /// Proper accounts (email / Sign in with Apple) come with the profile screens;
    /// Supabase can link an anonymous user to an account later, keeping its data.
    func validSession() async throws -> Session {
        if let session, session.expiresAt.timeIntervalSinceNow > 60 {
            return session
        }
        if let session {
            do {
                return try await refresh(session)
            } catch ClientError.http(let status, _) where (400..<500).contains(status) {
                // Refresh token revoked or expired: start over.
                clearSession()
            }
        }
        return try await signInAnonymously()
    }

    private func signInAnonymously() async throws -> Session {
        var request = URLRequest(url: endpoint("auth/v1/signup"))
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        return try await authenticate(request)
    }

    private func refresh(_ session: Session) async throws -> Session {
        var components = URLComponents(url: endpoint("auth/v1/token"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(["refresh_token": session.refreshToken])
        return try await authenticate(request)
    }

    private func authenticate(_ request: URLRequest) async throws -> Session {
        var request = request
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let data = try await perform(request)
        let response = try JSONDecoder().decode(AuthResponse.self, from: data)
        let expiresAt = response.expiresAt.map { Date(timeIntervalSince1970: $0) }
            ?? Date().addingTimeInterval(response.expiresIn ?? 3600)
        let session = Session(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expiresAt: expiresAt,
            userID: response.user.id
        )
        self.session = session
        if let encoded = try? JSONEncoder().encode(session) {
            Keychain.save(encoded, account: Self.sessionAccount)
        }
        return session
    }

    private func clearSession() {
        session = nil
        Keychain.delete(account: Self.sessionAccount)
    }

    // MARK: Data

    /// GET /rest/v1/<table>. Public tables only need the anon key.
    func select<T: Decodable>(_ table: String, query: [URLQueryItem], authenticated: Bool = false) async throws -> T {
        var components = URLComponents(url: endpoint("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        let data = try await send(request, authenticated: authenticated)
        return try JSONDecoder.moss.decode(T.self, from: data)
    }

    /// Insert-or-update rows by primary key.
    func upsert<T: Encodable>(_ table: String, rows: [T]) async throws {
        guard !rows.isEmpty else { return }
        var request = URLRequest(url: endpoint("rest/v1/\(table)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder.moss.encode(rows)
        _ = try await send(request, authenticated: true)
    }

    /// Deletes a row by primary key. Deleting a row that isn't there succeeds.
    func delete(_ table: String, id: UUID) async throws {
        var components = URLComponents(url: endpoint("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "DELETE"
        _ = try await send(request, authenticated: true)
    }

    /// Removes files from a Storage bucket.
    func removeFiles(bucket: String, paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        var request = URLRequest(url: endpoint("storage/v1/object/\(bucket)"))
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["prefixes": paths])
        _ = try await send(request, authenticated: true)
    }

    /// Uploads (or replaces) a file in a Storage bucket.
    func upload(bucket: String, path: String, data: Data, contentType: String) async throws {
        var request = URLRequest(url: endpoint("storage/v1/object/\(bucket)/\(path)"))
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.httpBody = data
        _ = try await send(request, authenticated: true)
    }

    // MARK: Plumbing

    private func send(_ request: URLRequest, authenticated: Bool) async throws -> Data {
        var request = request
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        let token = authenticated ? try await validSession().accessToken : config.anonKey
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            return try await perform(request)
        } catch ClientError.http(let status, _) where status == 401 && authenticated {
            // Token rejected (e.g. revoked): get a fresh one and retry once.
            if let session { _ = try? await refresh(session) }
            request.setValue("Bearer \(try await validSession().accessToken)", forHTTPHeaderField: "Authorization")
            return try await perform(request)
        }
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw ClientError.http(status: status, body: String(decoding: data, as: UTF8.self))
        }
        return data
    }

    private func endpoint(_ path: String) -> URL {
        config.url.appending(path: path)
    }
}

private struct AuthResponse: Decodable {
    struct User: Decodable { let id: String }

    let accessToken: String
    let refreshToken: String
    let expiresIn: Double?
    let expiresAt: Double?
    let user: User

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case expiresAt = "expires_at"
        case user
    }
}
