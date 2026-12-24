//
//  DockGlanceView.swift
//  Switchly
//
//  快速滑过 Dock 时的轻量速览。
//
//  完整预览每换一次应用都要重建卡片、测量布局并重绘材质，约 20 ms；快速滑动
//  每 50 ms 就换一次，来不及做完就又重来。这里直接更新一组复用的图层：图标、
//  名称、已有截图和标题。指针停下后由完整界面接手，本视图淡出。
//

import AppKit
import SwiftUI

struct DockGlanceContent {
    let appName: String
    let bundleURL: URL?
    let windows: [WindowInfo]
    let isUnresolved: Bool
    /// 与完整预览相同的面板尺寸，接手时不跳动。
    let size: CGSize
    let settings: AppSettings
}

/// 只负责显示，不接收点击；停留后可点击的是下面的完整界面。
final class DockGlanceView: NSView {
    private final class CardLayers {
        let root = CALayer()
        let slot = CALayer()
        let image = CALayer()
        let title = CATextLayer()

        init() {
            root.cornerRadius = DesignTokens.Radius.card
            root.cornerCurve = .continuous
            slot.cornerRadius = DesignTokens.Radius.thumbnail
            slot.cornerCurve = .continuous
            slot.masksToBounds = true
            image.cornerCurve = .continuous
            image.masksToBounds = true
            root.addSublayer(slot)
            slot.addSublayer(image)
            root.addSublayer(title)
        }
    }

    private let icon = CALayer()
    private let name = CATextLayer()
    private let subtitle = CATextLayer()
    private let message = CATextLayer()
    private let emptyIcon = CALayer()
    private var cards: [CardLayers] = []
    private let thumbnail: (WindowInfo) -> NSImage?
    private var fadeRevision = 0

    private static let nameFont = NSFont.preferredFont(forTextStyle: .headline)
    private static let subtitleFont = NSFont.preferredFont(forTextStyle: .caption1)
    private static let titleFont = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize,
                                                     weight: .medium)

    init(thumbnail: @escaping (WindowInfo) -> NSImage? = { ThumbnailService.shared.getCachedThumbnail(for: $0) }) {
        self.thumbnail = thumbnail
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(false)
        icon.contentsGravity = .resizeAspect
        configure(name, font: Self.nameFont)
        configure(subtitle, font: Self.subtitleFont)
        configure(message, font: Self.subtitleFont)
        message.alignmentMode = .center
        emptyIcon.contentsGravity = .resizeAspect
        [icon, name, subtitle, message, emptyIcon].forEach { layer?.addSublayer($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 换成另一个应用的内容。图层复用，只改变化的属性。
    func show(_ content: DockGlanceContent) {
        fadeRevision += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.removeAllAnimations()
        layer?.opacity = 1
        isHidden = false
        effectiveAppearance.performAsCurrentDrawingAppearance { update(content) }
        CATransaction.commit()
    }

    /// 完整界面已就位，淡出速览。
    func handOff() {
        guard !isHidden, let layer else { return }
        fadeRevision += 1
        let revision = fadeRevision
        guard !MotionTokens.reduceMotion else {
            isHidden = true
            return
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.fadeRevision == revision else { return }
            self.isHidden = true
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = MotionTokens.contentSwapDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.opacity = 0
        layer.add(fade, forKey: "handOff")
        CATransaction.commit()
    }

    func dismiss() {
        fadeRevision += 1
        layer?.removeAllAnimations()
        isHidden = true
    }

    private func configure(_ text: CATextLayer, font: NSFont) {
        text.font = font
        text.fontSize = font.pointSize
        text.truncationMode = .end
        text.allowsFontSubpixelQuantization = true
    }

    private func set(_ text: CATextLayer, _ string: String, color: CGColor, scale: CGFloat) {
        if text.string as? String != string { text.string = string }
        if text.foregroundColor != color { text.foregroundColor = color }
        if text.contentsScale != scale { text.contentsScale = scale }
    }

    private func update(_ content: DockGlanceContent) {
        let settings = content.settings
        let scale = window?.backingScaleFactor ?? 2
        let width = content.size.width
        let primary = NSColor.labelColor.withAlphaComponent(1).cgColor
        let secondary = NSColor.secondaryLabelColor.cgColor

        let titleHeight = Self.lineHeight(Self.titleFont)
        let spec = settings.dockPreviewLayout.spec
        let header = DockGlanceLayout.header(width: width, nameHeight: Self.lineHeight(Self.nameFont),
                                             subtitleHeight: Self.lineHeight(Self.subtitleFont))
        icon.frame = header.icon
        icon.contentsScale = scale
        icon.contents = AppIconCache.icon(forDockApp: content.appName, bundleURL: content.bundleURL).flatMap { Self.bitmap($0, points: header.icon.size, scale: scale) }
        name.frame = header.name
        set(name, content.appName, color: primary, scale: scale)
        subtitle.frame = header.subtitle
        let count = String(format: settings.language.localizedString("%d windows"), content.windows.count)
        set(subtitle, content.isUnresolved ? settings.language.localizedString("Instance not identified") : count,
            color: secondary, scale: scale)

        message.isHidden = !content.windows.isEmpty
        emptyIcon.isHidden = message.isHidden
        if content.windows.isEmpty {
            let empty = DockGlanceLayout.emptyState(panel: content.size, headerHeight: header.height,
                                                    textHeight: Self.lineHeight(Self.subtitleFont))
            emptyIcon.frame = empty.icon
            emptyIcon.contentsScale = scale
            emptyIcon.contents = Self.emptySymbol(color: .secondaryLabelColor, scale: scale)
            message.frame = empty.text
            set(message, settings.language.localizedString(
                content.isUnresolved ? "Click the Dock icon to identify this instance" : "No windows"
            ), color: secondary, scale: scale)
        }

        let frames = DockGlanceLayout.cards(count: content.windows.count, panel: content.size, headerHeight: header.height,
                                            spec: spec, cardWidth: settings.dockPreviewCardWidth, titleHeight: titleHeight)
        // 横向布局的完整界面比面板略高，会居中溢出；速览跟随同样的偏移。
        let natural = (frames.map(\.maxY).max() ?? 0) + DockGlanceLayout.stripPadding.height
        let shift = spec.axis == .horizontal && !frames.isEmpty ? min(0, (content.size.height - natural) / 2) : 0
        layer?.sublayerTransform = CATransform3DMakeTranslation(0, shift, 0)
        while cards.count < frames.count {
            let card = CardLayers()
            configure(card.title, font: Self.titleFont)
            layer?.addSublayer(card.root)
            cards.append(card)
        }
        for (index, card) in cards.enumerated() {
            card.root.isHidden = index >= frames.count
            guard index < frames.count else {
                card.image.contents = nil
                continue
            }
            update(card, window: content.windows[index], frame: frames[index], settings: settings, scale: scale, ink: primary)
        }
    }

    private func update(_ card: CardLayers, window: WindowInfo, frame: CGRect, settings: AppSettings,
                        scale: CGFloat, ink: CGColor) {
        let translucent = settings.enableBackgroundBlur && settings.crystalMaterial.glassStyle != .opaque
        card.root.frame = frame
        card.root.backgroundColor = NSColor(settings.windowCardFill(
            opacity: translucent ? settings.crystalMaterial.cardOpacity : 1
        )).cgColor

        let inset = DockPanelMetrics.cardPadding / 2
        let slot = CGRect(x: inset, y: inset, width: settings.dockPreviewCardWidth, height: settings.dockPreviewCardWidth * 0.625)
        card.slot.frame = slot
        let border = ink.copy(alpha: DesignTokens.Thumbnail.borderOpacity)

        // 没有现成截图时先显示应用图标，截图等指针停留后再取。
        let shot = thumbnail(window)
        let placement = DockGlanceLayout.image(shot?.size, slot: slot.size, captionHeight: Self.lineHeight(Self.titleFont))
        card.image.frame = placement.frame
        card.image.contentsRect = placement.contentsRect
        card.image.cornerRadius = placement.floats ? DesignTokens.Radius.chip : 0
        // 细边框与完整卡片一致：浮窗描在截图上，其余描在槽位上。
        card.image.borderWidth = placement.floats ? DesignTokens.hairline : 0
        card.image.borderColor = border
        card.slot.borderWidth = placement.floats ? 0 : DesignTokens.hairline
        card.slot.borderColor = border
        card.slot.backgroundColor = shot == nil
            ? NSColor.textBackgroundColor.withAlphaComponent(translucent ? 0.3 : 0.1).cgColor
            : NSColor(settings.thumbnailBackdrop.resolvedColor()).cgColor
        card.image.contentsScale = scale
        card.image.contents = shot.flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            ?? AppIconCache.icon(forPID: window.ownerPID).flatMap { Self.bitmap($0, points: placement.frame.size, scale: scale) }

        let title = settings.showWindowTitles && !window.windowTitle.isEmpty
            ? window.windowTitle : settings.language.localizedString("Window")
        card.title.frame = CGRect(x: inset, y: slot.maxY + DockPanelMetrics.labelSpacing,
                                  width: slot.width, height: Self.lineHeight(Self.titleFont))
        set(card.title, title, color: ink, scale: scale)
    }

    private static func lineHeight(_ font: NSFont) -> CGFloat {
        (font.ascender - font.descender + font.leading).rounded(.up)
    }

    private static func emptySymbol(color: NSColor, scale: CGFloat) -> CGImage? {
        guard let symbol = NSImage(systemSymbolName: "rectangle.on.rectangle.slash", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 24, weight: .regular)) else { return nil }
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
        var rect = CGRect(x: 0, y: 0, width: symbol.size.width * scale, height: symbol.size.height * scale)
        return tinted.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private final class SizedBitmaps {
        var byWidth: [Int: CGImage] = [:]
    }

    private static let bitmaps: NSCache<NSImage, SizedBitmaps> = {
        let cache = NSCache<NSImage, SizedBitmaps>()
        cache.countLimit = 128
        return cache
    }()

    /// 应用图标含多种尺寸，每次挑选并绘制并不便宜，按显示尺寸缓存。
    private static func bitmap(_ image: NSImage, points: CGSize, scale: CGFloat) -> CGImage? {
        let pixels = CGSize(width: points.width * scale, height: points.height * scale)
        let sizes = bitmaps.object(forKey: image) ?? SizedBitmaps()
        if let cached = sizes.byWidth[Int(pixels.width)] { return cached }
        var rect = CGRect(origin: .zero, size: pixels)
        guard let bitmap = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        sizes.byWidth[Int(pixels.width)] = bitmap
        bitmaps.setObject(sizes, forKey: image)
        return bitmap
    }
}

/// 速览的几何，与 `DockPreviewView` 和 `DockWindowCard` 的布局对应。
enum DockGlanceLayout {
    static let headerPadding = CGSize(width: 14, height: 10)
    static let iconSize: CGFloat = 28
    static let headerSpacing: CGFloat = 10
    static let nameSpacing: CGFloat = 2
    static let stripPadding = CGSize(width: 12, height: 10)

    static func header(width: CGFloat, nameHeight: CGFloat, subtitleHeight: CGFloat)
        -> (icon: CGRect, name: CGRect, subtitle: CGRect, height: CGFloat) {
        let textHeight = nameHeight + nameSpacing + subtitleHeight
        let inner = max(iconSize, textHeight)
        let textX = headerPadding.width + iconSize + headerSpacing
        // 完整界面的标题后面有一个弹性空白，占去两份间距。
        let textWidth = max(0, width - textX - headerPadding.width - 2 * headerSpacing)
        let textY = headerPadding.height + (inner - textHeight) / 2
        return (
            CGRect(x: headerPadding.width, y: headerPadding.height + (inner - iconSize) / 2, width: iconSize, height: iconSize),
            CGRect(x: textX, y: textY, width: textWidth, height: nameHeight),
            CGRect(x: textX, y: textY + nameHeight + nameSpacing, width: textWidth, height: subtitleHeight),
            inner + 2 * headerPadding.height
        )
    }

    static func emptyState(panel: CGSize, headerHeight: CGFloat, textHeight: CGFloat) -> (icon: CGRect, text: CGRect) {
        let icon = CGSize(width: 42, height: 35)
        let spacing: CGFloat = 6
        let top = headerHeight + (panel.height - headerHeight - icon.height - spacing - textHeight) / 2
        return (CGRect(x: (panel.width - icon.width) / 2, y: top, width: icon.width, height: icon.height),
                CGRect(x: 0, y: top + icon.height + spacing, width: panel.width, height: textHeight))
    }

    static func cards(count: Int, panel: CGSize, headerHeight: CGFloat, spec: DockLayoutSpec, cardWidth: CGFloat,
                      titleHeight: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let card = CGSize(width: cardWidth + DockPanelMetrics.cardPadding,
                          height: cardWidth * 0.625 + DockPanelMetrics.cardPadding + DockPanelMetrics.labelSpacing + titleHeight)
        let columns = spec.columns(for: count)
        let rowWidth = CGFloat(columns) * card.width + CGFloat(columns - 1) * spec.spacing
        let originX = spec.axis == .horizontal ? stripPadding.width : max(stripPadding.width, (panel.width - rowWidth) / 2)
        return (0..<count).map { index in
            CGRect(x: originX + CGFloat(index % columns) * (card.width + spec.spacing),
                   y: headerHeight + stripPadding.height + CGFloat(index / columns) * (card.height + spec.spacing),
                   width: card.width, height: card.height)
        }
    }

    /// 截图在槽位里的位置，规则与完整卡片一致：比例接近时铺满并保留顶部，否则完整显示。
    static func image(_ size: CGSize?, slot: CGSize, captionHeight: CGFloat = 0) -> (frame: CGRect, contentsRect: CGRect, floats: Bool) {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let size, size.width > 0, size.height > 0 else {
            // 完整卡片的图标下方还有一行说明，图标位置按两者居中计算。
            let side: CGFloat = 24
            let caption = captionHeight > 0 ? captionHeight + DesignTokens.Spacing.xs : 0
            return (CGRect(x: (slot.width - side) / 2, y: (slot.height - side - caption) / 2, width: side, height: side), unit, false)
        }
        if DockPanelMetrics.thumbnailFills(image: size, slot: slot, tolerance: DesignTokens.Thumbnail.fillTolerance) {
            let scale = max(slot.width / size.width, slot.height / size.height)
            let visible = CGSize(width: slot.width / (size.width * scale), height: slot.height / (size.height * scale))
            return (CGRect(origin: .zero, size: slot),
                    CGRect(x: (1 - visible.width) / 2, y: 0, width: visible.width, height: visible.height), false)
        }
        let area = CGRect(origin: .zero, size: slot).insetBy(dx: DesignTokens.Spacing.xs, dy: DesignTokens.Spacing.xs)
        let scale = min(area.width / size.width, area.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return (CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2,
                       width: fitted.width, height: fitted.height), unit, true)
    }
}
