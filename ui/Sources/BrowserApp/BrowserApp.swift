import AppKit
import BrowserCore
import BrowserUI
import SwiftUI

@main
struct BrowserApp: App {
    private let tabs = BrowserTabs { MockEngine() }

    init() {
        // SwiftPM runs a bare executable, so opt into regular macOS app activation.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Browser", id: "browser") {
            TabbedBrowserWindow(tabs: tabs)
        }
        .defaultSize(width: 960, height: 640)
    }
}
