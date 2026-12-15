import Foundation
import AppKit
import ScreenCaptureKit

/// 截取指定屏幕（并排除 ListenMate 自己的窗口），以及把全局坐标的框选区域裁剪出来。
enum ScreenGrabber {
    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func capture(screen: NSScreen) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let targetID = displayID(of: screen)
        guard let display = content.displays.first(where: { $0.displayID == targetID }) ?? content.displays.first else {
            throw NSError(domain: "ListenMate", code: 10,
                          userInfo: [NSLocalizedDescriptionKey: "没有找到可截图的显示器"])
        }
        let ownApps = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let scale = CGFloat(filter.pointPixelScale)
        let cfg = SCStreamConfiguration()
        cfg.width = Int(CGFloat(display.width) * scale)
        cfg.height = Int(CGFloat(display.height) * scale)
        cfg.showsCursor = false
        cfg.capturesAudio = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        Log.write("screenshot \(image.width)x\(image.height) scale=\(scale) display=\(display.width)x\(display.height)pt")
        return image
    }

    /// globalRect 使用 Cocoa 全局屏幕坐标（原点主屏左下角）；screen 为框选所在的屏幕。
    static func crop(image: CGImage, globalRect: CGRect, screen: NSScreen) -> CGImage {
        let sf = screen.frame
        guard sf.width > 0, sf.height > 0 else { return image }
        let local = CGRect(x: globalRect.minX - sf.minX,
                           y: globalRect.minY - sf.minY,
                           width: globalRect.width,
                           height: globalRect.height)
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        // 归一化 → 像素；CGImage 裁剪坐标原点在左上角
        let r = CGRect(x: local.minX / sf.width * w,
                       y: (1 - local.maxY / sf.height) * h,
                       width: local.width / sf.width * w,
                       height: local.height / sf.height * h).integral
        let clamped = r.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !clamped.isNull, clamped.width > 4, clamped.height > 4 else { return image }
        return image.cropping(to: clamped) ?? image
    }
}
