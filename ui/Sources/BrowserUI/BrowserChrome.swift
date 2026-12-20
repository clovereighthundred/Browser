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
        .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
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

struct TitleBarDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
