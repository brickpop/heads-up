import AppKit
import HeadsUpCore
import SwiftUI

/// A service's log lines in one read-only AppKit text view, the way macOS log viewers show
/// them: the time in tertiary ink, then the text, wrapped under itself. Text is selectable across
/// lines; the view has no focus ring and no insertion point.
///
/// Each web address is a link in the accent colour, with the pointing hand over it and the I-beam
/// elsewhere. A link carries no openable URL: its address is wrapped in an internal
/// `headsup-copy:` URL, so a click (or Copy Link in the context menu) comes back to `copy`, and
/// nothing opens, even when a link is dragged out. VoiceOver reads each one as a link.
///
/// The view holds no data of its own: it shows `lines` as given, appending the new ones and
/// dropping those the log dropped from its front, so a busy log isn't laid out again on each
/// line. It follows new lines while scrolled to the bottom, and stays put while the user reads
/// further up.
struct LogTextView: NSViewRepresentable {
    let lines: [ServicesScreen.LogLineScreen]
    let copy: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(copy: copy) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1: its link cursor rects and context menus are the long-standing behaviour.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let text = LogNSTextView(frame: .zero, textContainer: container)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.drawsBackground = false
        text.focusRingType = .none
        text.textContainerInset = .zero
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticDataDetectionEnabled = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // Accent, no underline, the pointing hand: as the chat's links.
        text.linkTextAttributes = [.foregroundColor: NSColor.controlAccentColor, .cursor: NSCursor.pointingHand]
        text.delegate = context.coordinator
        text.setAccessibilityLabel(Strings.Services.logs)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.focusRingType = .none
        scroll.documentView = text
        context.coordinator.text = text
        context.coordinator.show(lines)
        // A drawer opens on its newest lines, once SwiftUI has given it its size.
        DispatchQueue.main.async { [weak text] in text?.scrollToEndOfDocument(nil) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.copy = copy
        context.coordinator.show(lines)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var copy: @MainActor (String) -> Void
        weak var text: NSTextView?
        /// The lines on screen, oldest first, with the characters each takes in the text storage.
        private var shown: [LogViewPlan.Shown] = []

        init(copy: @escaping @MainActor (String) -> Void) {
            self.copy = copy
        }

        /// Makes the text show `lines`, as `LogViewPlan` says: drop the lines the log dropped,
        /// append the new ones, or start over. While the user reads further up, the lines they
        /// read stay where they are on screen as older ones go.
        func show(_ lines: [ServicesScreen.LogLineScreen]) {
            guard let text, let storage = text.textStorage else { return }
            guard lines.first?.id != shown.first?.id || lines.last?.id != shown.last?.id else { return }
            let follow = isAtBottom
            let plan = LogViewPlan.plan(shown: shown, lines: lines.map(\.id))
            var droppedHeight: CGFloat = 0
            storage.beginEditing()
            if plan.startOver {
                storage.setAttributedString(NSAttributedString())
                shown = []
            } else if plan.dropLines > 0 {
                droppedHeight = height(ofFirst: plan.dropCharacters)
                storage.deleteCharacters(in: NSRange(location: 0, length: plan.dropCharacters))
                shown.removeFirst(plan.dropLines)
            }
            for line in lines[plan.appendFrom...] {
                if let last = shown.last {
                    storage.append(NSAttributedString(string: "\n", attributes: Self.textAttributes))
                    shown[shown.count - 1] = LogViewPlan.Shown(id: last.id, length: last.length + 1)
                }
                let paragraph = Self.paragraph(line)
                storage.append(paragraph)
                shown.append(LogViewPlan.Shown(id: line.id, length: paragraph.length))
            }
            storage.endEditing()
            if follow {
                text.scrollToEndOfDocument(nil)
            } else if droppedHeight > 0, let clip = text.enclosingScrollView?.contentView {
                clip.scroll(to: NSPoint(x: 0, y: max(0, clip.bounds.minY - droppedHeight)))
                text.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        }

        /// The height the first `characters` of the text take on screen, their paragraph
        /// spacing included: what the text below them moves up by when they go.
        private func height(ofFirst characters: Int) -> CGFloat {
            guard let text, let layout = text.layoutManager, let container = text.textContainer,
                let storage = text.textStorage, characters < storage.length
            else { return 0 }
            layout.ensureLayout(for: container)
            // Where the first character left behind starts.
            let glyph = layout.glyphIndexForCharacter(at: characters)
            return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }

        /// Scrolled to the end, or near enough that one more line belongs on screen.
        private var isAtBottom: Bool {
            guard let text, let clip = text.enclosingScrollView?.contentView else { return true }
            return clip.bounds.maxY >= text.frame.height - HUDStyle.Services.logLineSpacing
        }

        // MARK: Links

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let address = Self.address(link) { copy(address) }
            // True, whatever the link: AppKit then never opens it.
            return true
        }

        /// Copy, Copy Link over a link, and Select All: nothing that opens, looks up or edits.
        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let menu = NSMenu()
            menu.addItem(withTitle: Strings.EditMenu.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "")
            if charIndex < view.textStorage?.length ?? 0,
                let address = Self.address(view.textStorage?.attribute(.link, at: charIndex, effectiveRange: nil))
            {
                let item = NSMenuItem(
                    title: Strings.Services.copyLink, action: #selector(copyLink(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = address
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(
                withTitle: Strings.EditMenu.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "")
            return menu
        }

        @objc private func copyLink(_ item: NSMenuItem) {
            if let address = item.representedObject as? String { copy(address) }
        }

        // MARK: Text

        private static let scheme = "headsup-copy"

        /// The address a link of ours carries, or nil for anything else.
        private static func address(_ link: Any?) -> String? {
            guard let url = link as? URL, url.scheme == scheme else { return nil }
            return String(url.absoluteString.dropFirst(scheme.count + 1)).removingPercentEncoding
        }

        /// ASCII letters and digits only, so an address with any other character, "bücher" in
        /// its host or a Unicode path, still makes a valid URL.
        private static let plain = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

        private static func link(_ address: String) -> URL? {
            address.addingPercentEncoding(withAllowedCharacters: plain).flatMap { URL(string: "\(scheme):\($0)") }
        }

        private static let font = NSFont.monospacedSystemFont(ofSize: HUDStyle.Services.logFontSize, weight: .regular)

        /// The text starts at a tab stop past the widest time; a wrapped line starts there too.
        private static let paragraphStyle: NSParagraphStyle = {
            let timeWidth = ("00:00:00" as NSString).size(withAttributes: [.font: font]).width
            let indent = ceil(timeWidth + HUDStyle.Services.logTimeGap)
            let style = NSMutableParagraphStyle()
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.headIndent = indent
            style.paragraphSpacing = HUDStyle.Services.logLineSpacing
            return style
        }()

        /// Semantic colours, resolved when drawn: they follow light and dark mode and Increase
        /// Contrast while the HUD is open.
        private static let textAttributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraphStyle,
        ]

        private static func paragraph(_ line: ServicesScreen.LogLineScreen) -> NSAttributedString {
            let result = NSMutableAttributedString(
                string: line.time + "\t",
                attributes: textAttributes.merging([.foregroundColor: NSColor.tertiaryLabelColor]) { $1 })
            for part in line.parts {
                switch part {
                case .text(let plain):
                    result.append(NSAttributedString(string: plain, attributes: textAttributes))
                case .url(let address, _):
                    var attributes = textAttributes
                    attributes[.link] = link(address)
                    result.append(NSAttributedString(string: address, attributes: attributes))
                }
            }
            return result
        }
    }
}

/// The log's text view: read-only, so Tab and ⇧Tab move the keyboard focus on instead of
/// typing a tab.
private final class LogNSTextView: NSTextView {
    override func insertTab(_ sender: Any?) {
        window?.selectNextKeyView(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        window?.selectPreviousKeyView(sender)
    }
}
