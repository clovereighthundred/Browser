import AppKit
import BrowserCore
import BrowserUI
import SwiftUI

@main
struct BrowserApp: App {
    private let api: BrowserAPI
    private let tabs: BrowserTabs

    init() {
        let api = BrowserAPI()
        self.api = api
        tabs = BrowserTabs(api: api) { id, onReportError in
            WebKitEngine(tabID: id, api: api, onReportError: onReportError)
        }
        // SwiftPM runs a bare executable, so opt into regular macOS app activation.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Browser", id: "browser") {
            TabbedBrowserWindow(tabs: tabs, history: api)
        }
        .defaultSize(width: 960, height: 640)
    }
}
