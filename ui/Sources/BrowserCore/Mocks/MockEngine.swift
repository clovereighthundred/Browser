import AppKit
import Foundation

@MainActor
public final class MockEngine: BrowserEngine {
    public let state = BrowserState()
    public let pageView = NSView()

    private var pages: [URL] = []
    private var pageIndex = -1
    private var loadTask: Task<Void, Never>?

    public init() {}

    public func load(_ url: URL) {
        if url.host?.lowercased() == "fail.invalid" {
            simulateLoad(fails: true)
            return
        }
        pages.removeSubrange((pageIndex + 1)..<pages.count)
        pages.append(url)
        pageIndex = pages.count - 1
        updatePage()
    }

    public func goBack() {
        guard state.canGoBack else { return }
        pageIndex -= 1
        updatePage()
    }

    public func goForward() {
        guard state.canGoForward else { return }
        pageIndex += 1
        updatePage()
    }

    public func reload() {
        guard pageIndex >= 0 else { return }
        updatePage()
    }

    public func stop() {
        loadTask?.cancel()
        loadTask = nil
        state.isLoading = false
    }

    private func updatePage() {
        let url = pages[pageIndex]
        state.currentURL = url
        state.title = url.host
        state.canGoBack = pageIndex > 0
        state.canGoForward = pageIndex < pages.count - 1
        simulateLoad()
    }

    private func simulateLoad(fails: Bool = false) {
        loadTask?.cancel()
        state.loadError = nil
        state.estimatedProgress = 0.1
        state.isLoading = true

        loadTask = Task { [weak self] in
            for progress in [0.35, 0.65, 0.9] {
                do {
                    try await Task.sleep(for: .milliseconds(220))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                self?.state.estimatedProgress = progress
            }

            guard let self else { return }
            if fails {
                state.loadError = "This page couldn’t be loaded."
            } else {
                state.estimatedProgress = 1
            }
            state.isLoading = false
            loadTask = nil
        }
    }
}
