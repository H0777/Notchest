import AppKit
import SwiftUI

private final class IslandTextView: NSTextView {
    var pasteLargeText: ((String, NSRange) -> Void)?

    override func paste(_ sender: Any?) {
        if let pasteLargeText, let value = NSPasteboard.general.string(forType: .string),
           value.utf8.count > 131_072 {
            pasteLargeText(value, selectedRange())
        } else {
            super.paste(sender)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
}

struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    var arabic: Bool = false
    var code: Bool = false
    var label: String

    func makeCoordinator() -> Coordinator { Coordinator(binding: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let editor = IslandTextView()
        editor.isRichText = false
        editor.isEditable = true
        editor.isSelectable = true
        editor.allowsUndo = true
        editor.drawsBackground = false
        editor.textColor = .white.withAlphaComponent(0.88)
        editor.insertionPointColor = NSColor(notchestAccent)
        editor.textContainerInset = NSSize(width: 5, height: 8)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = !code
        if code {
            editor.layoutManager?.allowsNonContiguousLayout = true
            editor.isAutomaticLinkDetectionEnabled = false
            editor.isAutomaticDataDetectionEnabled = false
            editor.pasteLargeText = { [weak coordinator = context.coordinator] value, selection in
                guard let coordinator else { return }
                var text = coordinator.binding.wrappedValue
                guard let range = Range(selection, in: text) else { return }
                text.replaceSubrange(range, with: value)
                coordinator.binding.wrappedValue = text
            }
        }
        editor.delegate = context.coordinator
        scroll.documentView = editor
        configure(editor)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.binding = $text
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text {
            let selection = editor.selectedRange()
            editor.string = text
            editor.setSelectedRange(NSRange(location: min(selection.location, editor.string.utf16.count), length: 0))
        }
        configure(editor)
    }

    private func configure(_ editor: NSTextView) {
        let font: NSFont = code ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 13)
        let alignment: NSTextAlignment = arabic && !code ? .right : .left
        let direction: NSWritingDirection = arabic && !code ? .rightToLeft : .leftToRight
        if editor.font != font { editor.font = font }
        if editor.alignment != alignment { editor.alignment = alignment }
        if editor.baseWritingDirection != direction { editor.baseWritingDirection = direction }
        editor.insertionPointColor = NSColor(notchestAccent)
        editor.setAccessibilityLabel(label)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var binding: Binding<String>
        init(binding: Binding<String>) { self.binding = binding }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            binding.wrappedValue = editor.string
        }
    }
}

// Keep TextKit layout bounded even for a single minified line. Page offsets
// are UTF-8 bytes so moving to the end never walks the entire document.
struct CodePage {
    static let size = 4_096
    let bounds: Range<String.Index>
    let number: Int
    let count: Int

    init(_ text: String, page: Int) {
        let bytes = text.utf8
        let pages = max(1, (bytes.count + Self.size - 1) / Self.size)
        let current = min(max(0, page), pages - 1)
        func boundary(_ offset: Int) -> String.Index {
            var index = bytes.index(bytes.startIndex, offsetBy: min(offset, bytes.count))
            // Never split a composed character between editable pages.
            while index < bytes.endIndex, String.Index(index, within: text) == nil {
                bytes.formIndex(after: &index)
            }
            return index
        }
        bounds = boundary(current * Self.size)..<boundary((current + 1) * Self.size)
        number = current
        count = pages
    }
}

struct CodeEditor: View {
    @Binding var text: String
    let isOutput: Bool
    let label: String
    let arabic: Bool
    let error: Bool
    let copy: () -> Void
    @State private var page = 0
    @State private var confirmClear = false
    @State private var editorReady = false

    var body: some View {
        let paged = text.utf8.count > 131_072
        let range = CodePage(text, page: page)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Text(label).lineLimit(1)
                Spacer()
                if paged {
                    Button { page = range.number - 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(range.number == 0)
                        .help(arabic ? "الصفحة السابقة" : "Previous page")
                    Text("\(range.number + 1) / \(range.count)").monospacedDigit()
                    Button { page = range.number + 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(range.number + 1 >= range.count)
                        .help(arabic ? "الصفحة التالية" : "Next page")
                    Button(action: copy) { Image(systemName: "doc.on.doc") }
                        .help(arabic ? "نسخ النص الكامل" : "Copy all pages")
                    Button { confirmClear = true } label: { Image(systemName: "xmark.circle") }
                        .help(arabic ? "مسح النص الكامل" : "Clear all pages")
                }
            }
            .confirmationDialog(arabic ? "مسح كل الصفحات؟" : "Clear all pages?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button(arabic ? "مسح" : "Clear", role: .destructive) { text = ""; page = 0 }
                Button(arabic ? "إلغاء" : "Cancel", role: .cancel) {}
            }
            .buttonStyle(.plain)
            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.7))
            // Give the window a frame before TextKit and its input services
            // initialize. Both editors retain the same final dimensions.
            ZStack {
                Color.clear
                if editorReady {
                    PlainTextEditor(text: paged ? pageBinding : $text, code: true, label: label)
                        .id(paged ? range.number : -1)
                        .foregroundStyle(error ? .orange : .white.opacity(0.85))
                }
            }
            .task {
                guard !editorReady else { return }
                // Stagger the two TextKit views so the first layout of a long
                // input line doesn't share a frame with the result editor.
                try? await Task.sleep(nanoseconds: isOutput ? 64_000_000 : 16_000_000)
                if !Task.isCancelled { editorReady = true }
            }
            if paged {
                Text(arabic ? "المعالجة والنسخ لكل الصفحات" : "Tools and Copy use all pages")
                    .font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(11).notchestPanel(cornerRadius: 12)
    }

    private var pageBinding: Binding<String> {
        Binding(get: {
            let document = text
            return String(document[CodePage(document, page: page).bounds])
        }, set: { replacement in
            var document = text
            let section = CodePage(document, page: page)
            document.replaceSubrange(section.bounds, with: replacement)
            text = document
        })
    }
}
