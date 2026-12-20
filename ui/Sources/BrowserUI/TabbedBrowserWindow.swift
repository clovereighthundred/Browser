import SwiftUI

public struct TabbedBrowserWindow: View {
    private let tabs: BrowserTabs

    public init(tabs: BrowserTabs) {
        self.tabs = tabs
    }

    public var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()

            BrowserWindow(engine: tabs.selected.engine)
                .id(tabs.selected.id)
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
                .onChange(of: tabs.selected.id) { _, id in
                    proxy.scrollTo(id)
                }
            }

            Button(action: tabs.openTab) {
                Label("New Tab", systemImage: "plus")
                    .labelStyle(.iconOnly)
            }
            .help("New Tab")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func tabItem(_ tab: BrowserTabs.Tab) -> some View {
        let title = tab.engine.state.title ?? "New Tab"
        let isSelected = tab.id == tabs.selected.id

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
                tabs.closeTab(tab.id)
            } label: {
                Label("Close \(title)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .font(.caption2)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .help("Close Tab")
        }
        .buttonStyle(.plain)
        .frame(width: 164)
        .background(
            isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 6)
        )
    }
}
