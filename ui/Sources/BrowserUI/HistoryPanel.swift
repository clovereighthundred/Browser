import BrowserCore
import SwiftUI

struct HistoryPanel: View {
    let store: any HistoryStore
    let open: (URL) -> Void

    @State private var entries: [HistoryEntry] = []
    @State private var error: String?
    @State private var isLoading = true
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("History")
                .font(.headline)
                .padding([.top, .horizontal], 12)

            if isLoading {
                ProgressView("Loading history…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView {
                    Label("History unavailable", systemImage: "clock")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { attempt += 1 }
                }
            } else if entries.isEmpty {
                ContentUnavailableView("No recent visits", systemImage: "clock")
            } else {
                List(entries) { entry in
                    Button {
                        open(entry.url)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title ?? entry.url.host ?? entry.url.absoluteString)
                                .lineLimit(1)
                            Text(entry.url.absoluteString)
                                .lineLimit(1)
                            Text(entry.visitedAt, format: .dateTime.month().day().hour().minute())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 360, height: 340)
        .task(id: attempt) { await loadHistory() }
    }

    private func loadHistory() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            entries = try await store.recentEntries()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
