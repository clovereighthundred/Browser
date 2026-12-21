import BrowserCore
import Foundation
import Observation

@MainActor
@Observable
public final class BrowserTabs {
    struct Tab: Identifiable {
        let id: String
        let engine: any BrowserEngine
        let initialURL: URL?
    }

    struct Failure {
        enum Action {
            case open(URL?)
            case close(String)
        }

        let message: String
        let action: Action
    }

    /// Receives the tab ID, an action that opens an address in a new tab, and an error reporter.
    public typealias MakeEngine = @MainActor (
        String, @escaping @MainActor (URL) -> Void, @escaping @MainActor (String) -> Void
    ) -> any BrowserEngine

    private let api: BrowserAPI
    private let makeEngine: MakeEngine
    private(set) var tabs: [Tab] = []
    private(set) var selected: Tab?
    private(set) var isOpening = false
    private(set) var closingIDs: Set<String> = []
    private(set) var failure: Failure?
    var reportError: String?

    public init(
        api: BrowserAPI,
        makeEngine: @escaping MakeEngine
    ) {
        self.api = api
        self.makeEngine = makeEngine
    }

    func openTab(loading url: URL? = nil) async {
        // Ignore repeated New Tab presses, but never drop a link the user clicked.
        guard url != nil || !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        failure = nil

        do {
            let id = try await api.openTab()
            let engine = makeEngine(
                id,
                { [weak self] url in Task { await self?.openTab(loading: url) } },
                { [weak self] message in self?.reportError = message }
            )
            let tab = Tab(id: id, engine: engine, initialURL: url)
            tabs.append(tab)
            selected = tab
            if let url { engine.load(url) }
        } catch let error as URLError where error.code == .cannotConnectToHost {
            failure = Failure(message: "Start the local backend, then try again.", action: .open(url))
        } catch {
            failure = Failure(message: "Couldn’t open a tab. \(error.localizedDescription)", action: .open(url))
        }
    }

    func selectTab(_ id: String) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selected = tab
    }

    func closeTab(_ id: String) async {
        guard tabs.contains(where: { $0.id == id }), closingIDs.insert(id).inserted else { return }
        defer { closingIDs.remove(id) }
        failure = nil

        do {
            try await api.closeTab(id)
        } catch {
            failure = Failure(message: "Couldn’t close the tab. \(error.localizedDescription)", action: .close(id))
            return
        }

        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index).engine.stop()

        if tabs.isEmpty {
            selected = nil
            await openTab()
        } else if selected?.id == id {
            selected = tabs[min(index, tabs.count - 1)]
        }
    }

    func retry() async {
        switch failure?.action {
        case .open(let url): await openTab(loading: url)
        case .close(let id): await closeTab(id)
        case nil: break
        }
    }
}
