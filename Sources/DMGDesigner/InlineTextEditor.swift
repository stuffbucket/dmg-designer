import AppKit
import SwiftUI

/// Native inline editor for canvas text. NSTextView provides the macOS selection/caret behavior that
/// SwiftUI TextField does not expose: select all once on entry, then let the next click place a caret.
struct InlineTextEditor: NSViewRepresentable {
    let item: CanvasItem
    let backgroundHex: String
    let draft: String
    let onChange: (String) -> Void
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, onFinish: onFinish)
    }

    func makeNSView(context: Context) -> InlineCanvasTextView {
        let view = InlineCanvasTextView()
        view.delegate = context.coordinator
        view.onFirstWindow = { [weak coordinator = context.coordinator, weak view] in
            guard let coordinator, let view else { return }
            coordinator.installOutsideClickMonitor(for: view)
            view.window?.makeFirstResponder(view)
            if !coordinator.didSelectAll {
                coordinator.didSelectAll = true
                view.selectAll(nil)
            }
        }
        view.onEscape = onFinish
        view.string = draft
        configure(view)
        return view
    }

    func updateNSView(_ view: InlineCanvasTextView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onFinish = onFinish
        view.onEscape = onFinish
        if view.string != draft { view.string = draft }
        configure(view)
    }

    static func dismantleNSView(_ view: InlineCanvasTextView, coordinator: Coordinator) {
        coordinator.removeOutsideClickMonitor()
    }

    private func configure(_ view: InlineCanvasTextView) {
        view.drawsBackground = false
        view.backgroundColor = .clear
        view.isRichText = false
        view.importsGraphics = false
        view.isEditable = true
        view.isSelectable = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.textContainerInset = NSSize(width: 0, height: view.textContainerInset.height)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = true
        view.font = resolvedFont
        view.textColor = editingColor
        view.insertionPointColor = editingColor
        view.alignment = resolvedAlignment

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = resolvedAlignment
        paragraph.lineSpacing = item.lineSpacing
        let attributes: [NSAttributedString.Key: Any] = [
            .font: resolvedFont,
            .foregroundColor: editingColor,
            // SwiftUI's `tracking` is additive and preserves the font's native kerning pairs.
            // Core Text tracking has the same semantics; `.kern` replaces those pairs and made
            // character spacing visibly change when the SwiftUI label became an NSTextView.
            .tracking: item.letterSpacing,
            .paragraphStyle: paragraph,
        ]
        let selection = view.selectedRange()
        view.textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: view.string.utf16.count))
        if selection.location != NSNotFound, NSMaxRange(selection) <= view.string.utf16.count {
            view.setSelectedRange(selection)
        }
        view.typingAttributes = attributes
        view.updateVerticalAlignment()
    }

    private var resolvedFont: NSFont {
        let weight: NSFont.Weight = switch item.fontWeight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .black: .black
        }
        if item.fontFamily == "System" {
            return NSFont.systemFont(ofSize: item.fontSize, weight: weight)
        }
        return NSFont(name: item.fontFamily, size: item.fontSize)
            ?? NSFont.systemFont(ofSize: item.fontSize, weight: weight)
    }

    private var resolvedAlignment: NSTextAlignment {
        switch item.textAlignment {
        case .leading: .left
        case .center: .center
        case .trailing: .right
        }
    }

    private var editingColor: NSColor {
        let backdrop = PaintColor(hex: backgroundHex)
        let stack = item.fills ?? item.defaultFills ?? .empty
        for paint in stack.paints.reversed() where paint.contributesToRendering {
            guard case .solid(let solid) = paint.content else { continue }
            let color = solid.color.resolved(against: backdrop)
            return NSColor(
                srgbRed: color.redComponent,
                green: color.greenComponent,
                blue: color.blueComponent,
                alpha: color.alpha
            )
        }
        return NSColor.labelColor
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        var onFinish: () -> Void
        var didSelectAll = false
        private var outsideClickMonitor: Any?
        private weak var textView: NSTextView?

        init(onChange: @escaping (String) -> Void, onFinish: @escaping () -> Void) {
            self.onChange = onChange
            self.onFinish = onFinish
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            onChange(view.string)
        }

        func textDidEndEditing(_ notification: Notification) {
            onFinish()
        }

        func installOutsideClickMonitor(for view: NSTextView) {
            textView = view
            guard outsideClickMonitor == nil else { return }
            outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let textView, event.window === textView.window else { return event }
                let location = textView.convert(event.locationInWindow, from: nil)
                guard !textView.bounds.contains(location) else { return event }
                DispatchQueue.main.async { [weak self] in self?.onFinish() }
                return event
            }
        }

        func removeOutsideClickMonitor() {
            if let outsideClickMonitor {
                NSEvent.removeMonitor(outsideClickMonitor)
                self.outsideClickMonitor = nil
            }
        }
    }
}

final class InlineCanvasTextView: NSTextView {
    var onFirstWindow: (() -> Void)?
    var onEscape: (() -> Void)?
    private var didEnterWindow = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !didEnterWindow else { return }
        didEnterWindow = true
        onFirstWindow?()
    }

    override func layout() {
        super.layout()
        updateVerticalAlignment()
    }

    func updateVerticalAlignment() {
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let desired = max(0, (bounds.height - used.height) / 2 - used.minY)
        guard abs(textContainerInset.height - desired) > 0.25 else { return }
        textContainerInset = NSSize(width: 0, height: desired)
        needsDisplay = true
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(cancelOperation(_:)) {
            onEscape?()
        } else {
            super.doCommand(by: selector)
        }
    }
}
