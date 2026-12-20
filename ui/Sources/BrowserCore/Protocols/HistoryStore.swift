import Foundation

public struct HistoryEntry: Identifiable, Codable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String?
    public let visitedAt: Date

    public init(id: UUID = UUID(), url: URL, title: String?, visitedAt: Date = Date()) {
        self.id = id
        self.url = url
        self.title = title
        self.visitedAt = visitedAt
    }
}

public protocol HistoryStore: Sendable {
    /// Returns visits ordered from newest to oldest.
    func recentEntries() async throws -> [HistoryEntry]
    func record(_ entry: HistoryEntry) async throws
}
