import Foundation

public struct BrowserAPI: HistoryStore {
    enum Action: String, Decodable {
        case navigate, back, forward, reload
    }

    struct NavigationCommand: Decodable {
        let action: Action
        let tabId: String
        let navigationId: UUID
        let url: URL?
    }

    enum NavigationResult {
        case finished(Visit)
        case failed(String)
    }

    struct Visit: Encodable {
        let url: URL
        let title: String?
    }

    private struct TabCommand: Decodable {
        let action: String
        let tabId: String
    }

    private struct HistoryVisit: Decodable {
        let visitId: UUID
        let url: URL
        let title: String?
        let visitedAt: Date
    }

    private struct ResultBody: Encodable {
        let event: String
        var url: URL? = nil
        var title: String? = nil
        var error: String? = nil
    }

    private enum APIError: LocalizedError {
        case invalidResponse
        case status(Int)

        var errorDescription: String? {
            switch self {
            case .invalidResponse: "The backend returned an unexpected response."
            case .status(let code): "The backend returned HTTP \(code)."
            }
        }
    }

    private let connection: @Sendable () async throws -> (baseURL: URL, token: String?)
    private let session: URLSession

    public init(baseURL: URL = URL(string: "http://127.0.0.1:8000")!, session: URLSession = .shared) {
        self.init(session: session) { (baseURL, nil) }
    }

    public init(session: URLSession = .shared, connection: @escaping @Sendable () async throws -> (URL, String?)) {
        self.session = session
        self.connection = connection
    }

    public func openTab() async throws -> String {
        let data = try await send(request("POST", ["tabs"]), expecting: [202])
        let command = try JSONDecoder().decode(TabCommand.self, from: data)
        guard command.action == "open_tab", !command.tabId.isEmpty else {
            throw APIError.invalidResponse
        }
        return command.tabId
    }

    public func closeTab(_ tabID: String) async throws {
        let data = try await send(request("DELETE", ["tabs", tabID]), expecting: [202])
        let command = try JSONDecoder().decode(TabCommand.self, from: data)
        guard command.action == "close_tab", command.tabId == tabID else {
            throw APIError.invalidResponse
        }
    }

    func navigationCommand(for tabID: String, action: Action, url: URL?) async throws -> NavigationCommand {
        let body = try url.map { try JSONEncoder().encode(Visit(url: $0, title: nil)) }
        let request = try await request("POST", ["tabs", tabID, action.rawValue], body: body)
        let data = try await send(request, expecting: [202])
        let command = try JSONDecoder().decode(NavigationCommand.self, from: data)
        guard command.action == action, command.tabId == tabID else {
            throw APIError.invalidResponse
        }
        return command
    }

    func report(_ result: NavigationResult, for navigationID: UUID) async throws {
        let body: ResultBody
        switch result {
        case .finished(let visit):
            body = ResultBody(event: "navigation.finished", url: visit.url, title: visit.title)
        case .failed(let error):
            body = ResultBody(event: "navigation.failed", error: error)
        }
        let data = try JSONEncoder().encode(body)
        let request = try await request("PUT", ["navigations", navigationID.uuidString, "result"], body: data)
        try await write(request, expecting: [200])
    }

    public func recentEntries() async throws -> [HistoryEntry] {
        let base = try await request("GET", ["history"])
        var request = base
        request.url = base.url?.appending(queryItems: [URLQueryItem(name: "limit", value: "50")])
        let data = try await send(request, expecting: [200])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let timestamp = try value.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: timestamp) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: timestamp) { return date }
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid history timestamp")
        }
        return try decoder.decode([HistoryVisit].self, from: data).map {
            HistoryEntry(id: $0.visitId, url: $0.url, title: $0.title, visitedAt: $0.visitedAt)
        }
    }

    public func record(_ entry: HistoryEntry) async throws {
        let body = try JSONEncoder().encode(Visit(url: entry.url, title: entry.title))
        let request = try await request("PUT", ["history", entry.id.uuidString], body: body)
        try await write(request, expecting: [200, 201])
    }

    private func request(_ method: String, _ path: [String], body: Data? = nil) async throws -> URLRequest {
        let (baseURL, token) = try await connection()
        let url = path.reduce(baseURL) { $0.appending(component: $1) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = method
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func send(_ request: URLRequest, expecting statuses: Set<Int>) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard statuses.contains(response.statusCode) else { throw APIError.status(response.statusCode) }
        return data
    }

    private func write(_ request: URLRequest, expecting statuses: Set<Int>) async throws {
        do {
            _ = try await send(request, expecting: statuses)
        } catch let error as URLError where error.code != .cancelled {
            _ = try await send(request, expecting: statuses)
        } catch APIError.status(let code) where (500...599).contains(code) {
            _ = try await send(request, expecting: statuses)
        }
    }
}
