import AppKit
import CoreGraphics
import ScreenCaptureKit

protocol WindowImageCapturing {
    func captureCG(windowID: CGWindowID, timeout: TimeInterval) async throws -> CGImage
    func captureSCK(windowID: CGWindowID, pid: Int32, pixelSize: CGSize?, timeout: TimeInterval) async throws -> CGImage
}

/// Shared system capture only. Scaling, cache policy and editor state belong to callers.
final class WindowImageCaptureBackend: WindowImageCapturing {
    static let shared = WindowImageCaptureBackend()
    private let pool: WindowCaptureWorkPool

    init(pool: WindowCaptureWorkPool = .shared) { self.pool = pool }

    func captureCG(windowID: CGWindowID, timeout: TimeInterval) async throws -> CGImage {
        try await pool.runCancellable(timeout: timeout) { isActive, done in
            DispatchQueue.global(qos: .userInitiated).async {
                guard isActive() else { done(.failure(CancellationError())); return }
                if let image = Self.imageWithContentLayers(windowID)
                    ?? CGWindowListCreateImage(.null, .optionIncludingWindow, windowID,
                                               [.boundsIgnoreFraming, .bestResolution]) {
                    done(.success(image))
                } else { done(.failure(WindowCaptureFailure.captureFailed)) }
            }
        }
    }

    func captureSCK(windowID: CGWindowID, pid: Int32, pixelSize: CGSize?, timeout: TimeInterval) async throws -> CGImage {
        guard #available(macOS 14.0, *) else { throw WindowCaptureFailure.windowUnavailable }
        return try await pool.runCancellable(timeout: timeout) { isActive, done in
            @Sendable func capture(_ window: SCWindow) {
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let native = CGSize(width: filter.contentRect.width * CGFloat(filter.pointPixelScale),
                                    height: filter.contentRect.height * CGFloat(filter.pointPixelScale))
                let size = pixelSize ?? native
                guard size.width.isFinite, size.height.isFinite,
                      WindowCaptureLimits.accepts(width: Int(size.width.rounded()), height: Int(size.height.rounded())) else {
                    done(.failure(WindowCaptureFailure.tooLarge)); return
                }
                let configuration = SCStreamConfiguration()
                configuration.width = max(1, Int(size.width.rounded()))
                configuration.height = max(1, Int(size.height.rounded()))
                configuration.showsCursor = false
                configuration.ignoreShadowsSingleWindow = true
                guard isActive() else { done(.failure(CancellationError())); return }
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, error in
                    if let image { done(.success(image)) }
                    else { done(.failure(error ?? WindowCaptureFailure.captureFailed)) }
                }
            }
            @Sendable func findWindow(in content: SCShareableContent?, error: Error?, orElse notFound: () -> Void) {
                guard isActive() else { done(.failure(CancellationError())); return }
                guard let content else { done(.failure(error ?? WindowCaptureFailure.captureFailed)); return }
                guard let window = content.windows.first(where: { $0.windowID == windowID && $0.owningApplication?.processID == pid }) else {
                    notFound(); return
                }
                capture(window)
            }
            @Sendable func searchAllWindows() {
                SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, error in
                    findWindow(in: content, error: error) { done(.failure(WindowCaptureFailure.windowGone)) }
                }
            }
            if #available(macOS 14.4, *), pid == getpid() {
                SCShareableContent.getCurrentProcessShareableContent { content, error in
                    findWindow(in: content, error: error) { done(.failure(WindowCaptureFailure.windowGone)) }
                }
            } else if Self.isOnScreen(windowID) {
                // 系统会为列表里的每个窗口逐个查询所属应用。离屏窗口可能累积到上万个，
                // 全量列表要数秒并必然超时，所以屏上窗口只列屏上窗口；期间离屏才退回全量。
                SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
                    findWindow(in: content, error: error, orElse: searchAllWindows)
                }
            } else {
                searchAllWindows()
            }
        }
    }

    /// 有些窗口的内容画在独立图层里，只截窗口本身会得到空白内容区，需要一起合成。
    /// 没有这类图层时返回 nil，由调用方按单个窗口截取。
    private static func imageWithContentLayers(_ windowID: CGWindowID) -> CGImage? {
        let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let layers = WindowListScan.contentLayerIDs(of: windowID, in: entries)
        guard !layers.isEmpty, let array = WindowListScan.windowArray(layers + [windowID]) else { return nil }
        return CGImage(windowListFromArrayScreenBounds: .null, windowArray: array,
                       imageOption: [.boundsIgnoreFraming, .bestResolution])
    }

    /// 只查询一个窗口，成本与系统窗口总数无关。
    static func isOnScreen(_ windowID: CGWindowID) -> Bool {
        let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]]
        return info?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    /// Detects captures whose content is essentially uniform (blank white,
    /// blank black, or fully transparent) — e.g. an app window whose backing
    /// store has not been rendered yet. Downsampled luminance variance check.
    static func isBlankCapture(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return true }

        let sampleWidth = min(32, width)
        let sampleHeight = min(32, height)
        func makeContext(_ colorSpace: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil,
                width: sampleWidth,
                height: sampleHeight,
                bitsPerComponent: 8,
                bytesPerRow: sampleWidth * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        // 沿用图片自身的 RGB 色彩空间，避免为 32×32 的采样转换整张原图的颜色。
        // 插值质量不能降低：点采样会把空白窗口误判为有内容。
        let native = image.colorSpace.flatMap { $0.model == .rgb ? makeContext($0) : nil }
        guard let context = native ?? makeContext(CGColorSpaceCreateDeviceRGB()),
              let data = context.data else {
            return true
        }
        // `data` 归 context 所有，读完之前不能让 ARC 提前释放它。
        defer { withExtendedLifetime(context) {} }
        context.clear(CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))

        let byteCount = sampleWidth * sampleHeight * 4
        let buffer = data.bindMemory(to: UInt8.self, capacity: byteCount)
        var sum: Int = 0
        var sumSquared: Int = 0
        var count = 0
        for index in stride(from: 0, to: byteCount, by: 4) {
            let alpha = Int(buffer[index + 3])
            guard alpha >= 16 else { continue }
            let luminance = (Int(buffer[index]) + Int(buffer[index + 1]) + Int(buffer[index + 2])) / 3
            sum += luminance
            sumSquared += luminance * luminance
            count += 1
        }
        // Fully transparent → nothing rendered → blank.
        guard count > 0 else { return true }

        let mean = sum / count
        let variance = sumSquared / count - mean * mean
        // Blank when there is almost no variance AND the content is uniformly
        // near-white or near-black (unrendered backing store).
        return variance < 120 && (mean > 240 || mean < 16)
    }


}
