import AppKit
import QuartzCore

/// Scrolls a scroll view to a point over a set time, easing in and out, instead of jumping
/// there. Scrolling it some other way meanwhile, as with a trackpad or by typing, stops it.
final class ScrollAnimator: NSObject {
    private weak var scrollView: NSScrollView?
    /// The display link that moves the text once a frame. A `CADisplayLink`, which a stored
    /// property can't name while it needs macOS 14.
    private var displayLink: AnyObject?
    private var startOrigin = NSPoint.zero
    private var targetOrigin = NSPoint.zero
    private var startTime: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0
    /// Where the animation last left the text, to notice when something else scrolls it.
    private var lastOrigin = NSPoint.zero

    /// Scrolls until `point` of the document is at the top-left corner of the scroll view,
    /// or as close to it as the document allows.
    func scroll(_ scrollView: NSScrollView, to point: NSPoint, duration: TimeInterval) {
        stop()
        let clipView = scrollView.contentView
        let target = clipView.constrainBoundsRect(NSRect(origin: point, size: clipView.bounds.size)).origin
        guard duration > 0, target != clipView.bounds.origin else {
            move(scrollView, to: target)
            return
        }

        if #available(macOS 14, *) {
            self.scrollView = scrollView
            startOrigin = clipView.bounds.origin
            targetOrigin = target
            lastOrigin = startOrigin
            startTime = CACurrentMediaTime()
            self.duration = duration
            let link = scrollView.displayLink(target: self, selector: #selector(animationFrame(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            move(scrollView, to: target)
        }
    }

    func stop() {
        if #available(macOS 14, *) {
            (displayLink as? CADisplayLink)?.invalidate()
        }
        displayLink = nil
        scrollView = nil
    }

    @available(macOS 14, *)
    @objc private func animationFrame(_ link: CADisplayLink) {
        guard let scrollView else {
            stop()
            return
        }
        let origin = scrollView.contentView.bounds.origin
        guard abs(origin.x - lastOrigin.x) < 0.5, abs(origin.y - lastOrigin.y) < 0.5 else {
            // Something else scrolled the text, such as the trackpad: it wins.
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
        lastOrigin = scrollView.contentView.bounds.origin
        if progress >= 1 {
            stop()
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
