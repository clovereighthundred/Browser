import AppKit
import BrowserCore
import SwiftUI

public struct TabbedBrowserWindow: View {
    private let tabs: BrowserTabs
    private let history: any HistoryStore
    private let downloads: any DownloadManager
    @State private var trafficLightInset: CGFloat = 80
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(tabs: BrowserTabs, history: any HistoryStore, downloads: any DownloadManager) {
        self.tabs = tabs
        self.history = history
        self.downloads = downloads
    }

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            BrowserWindow(tabs: tabs, history: history, downloads: downloads)
        }
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 260, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.container, edges: .top)
        .task {
            if tabs.tabs.isEmpty, tabs.failure == nil { await tabs.openTab() }
        }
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
                    .transition(.opacity.combined(with: .offset(x: 6)))
                }

                ChromeIconButton(title: "New Tab", symbol: "plus", action: openTab)
                    .disabled(tabs.isOpening)
                if hasOverflow { tabMenu }
                TitleBarDragArea()
                    .frame(minWidth: 24, maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: tabs.tabs.map(\.id))
        }
        .frame(height: 30)
        .padding(.vertical, 4)
        .padding(.leading, trafficLightInset)
        .padding(.trailing, 8)
        .background {
            WindowButtonInset(inset: $trafficLightInset)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .background {
            Color(nsColor: .windowBackgroundColor)
                .overlay(Color.primary.opacity(0.05))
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
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 0) {
            Button(action: select) {
                Label(title, systemImage: "globe")
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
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
                    .frame(width: 26, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($closeFocused)
            .opacity(showClose ? 1 : 0.01)
            .allowsHitTesting(showClose)
            .disabled(closing)
            .help("Close Tab")
        }
        .background {
            if selected {
                shape.fill(Color(nsColor: .controlBackgroundColor))
                shape.strokeBorder(Color.primary.opacity(0.12))
            } else if hovered {
                shape.fill(Color.primary.opacity(0.07))
            }
        }
        .overlay {
            if titleFocused || closeFocused || (selected && contrast == .increased) {
                shape.strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("Select Tab", action: select).disabled(selected)
            Button("Close Tab", action: close).disabled(closing)
        }
    }
}
