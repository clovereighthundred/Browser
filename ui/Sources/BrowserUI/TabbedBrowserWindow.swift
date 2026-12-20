import BrowserCore
import SwiftUI

public struct TabbedBrowserWindow: View {
    private let tabs: BrowserTabs
    private let history: any HistoryStore
    @State private var showHistory = false

    public init(tabs: BrowserTabs, history: any HistoryStore) {
        self.tabs = tabs
        self.history = history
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
                BrowserWindow(engine: tab.engine)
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
        .task {
            if tabs.tabs.isEmpty, tabs.failure == nil { await tabs.openTab() }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(tabs.tabs) { tab in
                            tabItem(tab)
                                .id(tab.id)
                        }
                    }
                }
                .frame(height: 28)
                .scrollIndicators(.hidden)
                .onChange(of: tabs.selected?.id) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }

            Button {
                Task { await tabs.openTab() }
            } label: {
                Label("New Tab", systemImage: "plus")
                    .labelStyle(.iconOnly)
            }
            .disabled(tabs.isOpening)
            .help("New Tab")

            Button {
                showHistory.toggle()
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
                    .labelStyle(.iconOnly)
            }
            .help("History")
            .disabled(tabs.selected == nil)
            .popover(isPresented: $showHistory) {
                HistoryPanel(store: history) { url in
                    guard let tab = tabs.selected else { return }
                    showHistory = false
                    tab.engine.load(url)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func tabItem(_ tab: BrowserTabs.Tab) -> some View {
        let title = tab.engine.state.title ?? "New Tab"
        let isSelected = tab.id == tabs.selected?.id

        return HStack(spacing: 0) {
            Button {
                tabs.selectTab(tab.id)
            } label: {
                Text(title)
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .help(title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Button {
                Task { await tabs.closeTab(tab.id) }
            } label: {
                Label("Close \(title)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.caption2)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .disabled(tabs.closingIDs.contains(tab.id))
            .help("Close Tab")
        }
        .buttonStyle(.plain)
        .frame(width: 164)
        .background(
            isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 6)
        )
    }

    private func notice(_ message: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(message)
                .font(.callout)
            Spacer()
            Button(button, action: action)
        }
        .padding(12)
        .background(.bar)
    }
}
