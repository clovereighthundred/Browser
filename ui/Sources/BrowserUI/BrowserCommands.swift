import AppKit
import SwiftUI

struct BrowserActions {
    var newTab: (() -> Void)?
    var closeTab: (() -> Void)?
    var focusAddress: (() -> Void)?
    var back: (() -> Void)?
    var forward: (() -> Void)?
    var reload: (() -> Void)?
    var history: (() -> Void)?
    var downloads: (() -> Void)?
}

extension FocusedValues {
    private struct BrowserActionsKey: FocusedValueKey {
        typealias Value = BrowserActions
    }

    var browserActions: BrowserActions? {
        get { self[BrowserActionsKey.self] }
        set { self[BrowserActionsKey.self] = newValue }
    }
}

public struct BrowserCommands: Commands {
    @FocusedValue(\.browserActions) private var actions

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .newItem) {
            command("New Tab", key: "t", action: actions?.newTab)
        }
        CommandGroup(replacing: .saveItem) {
            command("Close Tab", key: "w", action: actions?.closeTab)
            Button("Close Window") { NSApp.mainWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(actions == nil)
        }
        CommandMenu("Navigate") {
            command("Open Location", key: "l", action: actions?.focusAddress)
            Divider()
            command("Back", key: "[", action: actions?.back)
            command("Forward", key: "]", action: actions?.forward)
            command("Reload", key: "r", action: actions?.reload)
            Divider()
            command("Show History", key: "y", action: actions?.history)
            Button("Show Downloads") { actions?.downloads?() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(actions?.downloads == nil)
        }
    }

    private func command(_ title: String, key: KeyEquivalent, action: (() -> Void)?) -> some View {
        Button(title) { action?() }
            .keyboardShortcut(key)
            .disabled(action == nil)
    }
}
