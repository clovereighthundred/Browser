import Combine
import Foundation

public struct DownloadItem: Identifiable, Sendable {
    public enum Status: Sendable {
        case active(progress: Double?)
        case completed(fileURL: URL)
        case failed(message: String)
    }

    public let id: UUID
    public let filename: String
    public let status: Status

    public init(id: UUID, filename: String, status: Status) {
        self.id = id
        self.filename = filename
        self.status = status
    }
}

@MainActor
public protocol DownloadManager: AnyObject {
    /// Emits the current list on subscription and subsequent updates on the main actor.
    var items: AnyPublisher<[DownloadItem], Never> { get }
}
