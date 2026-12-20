import AppKit

/// Pomocné funkcie na stavanie rozhrania v AppKite (bez SwiftUI – stabilné na macOS 11).
enum UI {
    static func label(_ s: String, bold: Bool = false, size: CGFloat = 13, secondary: Bool = false) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        if secondary { l.textColor = .secondaryLabelColor }
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }

    static func wrapping(_ s: String, secondary: Bool = true, size: CGFloat = 11) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = NSFont.systemFont(ofSize: size)
        if secondary { l.textColor = .secondaryLabelColor }
        l.translatesAutoresizingMaskIntoConstraints = false
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    static func button(_ title: String, _ target: AnyObject?, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.bezelStyle = .rounded
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    static func checkbox(_ title: String, _ target: AnyObject?, _ action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: target, action: action)
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    static func field(_ placeholder: String) -> NSTextField {
        let f = NSTextField(string: "")
        f.placeholderString = placeholder
        f.translatesAutoresizingMaskIntoConstraints = false
        f.lineBreakMode = .byTruncatingTail
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        return f
    }

    static func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal
        s.alignment = .centerY
        s.spacing = spacing
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    static func column(_ views: [NSView], spacing: CGFloat = 10) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = spacing
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    /// Roztiahne pohľady v zvislom stacku na celú šírku.
    static func fullWidth(_ views: [NSView], in stack: NSStackView) {
        for v in views {
            v.leadingAnchor.constraint(equalTo: stack.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor).isActive = true
        }
    }

    static func pin(_ v: NSView, in parent: NSView, inset: CGFloat = 0) {
        v.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            v.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            v.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            v.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }

    /// Tabuľka v rolovacom okne.
    static func table(columns: [(id: String, title: String, width: CGFloat, flexible: Bool)]) -> (NSScrollView, NSTableView) {
        let t = NSTableView()
        t.rowHeight = 30
        t.usesAlternatingRowBackgroundColors = true
        t.allowsEmptySelection = true
        t.allowsMultipleSelection = false
        t.selectionHighlightStyle = .none
        t.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        for c in columns {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(c.id))
            col.title = c.title
            col.width = c.width
            col.minWidth = 30
            col.resizingMask = c.flexible ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            t.addTableColumn(col)
        }
        let sv = NSScrollView()
        sv.documentView = t
        sv.hasVerticalScroller = true
        sv.borderType = .bezelBorder
        sv.translatesAutoresizingMaskIntoConstraints = false
        return (sv, t)
    }

    /// Bunka tabuľky: ovládací prvok zvisle vycentrovaný.
    static func cell(_ v: NSView) -> NSView {
        let c = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4),
            v.trailingAnchor.constraint(lessThanOrEqualTo: c.trailingAnchor, constant: -4),
            v.centerYAnchor.constraint(equalTo: c.centerYAnchor)
        ])
        return c
    }

    static func cellLabel(_ s: String, secondary: Bool = false) -> NSView {
        let l = label(s, secondary: secondary)
        l.lineBreakMode = .byTruncatingMiddle
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return cell(l)
    }
}

/// Dokumentový pohľad, ktorý rastie zhora nadol (pre rolovanie Nastavení).
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension NSUserInterfaceItemIdentifier {
    init(uuid: UUID) { self.init(uuid.uuidString) }
    var uuid: UUID? { UUID(uuidString: rawValue) }
}
