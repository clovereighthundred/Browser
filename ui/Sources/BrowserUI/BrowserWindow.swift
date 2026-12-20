import AppKit
import BrowserCore
import SwiftUI

public struct BrowserWindow: View {
    private let engine: any BrowserEngine
    @State private var address = ""
    @State private var invalidAddress = false

    public init(engine: any BrowserEngine) {
        self.engine = engine
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                navigationButton("Back", symbol: "chevron.left", enabled: engine.state.canGoBack) {
                    engine.goBack()
                }
                navigationButton("Forward", symbol: "chevron.right", enabled: engine.state.canGoForward) {
                    engine.goForward()
                }
                navigationButton("Reload", symbol: "arrow.clockwise", enabled: engine.state.currentURL != nil) {
                    engine.reload()
                }

                TextField("Enter a web address", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .disableAutocorrection(true)
                    .onChange(of: address) { invalidAddress = false }
                    .onSubmit(submitAddress)
            }
            .padding(12)

            if invalidAddress {
                statusMessage("Enter a valid web address, such as example.com.")
            } else if let error = engine.state.loadError {
                statusMessage(error)
            }

            Divider()

            NativePageView(view: engine.pageView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) {
                    if engine.state.isLoading {
                        ProgressView(value: engine.state.estimatedProgress)
                            .progressViewStyle(.linear)
                            .accessibilityLabel("Page load progress")
                    }
                }
                .overlay {
                    if engine.state.currentURL == nil, !engine.state.isLoading {
                        ContentUnavailableView("No page loaded", systemImage: "globe")
                    }
                }
        }
        .frame(minWidth: 480, minHeight: 320)
        .onChange(of: engine.state.currentURL, initial: true) { syncAddress() }
        .onChange(of: engine.state.loadError) { _, error in
            if error != nil, engine.state.currentURL != nil { syncAddress() }
        }
    }

    private func navigationButton(
        _ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button {
            syncAddress()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
        }
        .disabled(!enabled)
        .help(title)
    }

    private func statusMessage(_ message: String) -> some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding([.horizontal, .bottom], 12)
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
}

private struct NativePageView: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
