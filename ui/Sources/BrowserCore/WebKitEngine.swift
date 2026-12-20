import AppKit
import Foundation
import WebKit

@MainActor
public final class WebKitEngine: NSObject, BrowserEngine, WKNavigationDelegate {
    private struct Load {
        let navigation: WKNavigation
        let commandID: UUID?
    }

    public let state = BrowserState()
    public var pageView: NSView { webView }

    private let tabID: String
    private let api: BrowserAPI
    private let downloads: WebKitDownloadManager
    private let onReportError: @MainActor (String) -> Void
    private let webView = WKWebView()
    // Keep late callbacks recognizable without retaining completed WebKit navigations.
    private let knownNavigations = NSHashTable<WKNavigation>.weakObjects()
    private var observations: [NSKeyValueObservation] = []
    private var pendingCommand: UUID?
    private var activeLoad: Load?

    public init(
        tabID: String, api: BrowserAPI, downloads: WebKitDownloadManager = WebKitDownloadManager(),
        onReportError: @escaping @MainActor (String) -> Void
    ) {
        self.tabID = tabID
        self.api = api
        self.downloads = downloads
        self.onReportError = onReportError
        super.init()
        webView.navigationDelegate = self
        observe(\.url)
        observe(\.title)
        observe(\.canGoBack)
        observe(\.canGoForward)
        observe(\.isLoading)
        observe(\.estimatedProgress)
        syncWebViewState()
    }

    public func load(_ url: URL) { send(.navigate, url: url) }
    public func goBack() { send(.back) }
    public func goForward() { send(.forward) }
    public func reload() { send(.reload) }

    public func stop() {
        pendingCommand = nil
        retireActiveLoad(reason: "Navigation was stopped.")
        webView.stopLoading()
        syncWebViewState()
    }

    private func send(_ action: BrowserAPI.Action, url: URL? = nil) {
        let token = UUID()
        pendingCommand = token
        state.loadError = nil

        // Read even a superseded reply so its server-side navigation can be closed out.
        Task { [weak self, api, tabID, onReportError] in
            do {
                let command = try await api.navigationCommand(for: tabID, action: action, url: url)
                guard let self, pendingCommand == token else {
                    Self.report(.failed("Navigation was superseded or the tab was closed."),
                                id: command.navigationId, api: api, onError: onReportError)
                    return
                }
                pendingCommand = nil
                perform(command)
            } catch {
                guard let self, pendingCommand == token else { return }
                pendingCommand = nil
                state.loadError = "Couldn’t request navigation. \(error.localizedDescription)"
            }
        }
    }

    private func perform(_ command: BrowserAPI.NavigationCommand) {
        let navigation: WKNavigation?
        switch command.action {
        case .navigate:
            navigation = command.url.flatMap { url in
                guard Self.isWebURL(url) else { return nil }
                return webView.load(URLRequest(url: url))
            }
        case .back: navigation = webView.goBack()
        case .forward: navigation = webView.goForward()
        case .reload: navigation = webView.reload()
        }

        guard let navigation else {
            let message = "WebKit couldn’t start this navigation."
            state.loadError = message
            Self.report(.failed(message), id: command.navigationId, api: api, onError: onReportError)
            return
        }
        startTracking(navigation, commandID: command.navigationId)
    }

    private func startTracking(_ navigation: WKNavigation, commandID: UUID?) {
        retireActiveLoad(reason: "Navigation was superseded.")
        knownNavigations.add(navigation)
        activeLoad = Load(navigation: navigation, commandID: commandID)
        state.loadError = nil
        syncWebViewState()
    }

    private func retireActiveLoad(reason: String) {
        let commandID = activeLoad?.commandID
        activeLoad = nil
        if let commandID {
            Self.report(.failed(reason), id: commandID, api: api, onError: onReportError)
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.shouldPerformDownload ? .download : .allow
    }

    public func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let attachment = disposition?.split(separator: ";").first?
            .trimmingCharacters(in: .whitespaces).lowercased() == "attachment"
        guard response.isForMainFrame, attachment || !response.canShowMIMEType else { return .allow }
        // A file response ends page navigation without creating a browsing-history visit.
        retireActiveLoad(reason: "The response became a download.")
        syncWebViewState()
        return .download
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        downloads.track(download)
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        downloads.track(download)
    }

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard let navigation, !knownNavigations.contains(navigation) else { return }
        pendingCommand = nil
        startTracking(navigation, commandID: nil)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let navigation, let load = activeLoad, load.navigation === navigation else { return }
        activeLoad = nil
        syncWebViewState()

        guard let url = webView.url, Self.isWebURL(url) else {
            if let id = load.commandID {
                let message = "The page didn’t finish at an HTTP or HTTPS address."
                state.loadError = message
                Self.report(.failed(message), id: id, api: api, onError: onReportError)
            }
            return
        }

        if let id = load.commandID {
            Self.report(.finished(.init(url: url, title: webView.title)), id: id, api: api, onError: onReportError)
        } else {
            let entry = HistoryEntry(url: url, title: webView.title)
            Task { [api, onReportError] in
                do {
                    try await api.record(entry)
                } catch {
                    onReportError("Couldn’t save a history visit. \(error.localizedDescription)")
                }
            }
        }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(navigation, error: error)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(navigation, error: error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let message = "The page’s WebKit process stopped."
        retireActiveLoad(reason: message)
        state.loadError = message
        syncWebViewState()
    }

    private func fail(_ navigation: WKNavigation?, error: Error) {
        guard let navigation, activeLoad?.navigation === navigation else { return }
        let message = error.localizedDescription.isEmpty ? "The page couldn’t be loaded." : error.localizedDescription
        retireActiveLoad(reason: message)
        if (error as? URLError)?.code != .cancelled { state.loadError = message }
        syncWebViewState()
    }

    private static func isWebURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    private static func report(
        _ result: BrowserAPI.NavigationResult,
        id: UUID,
        api: BrowserAPI,
        onError: @escaping @MainActor (String) -> Void
    ) {
        Task {
            do {
                try await api.report(result, for: id)
            } catch {
                onError("Couldn’t save a navigation result. \(error.localizedDescription)")
            }
        }
    }

    private func observe<Value>(_ keyPath: KeyPath<WKWebView, Value>) {
        observations.append(webView.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.syncWebViewState() }
        })
    }

    private func syncWebViewState() {
        state.canGoBack = webView.canGoBack
        state.canGoForward = webView.canGoForward
        state.isLoading = webView.isLoading || activeLoad != nil
        state.estimatedProgress = webView.estimatedProgress
        state.title = webView.title
        state.currentURL = webView.url
    }
}
