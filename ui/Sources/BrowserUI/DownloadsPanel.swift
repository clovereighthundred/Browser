import AppKit
import BrowserCore
import SwiftUI

struct DownloadsPanel: View {
    let manager: any DownloadManager
    @State private var items: [DownloadItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Downloads")
                .font(.headline)
                .padding([.top, .horizontal], 12)

            if items.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle")
            } else {
                List(items) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "doc")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.filename)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            status(of: item)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 360, height: items.isEmpty ? 170 : 320)
        .onReceive(manager.items) { items = $0 }
    }

    @ViewBuilder
    private func status(of item: DownloadItem) -> some View {
        switch item.status {
        case .active(let progress):
            if let progress {
                ProgressView(value: progress) {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption)
                }
                .accessibilityLabel("Download progress")
            } else {
                ProgressView("Downloading…")
                    .progressViewStyle(.linear)
                    .font(.caption)
            }
        case .completed(let url):
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .buttonStyle(.link)
                .font(.caption)
                .accessibilityLabel("Show \(item.filename) in Finder")
        case .failed(let message):
            Label("Failed. \(message)", systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
