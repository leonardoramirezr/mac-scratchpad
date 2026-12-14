import AppKit
import QuartzCore

/// The window's content view. It holds the rest of the window and, while `revealsPanel` is
/// on, slides `panel` in over it from the left when the pointer reaches the window's left
/// edge, and back out once the pointer moves off the panel.
final class EdgeRevealView: NSView {
    /// How close to the left edge the pointer has to come. In full screen the pointer stops
    /// at the edge of the screen, so a thin strip is enough.
    private let edgeWidth: CGFloat = 4
    private let slideDuration: TimeInterval = 0.2
    /// Keeps the panel's shadow out of the window while the panel is out of sight.
    private let offscreenMargin: CGFloat = 24

    /// Slides in over the left of the window, as tall as it and `panelWidth` wide.
    var panel: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            isPanelShown = false
            guard let panel else { return }
            panel.isHidden = true
            panel.autoresizingMask = [.height]
            addSubview(panel)
        }
    }

    var panelWidth: CGFloat = 280

    /// Called just before the panel slides in, to bring it up to date.
    var onReveal: (() -> Void)?

    /// Whether the pointer at the left edge brings the panel in.
    var revealsPanel = false {
        didSet {
            if !revealsPanel {
                hidePanel()
            }
        }
    }

    private(set) var isPanelShown = false
    /// The panel's width while it's in, which the pointer has to leave for it to go.
    private var shownWidth: CGFloat = 0
    private var hideTask: Task<Void, Never>?
    private var pointerTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizesSubviews = true
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else { return }
        // The pointer can't be followed while another window or app is in front.
        center.addObserver(
            self,
            selector: #selector(hostWindowResignedKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: window
        )
    }

    @objc private func hostWindowResignedKey(_ notification: Notification) {
        hidePanel()
    }

    // MARK: - Following the pointer

    override func mouseEntered(with event: NSEvent) {
        pointerMoved(event)
    }

    override func mouseMoved(with event: NSEvent) {
        pointerMoved(event)
    }

    /// The pointer left the window. Other views' exits can come up the responder chain,
    /// so only this view's own tracking area counts.
    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === pointerTrackingArea else { return }
        hidePanel()
    }

    private func pointerMoved(_ event: NSEvent) {
        guard revealsPanel else { return }
        let x = convert(event.locationInWindow, from: nil).x
        if !isPanelShown {
            if x <= edgeWidth {
                showPanel()
            }
        } else if x > shownWidth {
            hidePanel()
        }
    }

    // MARK: - Sliding the panel

    func showPanel() {
        guard let panel, !isPanelShown else { return }
        isPanelShown = true
        hideTask?.cancel()
        hideTask = nil
        onReveal?()

        shownWidth = min(panelWidth, bounds.width)
        if panel.isHidden {
            panel.frame = NSRect(x: -shownWidth - offscreenMargin, y: 0, width: shownWidth, height: bounds.height)
            panel.isHidden = false
        }
        slide(panel, toX: 0)
    }

    func hidePanel() {
        guard let panel, isPanelShown else { return }
        isPanelShown = false
        slide(panel, toX: -panel.frame.width - offscreenMargin)

        // Once it's out of sight it's hidden, so it's left out of drawing and tracking.
        let delay = slideDuration
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, !self.isPanelShown else { return }
            self.panel?.isHidden = true
        }
    }

    private func slide(_ panel: NSView, toX x: CGFloat) {
        let duration = slideDuration
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrameOrigin(NSPoint(x: x, y: 0))
        }
    }
}

/// The table of contents: the note's headings, `#` to `######`, indented by level. Clicking
/// one calls `onSelect` with it.
final class TableOfContentsView: NSView {
    static let preferredWidth: CGFloat = 280

    var headings: [MarkdownRenderer.Heading] {
        get { list.headings }
        set {
            list.headings = newValue
            emptyLabel.isHidden = !newValue.isEmpty
            sizeList()
        }
    }

    var onSelect: ((MarkdownRenderer.Heading) -> Void)? {
        get { list.onSelect }
        set { list.onSelect = newValue }
    }

    private let headerHeight: CGFloat = 32
    private let margin: CGFloat = 12

    private let background = NSVisualEffectView(frame: .zero)
    private let titleLabel = NSTextField(labelWithString: "Contents")
    private let emptyLabel = NSTextField(labelWithString: "No headings")
    private let scrollView = NSScrollView(frame: .zero)
    private let list = HeadingListView(frame: .zero)
    private let border = NSBox(frame: .zero)

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildContent() {
        // It floats over the text, so it casts a shadow on it.
        wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 2, height: 0)
        self.shadow = shadow

        background.material = .sidebar
        background.blendingMode = .withinWindow
        background.state = .active
        addSubview(background)

        // Same style as the LLM Responds panel's title.
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.sizeToFit()
        addSubview(titleLabel)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = list
        addSubview(scrollView)

        emptyLabel.font = NSFont.systemFont(ofSize: 12)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.sizeToFit()
        addSubview(emptyLabel)

        border.boxType = .separator
        addSubview(border)

        // Over the panel the pointer is an arrow, not the I-beam of the text underneath.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))

        layoutContent()
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        layoutContent()
    }

    /// The title takes a 32 pt band, as the editor's top bar does; the list fills the rest.
    private func layoutContent() {
        background.frame = bounds
        border.frame = NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height)
        titleLabel.frame.origin = NSPoint(x: margin, y: ((headerHeight - titleLabel.frame.height) / 2).rounded())
        emptyLabel.frame.origin = NSPoint(x: margin, y: headerHeight + 4)
        scrollView.frame = NSRect(
            x: 0,
            y: headerHeight,
            width: max(bounds.width - 1, 0),
            height: max(bounds.height - headerHeight, 0)
        )
        sizeList()
    }

    private func sizeList() {
        let width = scrollView.contentSize.width
        list.arrangeRows(width: width)
        list.frame = NSRect(x: 0, y: 0, width: width, height: list.contentHeight)
        list.needsDisplay = true
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }
}

/// Draws the headings, one per row, and calls `onSelect` with the one clicked. A heading
/// too long for the panel wraps onto more lines.
private final class HeadingListView: NSView {
    private struct Row {
        /// Where the highlight goes, across the panel.
        let frame: NSRect
        let textFrame: NSRect
    }

    var headings: [MarkdownRenderer.Heading] = [] {
        didSet {
            hoveredRow = nil
            pressedRow = nil
            guard headings != oldValue else { return }
            topLevel = headings.map(\.level).min() ?? 1
            titles = headings.map { attributedTitle($0) }
        }
    }

    var onSelect: ((MarkdownRenderer.Heading) -> Void)?

    /// How tall the rows are together, as laid out by `arrangeRows(width:)`.
    private(set) var contentHeight: CGFloat = 0

    private let verticalPadding: CGFloat = 4
    /// Between the panel's sides and a row's highlight.
    private let rowInset: CGFloat = 6
    /// Between a row's highlight and its text, at the sides.
    private let textInset: CGFloat = 8
    /// Above and below the text of a row.
    private let textPadding: CGFloat = 4
    private let minRowHeight: CGFloat = 24
    private let indentPerLevel: CGFloat = 14

    /// The level shown without indentation: the highest in the note, so a note whose
    /// headings start at `##` isn't indented for nothing.
    private var topLevel = 1
    private var titles: [NSAttributedString] = []
    private var rows: [Row] = []

    private var hoveredRow: Int? {
        didSet {
            if hoveredRow != oldValue { needsDisplay = true }
        }
    }

    private var pressedRow: Int? {
        didSet {
            if pressedRow != oldValue { needsDisplay = true }
        }
    }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The top level is bold, and levels two and more below it are dimmed.
    private func attributedTitle(_ heading: MarkdownRenderer.Heading) -> NSAttributedString {
        let depth = heading.level - topLevel
        return NSAttributedString(string: heading.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: depth == 0 ? .semibold : .regular),
            .foregroundColor: depth < 2 ? NSColor.labelColor : NSColor.secondaryLabelColor,
        ])
    }

    /// Stacks the rows for a list `width` wide, each as tall as its wrapped title.
    func arrangeRows(width: CGFloat) {
        let rowWidth = max(width - 2 * rowInset, 0)
        var y = verticalPadding
        rows = []
        for (heading, title) in zip(headings, titles) {
            let textX = rowInset + textInset + CGFloat(heading.level - topLevel) * indentPerLevel
            let textWidth = max(rowInset + rowWidth - textInset - textX, 20)
            let textHeight = ceil(title.boundingRect(
                with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin],
                context: nil
            ).height)
            let rowHeight = max(textHeight + 2 * textPadding, minRowHeight)
            rows.append(Row(
                frame: NSRect(x: rowInset, y: y, width: rowWidth, height: rowHeight),
                textFrame: NSRect(x: textX, y: y + ((rowHeight - textHeight) / 2).rounded(), width: textWidth, height: textHeight)
            ))
            y += rowHeight
        }
        contentHeight = rows.isEmpty ? 0 : y + verticalPadding
    }

    private func row(at point: NSPoint) -> Int? {
        guard point.x >= 0, point.x <= bounds.width else { return nil }
        return rows.firstIndex { $0.frame.minY <= point.y && point.y < $0.frame.maxY }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        for (index, row) in rows.enumerated() where row.frame.intersects(dirtyRect) {
            if let alpha = highlightAlpha(index) {
                NSColor.labelColor.withAlphaComponent(alpha).setFill()
                NSBezierPath(roundedRect: row.frame, xRadius: 5, yRadius: 5).fill()
            }
            titles[index].draw(with: row.textFrame, options: [.usesLineFragmentOrigin], context: nil)
        }
    }

    /// A row lights up under the pointer, and more while it's being clicked.
    private func highlightAlpha(_ row: Int) -> CGFloat? {
        guard row == hoveredRow else { return nil }
        if row == pressedRow {
            return 0.16
        }
        return pressedRow == nil ? 0.08 : nil
    }

    // MARK: - Pointer

    override func mouseEntered(with event: NSEvent) {
        hover(event)
    }

    override func mouseMoved(with event: NSEvent) {
        hover(event)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredRow = nil
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    private func hover(_ event: NSEvent) {
        hoveredRow = row(at: convert(event.locationInWindow, from: nil))
    }

    /// Clicking doesn't take the focus from the editor: this view never becomes first responder.
    override func mouseDown(with event: NSEvent) {
        hover(event)
        pressedRow = hoveredRow
    }

    override func mouseDragged(with event: NSEvent) {
        hover(event)
    }

    /// A heading is chosen when the click ends on the row where it started.
    override func mouseUp(with event: NSEvent) {
        hover(event)
        let pressed = pressedRow
        pressedRow = nil
        guard let row = hoveredRow, row == pressed, headings.indices.contains(row) else { return }
        onSelect?(headings[row])
    }
}
