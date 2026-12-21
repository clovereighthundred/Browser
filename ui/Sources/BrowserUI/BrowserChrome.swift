import AppKit
import SwiftUI

struct ChromeIconButton: View {
    let title: String
    let symbol: String
    var isSelected = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.callout.weight(.medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? Color.primary : Color(nsColor: .disabledControlTextColor))
        .background {
            if isSelected || (isEnabled && hovered) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(contrast == .increased ? 0.2 : 0.08))
            }
        }
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .focused($focused)
        .onHover { hovered = $0 }
        .help(title)
    }
}

struct WindowButtonInset: NSViewRepresentable {
    @Binding var inset: CGFloat

    func makeNSView(context: Context) -> MeasuringView { MeasuringView() }

    func updateNSView(_ nsView: MeasuringView, context: Context) {
        nsView.updateInset = { [binding = $inset] size in
            if binding.wrappedValue != size { binding.wrappedValue = size }
        }
        nsView.measure()
    }

    final class MeasuringView: NSView {
        var updateInset: ((CGFloat) -> Void)?
        private var measurementScheduled = false

        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let notifications = NotificationCenter.default
            notifications.removeObserver(self)
            if let window {
                window.titlebarAppearsTransparent = true
                if !window.styleMask.contains(.fullSizeContentView) {
                    window.styleMask.insert(.fullSizeContentView)
                }
                for event in [NSWindow.didResizeNotification, NSWindow.didEnterFullScreenNotification,
                              NSWindow.didExitFullScreenNotification] {
                    notifications.addObserver(self, selector: #selector(windowChanged), name: event, object: window)
                }
            }
            measure()
        }

        override func layout() {
            super.layout()
            measure()
        }

        @objc private func windowChanged(_ notification: Notification) { measure() }

        func measure() {
            guard !measurementScheduled else { return }
            measurementScheduled = true
            // Read the standard buttons after AppKit finishes laying out the title bar.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                measurementScheduled = false
                guard let window, bounds.height > 0 else { return }

                let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
                let trailing = buttons.compactMap { type -> CGFloat? in
                    guard let button = window.standardWindowButton(type), !button.isHiddenOrHasHiddenAncestor,
                          button.window === window else { return nil }
                    let frame = convert(button.bounds, from: button)
                    return frame.intersects(bounds) ? frame.maxX : nil
                }.max()
                updateInset?(max(12, ceil(trailing ?? 0) + 12))
            }
        }
    }
}

struct TitleBarDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
