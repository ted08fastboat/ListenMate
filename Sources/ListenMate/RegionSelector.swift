import AppKit

/// 全屏半透明遮罩 + 拖动框选区域。按下 Esc 或右键取消。
final class RegionSelectionController {
    static let shared = RegionSelectionController()

    private var window: NSWindow?
    private var view: RegionSelectionView?
    private var completion: ((CGRect?) -> Void)?
    private(set) var isActive = false

    /// completion 回调的 rect 为 Cocoa 全局屏幕坐标；nil 表示取消。
    func begin(on screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        guard !isActive else { return }
        isActive = true
        self.completion = completion

        let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.hasShadow = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true

        let view = RegionSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.onFinish = { [weak self] localRect in
            guard let self else { return }
            let global: CGRect? = localRect.map {
                CGRect(x: screen.frame.minX + $0.minX,
                       y: screen.frame.minY + $0.minY,
                       width: $0.width,
                       height: $0.height)
            }
            self.finish(global)
        }
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(view)

        self.window = window
        self.view = view
    }

    func finish(_ rect: CGRect?) {
        window?.orderOut(nil)
        window = nil
        view = nil
        isActive = false
        let callback = completion
        completion = nil
        callback?(rect)
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class RegionSelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .cursorUpdate, .mouseMoved], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    private func location(_ event: NSEvent) -> NSPoint {
        convert(event.locationInWindow, from: nil)
    }

    private var selectionRect: CGRect? {
        guard let s = startPoint, let c = currentPoint else { return nil }
        return CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(c.x - s.x), height: abs(c.y - s.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let dim = NSColor.black.withAlphaComponent(0.45).cgColor
        let accent = NSColor(red: 0.36, green: 0.85, blue: 0.76, alpha: 1).cgColor

        let path = CGMutablePath()
        path.addRect(bounds)

        if let r = selectionRect, r.width > 2, r.height > 2 {
            path.addRect(r)
            ctx.addPath(path)
            ctx.setFillColor(dim)
            ctx.fillPath(using: .evenOdd)

            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5)
            ctx.stroke(r.insetBy(dx: 0.75, dy: 0.75))

            // 尺寸标签
            let label = "\(Int(r.width)) × \(Int(r.height))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            let size = (label as NSString).size(withAttributes: attrs)
            var origin = CGPoint(x: r.minX, y: r.minY - size.height - 10)
            if origin.y < 6 { origin.y = r.maxY + 8 }
            let bg = CGRect(x: origin.x, y: origin.y, width: size.width + 14, height: size.height + 6)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.72).cgColor)
            ctx.addPath(CGPath(roundedRect: bg, cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.fillPath()
            (label as NSString).draw(at: CGPoint(x: origin.x + 7, y: origin.y + 3), withAttributes: attrs)
        } else {
            ctx.addPath(path)
            ctx.setFillColor(dim)
            ctx.fillPath()

            // 顶部提示
            let hint = "拖动鼠标框选题目区域　·　Esc 或右键取消"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.92)
            ]
            let size = (hint as NSString).size(withAttributes: attrs)
            let pad: CGFloat = 16
            let box = CGRect(x: (bounds.width - size.width) / 2 - pad,
                             y: bounds.height - 110,
                             width: size.width + pad * 2,
                             height: size.height + 16)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.65).cgColor)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil))
            ctx.fillPath()
            (hint as NSString).draw(at: CGPoint(x: box.minX + pad, y: box.minY + 8), withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = location(event)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = location(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPoint = location(event)
        if let r = selectionRect, r.width >= 10, r.height >= 10 {
            onFinish?(r)
        } else {
            onFinish?(nil)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onFinish?(nil)
    }

    override func otherMouseDown(with event: NSEvent) {
        onFinish?(nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onFinish?(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onFinish?(nil)
    }
}
