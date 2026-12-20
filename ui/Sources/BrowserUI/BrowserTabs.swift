import BrowserCore
import Foundation
import Observation

@MainActor
@Observable
public final class BrowserTabs {
    struct Tab: Identifiable {
        let id = UUID()
        let engine: any BrowserEngine
    }

    private let makeEngine: @MainActor () -> any BrowserEngine
    private(set) var tabs: [Tab]
    private(set) var selected: Tab

    public init(makeEngine: @escaping @MainActor () -> any BrowserEngine) {
        self.makeEngine = makeEngine
        let firstTab = Tab(engine: makeEngine())
        tabs = [firstTab]
        selected = firstTab
    }

    func openTab() {
        let tab = Tab(engine: makeEngine())
        tabs.append(tab)
        selected = tab
    }

    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selected = tab
    }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index).engine.stop()

        if tabs.isEmpty {
            openTab()
        } else if selected.id == id {
            selected = tabs[min(index, tabs.count - 1)]
        }
    }
}
