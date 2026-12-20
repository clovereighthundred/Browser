import AppKit
import BrowserCore
import SwiftUI

struct BrowserWindow: View {
    let engine: any BrowserEngine
    let history: any HistoryStore
    let downloads: any DownloadManager
    @Binding var showHistory: Bool
    @Binding var showDownloads: Bool
    let addressFocusRequest: Int

    @State private var address = ""
    @State private var invalidAddress = false
    @FocusState private var addressFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    init(
        engine: any BrowserEngine, history: any HistoryStore, downloads: any DownloadManager,
        showHistory: Binding<Bool>, showDownloads: Binding<Bool>,
        addressFocusRequest: Int
    ) {
        self.engine = engine
        self.history = history
        self.downloads = downloads
        _showHistory = showHistory
        _showDownloads = showDownloads
        self.addressFocusRequest = addressFocusRequest
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if engine.state.isLoading { progressLine }

            if invalidAddress {
                statusMessage("Enter a valid web address, such as example.com.")
            } else if let error = engine.state.loadError {
                statusMessage(error)
            }

            NativePageView(view: engine.pageView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
        }
        .onAppear {
            if engine.state.currentURL == nil { addressFocused = true }
        }
        .onChange(of: addressFocusRequest) { focusAddress() }
        .onChange(of: engine.state.currentURL, initial: true) { syncAddress() }
        .onChange(of: engine.state.loadError) { _, error in
            if error != nil, engine.state.currentURL != nil { syncAddress() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                navigationButton("Back", symbol: "arrow.left", enabled: engine.state.canGoBack) {
                    engine.goBack()
                }
                navigationButton("Forward", symbol: "arrow.right", enabled: engine.state.canGoForward) {
                    engine.goForward()
                }
                navigationButton("Reload", symbol: "arrow.clockwise", enabled: engine.state.currentURL != nil) {
                    engine.reload()
                }
            }

            addressField

            ChromeIconButton(title: "History", symbol: "clock.arrow.circlepath", isSelected: showHistory) {
                showDownloads = false
                showHistory.toggle()
            }
            .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                HistoryPanel(store: history) { url in
                    showHistory = false
                    engine.load(url)
                }
            }

            ChromeIconButton(title: "Downloads", symbol: "arrow.down.circle", isSelected: showDownloads) {
                showHistory = false
                showDownloads.toggle()
            }
            .popover(isPresented: $showDownloads, arrowEdge: .bottom) {
                DownloadsPanel(manager: downloads)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var addressField: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return HStack(spacing: 8) {
            Image(systemName: "globe")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Enter a web address", text: $address)
                .accessibilityLabel("Web address")
                .textFieldStyle(.plain)
                .font(.callout)
                .disableAutocorrection(true)
                .focused($addressFocused)
                .onChange(of: address) { invalidAddress = false }
                .onSubmit(submitAddress)
                .onExitCommand {
                    syncAddress()
                    addressFocused = false
                }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay {
            shape.strokeBorder(
                addressFocused ? Color.accentColor : Color.primary.opacity(contrast == .increased ? 0.55 : 0.14),
                lineWidth: addressFocused ? 2 : 1
            )
            .allowsHitTesting(false)
        }
    }

    private var progressLine: some View {
        let progress = min(1, max(0, engine.state.estimatedProgress))
        return GeometryReader { geometry in
            Rectangle().fill(Color.accentColor)
                .frame(width: geometry.size.width * progress)
        }
        .frame(height: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page load progress")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }

    private func navigationButton(
        _ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        ChromeIconButton(title: title, symbol: symbol) {
            syncAddress()
            action()
        }
        .disabled(!enabled)
    }

    private func statusMessage(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    private func submitAddress() {
        guard let url = webURL(from: address) else {
            invalidAddress = true
            return
        }
        invalidAddress = false
        address = url.absoluteString
        engine.load(url)
    }

    private func syncAddress() {
        invalidAddress = false
        address = engine.state.currentURL?.absoluteString ?? ""
    }

    private func focusAddress() {
        addressFocused = true
        Task { @MainActor in
            if addressFocused, let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor {
                editor.selectAll(nil)
            }
        }
    }
}

private struct NativePageView: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
