import AppKit
import BrowserCore
import SwiftUI

public struct TabbedBrowserWindow: View {
    private let tabs: BrowserTabs
    private let history: any HistoryStore
    private let downloads: any DownloadManager
    @State private var showHistory = false
    @State private var showDownloads = false
    @State private var addressFocusRequest = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(tabs: BrowserTabs, history: any HistoryStore, downloads: any DownloadManager) {
        self.tabs = tabs
        self.history = history
        self.downloads = downloads
    }

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()

            if let failure = tabs.failure {
                notice(failure.message, button: "Retry") { Task { await tabs.retry() } }
            }
            if let error = tabs.reportError {
                notice(error, button: "Dismiss") { tabs.reportError = nil }
            }

            if let tab = tabs.selected {
                BrowserWindow(
                    engine: tab.engine, history: history, downloads: downloads,
                    showHistory: $showHistory, showDownloads: $showDownloads,
                    addressFocusRequest: addressFocusRequest
                )
                .disabled(tabs.closingIDs.contains(tab.id))
                .id(tab.id)
            } else if tabs.isOpening {
                ProgressView("Opening a tab…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("No tabs open", systemImage: "rectangle")
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .focusedSceneValue(\.browserActions, actions)
        .onChange(of: tabs.selected?.id) {
            showHistory = false
            showDownloads = false
        }
        .task {
            if tabs.tabs.isEmpty, tabs.failure == nil { await tabs.openTab() }
        }
    }

    private var actions: BrowserActions {
        var actions = BrowserActions()
        if !tabs.isOpening { actions.newTab = openTab }
        if let tab = tabs.selected, !tabs.closingIDs.contains(tab.id) {
            actions.closeTab = { closeTab(tab.id) }
            actions.focusAddress = { addressFocusRequest += 1 }
            actions.history = {
                showDownloads = false
                showHistory.toggle()
            }
            actions.downloads = {
                showHistory = false
                showDownloads.toggle()
            }
            if tab.engine.state.canGoBack { actions.back = { tab.engine.goBack() } }
            if tab.engine.state.canGoForward { actions.forward = { tab.engine.goForward() } }
            if tab.engine.state.currentURL != nil { actions.reload = { tab.engine.reload() } }
        }
        return actions
    }

    private var tabBar: some View {
        GeometryReader { geometry in
            let count = CGFloat(tabs.tabs.count)
            let tabSpace = max(0, geometry.size.width - 60)
            let hasOverflow = count * 112 - 4 > tabSpace
            let available = max(0, tabSpace - (hasOverflow ? 34 : 0))
            let capacity = max(1, Int((available + 4) / 112))
            let selectedIndex = tabs.tabs.firstIndex { $0.id == tabs.selected?.id } ?? 0
            let firstVisible = max(0, selectedIndex - capacity + 1)
            let visibleTabs = tabs.tabs.dropFirst(firstVisible).prefix(capacity)
            let visibleCount = CGFloat(visibleTabs.count)
            let tabWidth = min(184, max(108, (available + 4) / max(1, visibleCount) - 4))

            HStack(spacing: 4) {
                ForEach(visibleTabs) { tab in
                    let state = tab.engine.state
                    BrowserTabItem(
                        title: state.title ?? state.currentURL?.host ?? "New Tab",
                        selected: tab.id == tabs.selected?.id,
                        closing: tabs.closingIDs.contains(tab.id),
                        select: { tabs.selectTab(tab.id) },
                        close: { closeTab(tab.id) }
                    )
                    .frame(width: tabWidth)
                }

                ChromeIconButton(title: "New Tab", symbol: "plus", action: openTab)
                    .disabled(tabs.isOpening)
                if hasOverflow { tabMenu }
                TitleBarDragArea()
                    .frame(minWidth: 24, maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 28)
        .padding(.vertical, 4)
        // The title is hidden, but the native window buttons still occupy this area.
        .padding(.leading, 80)
        .padding(.trailing, 8)
        .background {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                Rectangle().fill(.regularMaterial)
            }
        }
    }

    private var tabMenu: some View {
        Menu {
            ForEach(tabs.tabs) { tab in
                Button { tabs.selectTab(tab.id) } label: {
                    let title = tab.engine.state.title ?? tab.engine.state.currentURL?.host ?? "New Tab"
                    if tab.id == tabs.selected?.id {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            Label("All Tabs", systemImage: "chevron.down")
                .labelStyle(.iconOnly)
                .frame(width: 26, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("All Tabs")
    }

    private func openTab() {
        Task { await tabs.openTab() }
    }

    private func closeTab(_ id: String) {
        Task { await tabs.closeTab(id) }
    }

    private func notice(_ message: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(message)
                .font(.callout)
            Spacer()
            Button(button, action: action)
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct BrowserTabItem: View {
    let title: String
    let selected: Bool
    let closing: Bool
    let select: () -> Void
    let close: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false
    @FocusState private var titleFocused: Bool
    @FocusState private var closeFocused: Bool

    var body: some View {
        let showClose = selected || hovered || closeFocused
        let shape = RoundedRectangle(cornerRadius: 7)

        HStack(spacing: 0) {
            Button(action: select) {
                Label(title, systemImage: "globe")
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(selected || hovered ? .primary : .secondary)
            .focused($titleFocused)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(title)

            Button(action: close) {
                Label("Close \(title)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.caption2.weight(.semibold))
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($closeFocused)
            .opacity(showClose ? 1 : 0)
            .allowsHitTesting(showClose)
            .disabled(closing)
            .help("Close Tab")
        }
        .background(shape.fill(Color.primary.opacity(selected ? 0.10 : hovered ? 0.06 : 0)))
        .overlay {
            if titleFocused || closeFocused || (selected && contrast == .increased) {
                shape.strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if selected {
                Capsule().fill(Color.accentColor)
                    .frame(width: 22, height: 2)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("Select Tab", action: select).disabled(selected)
            Button("Close Tab", action: close).disabled(closing)
        }
    }
}
