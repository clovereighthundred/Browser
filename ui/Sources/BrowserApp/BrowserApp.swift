import AppKit
import BrowserCore
import BrowserUI
import SwiftUI

@main
struct BrowserApp: App {
    private let api: BrowserAPI
    private let tabs: BrowserTabs
    private let downloads: WebKitDownloadManager
    private let backend: BundledBackend

    init() {
        let backend = BundledBackend()
        let api = BrowserAPI(connection: { try await backend.connection() })
        let downloads = WebKitDownloadManager()
        self.backend = backend
        self.api = api
        self.downloads = downloads
        tabs = BrowserTabs(api: api) { id, onOpenTab, onReportError in
            WebKitEngine(tabID: id, api: api, downloads: downloads, onOpenTab: onOpenTab, onReportError: onReportError)
        }
        // SwiftPM runs a bare executable, so opt into regular macOS app activation.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Browser", id: "browser") {
            TabbedBrowserWindow(tabs: tabs, history: api, downloads: downloads)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    backend.stop()
                }
        }
        .defaultSize(width: 960, height: 640)
        .windowStyle(.hiddenTitleBar)
        .commands { BrowserCommands() }
    }
}
