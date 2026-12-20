import AppKit
import BrowserCore
import BrowserUI
import SwiftUI

@main
struct BrowserApp: App {
    private let api: BrowserAPI
    private let tabs: BrowserTabs
    private let downloads: WebKitDownloadManager

    init() {
        let api = BrowserAPI()
        let downloads = WebKitDownloadManager()
        self.api = api
        self.downloads = downloads
        tabs = BrowserTabs(api: api) { id, onReportError in
            WebKitEngine(tabID: id, api: api, downloads: downloads, onReportError: onReportError)
        }
        // SwiftPM runs a bare executable, so opt into regular macOS app activation.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Browser", id: "browser") {
            TabbedBrowserWindow(tabs: tabs, history: api, downloads: downloads)
        }
        .defaultSize(width: 960, height: 640)
        .windowStyle(.hiddenTitleBar)
        .commands { BrowserCommands() }
    }
}
