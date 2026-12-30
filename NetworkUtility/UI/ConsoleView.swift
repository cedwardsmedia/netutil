import AppKit
import SwiftUI

/// Read-only, selectable, scrolling text, like an HTML textarea.
///
/// SwiftUI's own text views redraw everything on each change, so this appends
/// new output to an NSTextView, which stays fast with thousands of lines.
struct ConsoleView: NSViewRepresentable {
    let log: OutputLog

    final class Coordinator {
        var generation = 0
        var renderedChunks = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.usesFindBar = true
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.setAccessibilityLabel("Output")
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, let storage = textView.textStorage else { return }
        let coordinator = context.coordinator
        // Follow new output unless the reader has scrolled up.
        let isAtBottom = scrollView.contentView.bounds.maxY >= textView.frame.maxY - 20

        if coordinator.generation != log.generation {
            storage.setAttributedString(NSAttributedString(string: ""))
            coordinator.generation = log.generation
            coordinator.renderedChunks = 0
        }
        guard coordinator.renderedChunks < log.chunks.count else { return }
        let newText = log.chunks[coordinator.renderedChunks...].joined()
        coordinator.renderedChunks = log.chunks.count
        storage.append(NSAttributedString(string: newText, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ]))
        if isAtBottom { textView.scrollToEndOfDocument(nil) }
    }
}
