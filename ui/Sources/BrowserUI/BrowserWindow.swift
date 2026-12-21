import AppKit
import BrowserCore
import SwiftUI

struct BrowserWindow: View {
    let tabs: BrowserTabs
    let history: any HistoryStore
    let downloads: any DownloadManager

    @State private var address = ""
    @State private var invalidAddress = false
    @State private var showHistory = false
    @State private var showDownloads = false
    @FocusState private var addressFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var state: BrowserState? { tabs.selected?.engine.state }

    private var navigationEngine: (any BrowserEngine)? {
        guard let tab = tabs.selected, !tabs.closingIDs.contains(tab.id) else { return nil }
        return tab.engine
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .overlay(alignment: .bottom) {
                    if state?.isLoading == true { progressLine }
                }
            Divider()

            if let failure = tabs.failure, tabs.selected != nil {
                notice(failure.message, button: "Retry") { Task { await tabs.retry() } }
            }
            if let error = tabs.reportError {
                notice(error, button: "Dismiss") { tabs.reportError = nil }
            }
            if invalidAddress {
                notice("Enter a valid web address, such as example.com.")
            } else if let error = state?.loadError {
                notice(error)
            }

            pageArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .focusedSceneValue(\.browserActions, actions)
        .onChange(of: tabs.selected?.id, initial: true) {
            showHistory = false
            syncAddress()
            addressFocused = navigationEngine != nil && state?.currentURL == nil && tabs.selected?.initialURL == nil
        }
        .onChange(of: state?.currentURL) {
            if !addressFocused { syncAddress() }
        }
        .onChange(of: state?.loadError) { _, error in
            if error != nil, !addressFocused, state?.currentURL != nil { syncAddress() }
        }
    }

    private var actions: BrowserActions {
        var actions = BrowserActions()
        if !tabs.isOpening { actions.newTab = { Task { await tabs.openTab() } } }
        actions.downloads = toggleDownloads
        if let tab = tabs.selected, let engine = navigationEngine {
            actions.closeTab = { Task { await tabs.closeTab(tab.id) } }
            actions.focusAddress = focusAddress
            actions.history = toggleHistory
            if engine.state.canGoBack { actions.back = { navigate { $0.goBack() } } }
            if engine.state.canGoForward { actions.forward = { navigate { $0.goForward() } } }
            if engine.state.currentURL != nil { actions.reload = { navigate { $0.reload() } } }
        }
        return actions
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ChromeIconButton(title: "Back", symbol: "arrow.left") { navigate { $0.goBack() } }
                    .disabled(navigationEngine?.state.canGoBack != true)
                ChromeIconButton(title: "Forward", symbol: "arrow.right") { navigate { $0.goForward() } }
                    .disabled(navigationEngine?.state.canGoForward != true)
                ChromeIconButton(title: "Reload", symbol: "arrow.clockwise") { navigate { $0.reload() } }
                    .disabled(navigationEngine?.state.currentURL == nil)
            }

            addressField
                .frame(maxWidth: .infinity)

            HStack(spacing: 2) {
                ChromeIconButton(title: "History", symbol: "clock.arrow.circlepath", isSelected: showHistory, action: toggleHistory)
                    .disabled(navigationEngine == nil)
                    .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                        HistoryPanel(store: history) { url in
                            showHistory = false
                            navigate { $0.load(url) }
                        }
                    }

                ChromeIconButton(title: "Downloads", symbol: "arrow.down.circle", isSelected: showDownloads, action: toggleDownloads)
                    .popover(isPresented: $showDownloads, arrowEdge: .bottom) {
                        DownloadsPanel(manager: downloads)
                    }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var addressField: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Enter a web address", text: $address)
                .accessibilityLabel("Web address")
                .textFieldStyle(.plain)
                .font(.callout)
                .disableAutocorrection(true)
                .focusEffectDisabled()
                .focused($addressFocused)
                .onChange(of: address) { invalidAddress = false }
                .onSubmit(submitAddress)
                .onExitCommand {
                    syncAddress()
                    addressFocused = false
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color(nsColor: .textBackgroundColor), in: Capsule())
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(
                addressFocused ? Color.accentColor : Color.primary.opacity(contrast == .increased ? 0.55 : 0.15),
                lineWidth: addressFocused ? 2 : 1
            )
            .allowsHitTesting(false)
        }
        .disabled(navigationEngine == nil)
    }

    private var pageArea: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
                .accessibilityHidden(true)

            if let tab = tabs.selected {
                NativePageView(view: tab.engine.pageView)
                    .id(tab.id)
                    .disabled(tabs.closingIDs.contains(tab.id))
            } else if tabs.isOpening {
                ProgressView("Opening a tab…")
            } else if let failure = tabs.failure {
                VStack(spacing: 8) {
                    Image(systemName: "network.slash")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Browser unavailable")
                        .font(.headline)
                    Text(failure.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") { Task { await tabs.retry() } }
                        .padding(.top, 4)
                }
                .frame(maxWidth: 320)
                .padding(16)
            }
        }
    }

    private var progressLine: some View {
        let progress = min(1, max(0, state?.estimatedProgress ?? 0))
        return GeometryReader { geometry in
            Rectangle().fill(Color.accentColor)
                .frame(width: geometry.size.width * progress)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page load progress")
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }

    private func notice(_ message: String, button: String? = nil, action: (() -> Void)? = nil) -> some View {
        HStack(spacing: 8) {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.callout)
            Spacer()
            if let button, let action { Button(button, action: action) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func toggleHistory() {
        showDownloads = false
        showHistory.toggle()
    }

    private func toggleDownloads() {
        showHistory = false
        showDownloads.toggle()
    }

    private func navigate(_ action: (any BrowserEngine) -> Void) {
        guard let engine = navigationEngine else { return }
        syncAddress()
        addressFocused = false
        action(engine)
    }

    private func submitAddress() {
        guard let engine = navigationEngine else { return }
        guard let url = webURL(from: address) else {
            invalidAddress = true
            return
        }
        invalidAddress = false
        address = url.absoluteString
        addressFocused = false
        engine.load(url)
    }

    private func syncAddress() {
        invalidAddress = false
        address = state?.currentURL?.absoluteString ?? ""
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

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
