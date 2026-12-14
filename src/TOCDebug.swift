import AppKit
import QuartzCore

/// Temporary diagnostics for scrolling to a heading from the table of contents. Off unless
/// the app is started with SCRATCHPAD_TOC_DEBUG set, as in
/// `SCRATCHPAD_TOC_DEBUG=1 build/Scratchpad.app/Contents/MacOS/Scratchpad`.
enum TOCDebug {
    static let isOn = ProcessInfo.processInfo.environment["SCRATCHPAD_TOC_DEBUG"] != nil

    /// When a heading was last clicked: scrolls in the next few seconds are logged with
    /// the code that made them.
    static var lastClick: CFTimeInterval = 0

    static func log(_ message: @autoclosure () -> String) {
        guard isOn else { return }
        NSLog("[TOC] %@", message())
    }

    static func describe(_ scrollView: NSScrollView) -> String {
        let clip = scrollView.contentView
        let documentFrame = scrollView.documentView?.frame ?? .zero
        return "origin \(clip.bounds.origin) clip size \(clip.bounds.size) document frame \(documentFrame)"
    }

    /// Logs every scroll of `scrollView` that happens within 5 seconds of a click on a
    /// heading, and, for those the table of contents didn't make, who made them.
    static func watch(_ scrollView: NSScrollView, named name: String, animator: ScrollAnimator) {
        guard isOn else { return }
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: nil
        ) { [weak scrollView, weak animator] _ in
            guard let scrollView, CACurrentMediaTime() - lastClick < 5 else { return }
            let animating = animator?.isAnimating == true
            log("\(name) scrolled: \(describe(scrollView)) animating \(animating)")
            if !animating {
                log("  by:\n" + Thread.callStackSymbols.prefix(40).joined(separator: "\n"))
            }
        }
    }
}
