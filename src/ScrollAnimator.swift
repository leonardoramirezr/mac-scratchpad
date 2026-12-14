import AppKit
import QuartzCore

/// Scrolls a scroll view to a point over a set time, easing in and out, instead of jumping
/// there. Scrolling that view with the trackpad or the mouse, clicking or typing meanwhile
/// stops it where it is.
///
/// Other changes to the scroll position during the animation, such as a text view bringing
/// its cursor into view, don't stop it: the next frame puts the text where it should be.
final class ScrollAnimator: NSObject {
    private weak var scrollView: NSScrollView?
    /// The display link that moves the text once a frame. A `CADisplayLink`, which a stored
    /// property can't name while it needs macOS 14.
    private var displayLink: AnyObject?
    private var startOrigin = NSPoint.zero
    private var targetOrigin = NSPoint.zero
    private var startTime: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0
    /// Called once the text has arrived, unless the animation is stopped on the way.
    private var completion: (() -> Void)?
    /// Watches for the clicks, keys and scrolling that stop the animation.
    private var eventMonitor: Any?

    /// Scrolls until `point` of the document is at the top-left corner of the scroll view,
    /// or as close to it as the document allows, then calls `completion`.
    func scroll(
        _ scrollView: NSScrollView,
        to point: NSPoint,
        duration: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        stop()
        let clipView = scrollView.contentView
        let target = clipView.constrainBoundsRect(NSRect(origin: point, size: clipView.bounds.size)).origin
        guard duration > 0, target != clipView.bounds.origin else {
            move(scrollView, to: target)
            completion?()
            return
        }

        if #available(macOS 14, *) {
            self.scrollView = scrollView
            self.completion = completion
            startOrigin = clipView.bounds.origin
            targetOrigin = target
            startTime = CACurrentMediaTime()
            self.duration = duration
            let link = scrollView.displayLink(target: self, selector: #selector(animationFrame(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
            watchForInterruptions()
        } else {
            move(scrollView, to: target)
            completion?()
        }
    }

    /// Stops where the text is now, without calling the completion.
    func stop() {
        if #available(macOS 14, *) {
            (displayLink as? CADisplayLink)?.invalidate()
        }
        displayLink = nil
        scrollView = nil
        completion = nil
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        eventMonitor = nil
    }

    private func finish() {
        let completion = self.completion
        stop()
        completion?()
    }

    private func watchForInterruptions() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .leftMouseDown]) { [weak self] event in
            self?.userActed(event)
            return event
        }
    }

    /// A click or a key stops the animation. So does scrolling over the text being
    /// animated, but not over something else, such as the table of contents above it.
    private func userActed(_ event: NSEvent) {
        guard let scrollView, let window = scrollView.window, event.window === window else { return }
        if event.type == .scrollWheel {
            guard let hit = window.contentView?.hitTest(event.locationInWindow),
                  hit.isDescendant(of: scrollView)
            else { return }
        }
        stop()
    }

    @available(macOS 14, *)
    @objc private func animationFrame(_ link: CADisplayLink) {
        guard let scrollView else {
            stop()
            return
        }

        // Where the text should be when this frame shows.
        let progress = min(max((link.targetTimestamp - startTime) / duration, 0), 1)
        let eased = CGFloat(Self.easeInOut(progress))
        move(scrollView, to: NSPoint(
            x: startOrigin.x + (targetOrigin.x - startOrigin.x) * eased,
            y: startOrigin.y + (targetOrigin.y - startOrigin.y) * eased
        ))
        if progress >= 1 {
            finish()
        }
    }

    private func move(_ scrollView: NSScrollView, to point: NSPoint) {
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Starts slowly, speeds up and slows down again at the end.
    private static func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}
