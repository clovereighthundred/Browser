import Foundation
import Observation

@MainActor
@Observable
public final class BrowserState {
    public var canGoBack = false
    public var canGoForward = false
    public var isLoading = false
    public var estimatedProgress = 0.0
    public var title: String?
    public var currentURL: URL?
    public var loadError: String?

    public init() {}
}
