import AppKit
import LoomCore
import LoomCoreAnimation
import LoomCoreAnimationCA

typealias LoomStoryRingModel = LoomStoryRing<CGColor>

private let ringColors = LoomStoryRingColors<CGColor> { LoomTheme.rgb($0) }

extension LoomStoryRing where Color == CGColor {
    static var basicColors: [CGColor] { ringColors.basic }
    static var closeColors: [CGColor] { ringColors.close }
    static var liveColors: [CGColor] { ringColors.live }
    static var seenLight: [CGColor] { ringColors.seenLight }

    init() {
        self.init(.null, defaults: ringColors, seen: nil) { _ in nil }
    }

    init(_ value: Value, theme: LoomTheme) {
        self.init(value, defaults: ringColors, seen: Self.defaultSeen(theme)) { theme.colorOrNil($0) }
    }

    var progressColors: [CGColor] { progressColors(ringColors) }

    static func defaultSeen(_ theme: LoomTheme) -> [CGColor] {
        guard theme.isDark else { return seenLight }
        let gray = theme.color(.token("secondary"), default: "secondary")
        let c = gray.copy(alpha: 0.5) ?? gray
        return [c, c]
    }

    static func gradient(_ colors: [CGColor]) -> CGGradient? {
        guard !colors.isEmpty else { return nil }
        let space = CGColorSpaceCreateDeviceRGB()
        if colors.count == 2 {
            var locations: [CGFloat] = [0, 1]
            return CGGradient(colorsSpace: space, colors: colors as CFArray, locations: &locations)
        }
        return CGGradient(colorsSpace: space, colors: (colors.count == 1 ? [colors[0], colors[0]] : colors) as CFArray, locations: nil)
    }

    func segments(size: CGSize) -> (seen: CGPath, unseen: CGPath)? {
        guard let layout = self.arcs(diameter: size.width) else { return nil }
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let radius = layout.radius
        func arcs(_ range: Range<Int>) -> CGPath {
            let path = CGMutablePath()
            for i in range {
                let start = layout.start(i)
                path.move(to: CGPoint(x: center.x + cos(start) * radius, y: center.y + sin(start) * radius))
                path.addArc(center: center, radius: radius, startAngle: start, endAngle: start + layout.angle, clockwise: false)
            }
            return path
        }
        return (arcs(layout.seen), arcs(layout.unseen))
    }

    func outline(size: CGSize) -> CGPath {
        let lineWidth = ringWidth
        let diameter = size.width
        let rect = CGRect(origin: CGPoint(x: size.width * 0.5 - diameter * 0.5, y: size.height * 0.5 - diameter * 0.5), size: size).insetBy(dx: lineWidth * 0.5, dy: lineWidth * 0.5)
        if rounded {
            let corner = self.corner(width: size.width, height: size.height)
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        return CGPath(ellipseIn: rect, transform: nil)
    }

    func draw(in ctx: CGContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let lineWidth = ringWidth
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        let start = CGPoint(x: 0, y: 0), end = CGPoint(x: 0, y: size.height)
        if let parts = segments(size: size) {
            let passes: [(CGPath, [CGColor])] = [
                (parts.seen, seen),
                (parts.unseen, activeColors),
            ] + (unseen > 0 ? [(parts.seen, activeColors.map { $0.copy(alpha: 1 - spacing) ?? $0 })] : [])
            for (path, colors) in passes where !path.isEmpty {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.replacePathWithStrokedPath()
                ctx.clip()
                if let g = LoomStoryRingModel.gradient(colors) {
                    ctx.drawLinearGradient(g, start: start, end: end, options: [])
                }
                ctx.restoreGState()
            }
            return
        }
        ctx.saveGState()
        ctx.addPath(outline(size: size))
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        if let g = LoomStoryRingModel.gradient(live || active ? activeColors : seen) {
            ctx.drawLinearGradient(g, start: start, end: end, options: [])
        }
        ctx.restoreGState()
    }
}

struct LoomStoryRingImage: Hashable {
    static let cache = LoomImageCache<LoomStoryRingImage>(byteLimit: 2 << 20, countLimit: 128)

    let model: LoomStoryRingModel
    let size: CGSize
    let scale: CGFloat
    let space: CGColorSpace

    func image() -> CGImage? {
        if let hit = Self.cache.get(self) { return hit }
        let drawn = draw()
        Self.cache.set(self, drawn)
        return drawn
    }

    private func draw() -> CGImage? {
        guard let (width, height) = LoomRuntimeLimits.bitmap(width: size.width, height: size.height, scale: scale, rounding: .toNearestOrAwayFromZero),
              let context = LoomRasterSpace.context(width: width, height: height, space: space) else { return nil }
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        model.draw(in: context, size: size)
        return context.makeImage()
    }
}

private final class StoryRingImageLayer: CALayer {
    override init() {
        super.init()
        anchorPoint = .zero
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func action(forKey event: String) -> CAAction? { NSNull() }
}

final class StoryRingLayer: LoomLayer {
    static let fadeKey = "storyRingOpacity"
    private let ring = StoryRingImageLayer()
    #if (DEBUG || LOOM_BENCH) && os(macOS)
    weak var gpuiView: LoomView?
    private var colorLayer: CALayer?

    #else
    private var colorLayer: LoomCAGradient?
    #endif

    override var rasterSpace: CGColorSpace {
        didSet {
            #if (DEBUG || LOOM_BENCH) && os(macOS)
            (colorLayer as? LoomGPUIOverlay)?.rendersInSRGB = rasterSpace === LoomRasterSpace.sRGB
            #endif
            if rasterSpace !== oldValue, let model { showRing(model.drawing) }
        }
    }

    private(set) var model: LoomStoryRingModel?
    private var shown: LoomStoryRingImage?
    private(set) var draws = 0

    override func commonInit() {
        super.commonInit()
        masksToBounds = false
        addSublayer(ring)
    }

    var showsProgress: Bool { colorLayer != nil }

    var ringLayer: CALayer { ring }

    func reset() {
        model = nil
        shown = nil
        ring.contents = nil
        ring.opacity = 1
        ring.removeAllAnimations()
        colorLayer?.removeFromSuperlayer()
        colorLayer = nil
    }

    override func configure(_ e: Element, theme: LoomTheme) {
        apply(LoomStoryRingModel(e.style.storyRing, theme: theme))
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        if let model, ring.frame.size != bounds.size {
            layoutRing(model, previous: model, animated: false)
        }
    }

    func apply(_ next: LoomStoryRingModel) {
        let animated = model != nil
        let previous = model
        model = next
        layoutRing(next, previous: previous, animated: animated && previous?.upload != nil && next.upload != nil && previous?.upload != next.upload && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if previous?.showsProgress != next.showsProgress {
            fade(next.showsProgress, animated: animated)
        }
    }

    private func layoutRing(_ m: LoomStoryRingModel, previous: LoomStoryRingModel?, animated: Bool) {
        showRing(m.drawing)
        guard m.showsProgress else { return }
        let frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.width)
        let inset = m.lineWidth * 0.5
        let stroke = LoomEllipseStroke(rect: frame.insetBy(dx: inset, dy: inset), width: m.progressWidth)
        let loading = m.upload == nil
        let mask = LoomStrokeLayer(bounds: frame, stroke: stroke, end: m.progressValue.map(Double.init) ?? LoomStoryRingMotion.dashLength, replicas: loading ? LoomStoryRingMotion.copies : nil)
        #if (DEBUG || LOOM_BENCH) && os(macOS)
        if LoomGPUIOverlay.enabled {
            let overlay = colorLayer as? LoomGPUIOverlay ?? LoomGPUIOverlay()
            if colorLayer == nil {
                overlay.rendersInSRGB = rasterSpace === LoomRasterSpace.sRGB
                overlay.opacity = 0
                colorLayer = overlay
                addSublayer(overlay)
            }
            overlay.apply(mask, paint: .init(start: .zero, end: .init(x: 0, y: 1), colors: m.progressColors),
                          scale: contentsScale, rotation: loading ? LoomStoryRingMotion.sweep : LoomStoryRingMotion.spin,
                          trim: loading ? LoomStoryRingMotion.trim : nil, animated: animated, view: gpuiView)
            return
        }
        let current = colorLayer as? LoomCAGradient
        #else
        let current = colorLayer
        #endif
        let colorLayer: LoomCAGradient
        if let current {
            colorLayer = current
            if previous?.progressColors != m.progressColors {
                colorLayer.colors = m.progressColors
            }
        } else {
            colorLayer = LoomCAGradient()
            colorLayer.anchorPoint = .zero
            colorLayer.opacity = 0
            colorLayer.apply(.init(start: .zero, end: .init(x: 0, y: 1), colors: m.progressColors))
            self.colorLayer = colorLayer
            addSublayer(colorLayer)
        }
        let transaction = LoomFrameCommit.transaction
        colorLayer.apply(mask, in: transaction, transition: animated ? 0.3 : nil)
        colorLayer.animateMask(loading ? LoomStoryRingMotion.sweep : LoomStoryRingMotion.spin, trim: loading ? LoomStoryRingMotion.trim : nil, in: transaction)
    }

    private func showRing(_ drawing: LoomStoryRingModel) {
        if ring.frame != bounds { ring.frame = bounds }
        let next = LoomStoryRingImage(model: drawing, size: bounds.size, scale: contentsScale, space: rasterSpace)
        guard shown != next else { return }
        shown = next
        ring.contentsScale = contentsScale
        ring.contents = next.image()
        draws += 1
    }

    private func fade(_ shows: Bool, animated: Bool) {
        let ringTarget: Float = shows ? 0 : 1
        animateOpacity(ring, to: ringTarget, animated: animated)
        if shows {
            if let colorLayer { animateOpacity(colorLayer, to: 1, animated: animated) }
        } else if let colorLayer {
            self.colorLayer = nil
            if animated {
                animateOpacity(colorLayer, to: 0, animated: true, removing: true)
            } else {
                colorLayer.removeFromSuperlayer()
            }
        }
    }

    private func animateOpacity(_ layer: CALayer, to value: Float, animated: Bool, removing: Bool = false) {
        let from = layer.presentation()?.opacity ?? layer.opacity
        layer.opacity = value
        guard animated, from != value else {
            if removing { layer.removeFromSuperlayer() }
            return
        }
        let transaction = LoomFrameCommit.transaction
        let track = LoomScalarTrack(.opacity, .tween(Double(from), Double(value)), duration: 0.2, curve: .easeOut)
        let remove: () -> Void = { [weak layer] in layer?.removeFromSuperlayer() }
        guard removing, LoomFrameCommit.defers else {
            return transaction.animate(track, on: layer, key: Self.fadeKey, completion: removing ? remove : nil)
        }
        transaction.animate(track, on: layer, key: Self.fadeKey)
        if !LoomFrameCommit.afterAnimations(on: layer, keys: [Self.fadeKey], remove) { remove() }
    }
}

#if (DEBUG || LOOM_BENCH) && os(macOS)
final class LoomGPUIOverlay: CALayer {
    static let enabled = ProcessInfo.processInfo.environment["LOOM_BACKEND"] == "gpui"
    private static let worker = DispatchQueue(label: "Loom.GPUI.Metal", qos: .userInteractive)
    private static let renderer: ValueTransformer? = {
        guard let path = ProcessInfo.processInfo.environment["LOOM_GPUI_BUNDLE"], path.hasPrefix("/"),
              let type = Bundle(path: path)?.principalClass as? ValueTransformer.Type else { return nil }
        return type.init()
    }()
    private static let bgraOperation = "ringBGRA"
    private static let supportsBGRA = renderer?.transformedValue([bgraOperation]) as? Bool == true
    private static var lastFrame: ([Double], CGImage)?
    private var cancel: (() -> Void)?
    private weak var clock: LoomFrameClock?
    private var stagedImage: CGImage?
    private var started = 0.0
    private var change: (time: Double, track: LoomScalarTrack)?
    private var model: LoomStrokeLayer?
    private var palette = [Double]()
    private var rotation: LoomScalarTrack?
    private var trim: LoomScalarTrack?
    private var requestedTime = 0.0
    private var failure: String?
    private var pending = false
    private var queued = false
    var rendersInSRGB = false {
        didSet {
            guard oldValue != rendersInSRGB, model != nil else { return }
            stagedImage = nil
            render(at: requestedTime)
        }
    }

    override func action(forKey event: String) -> CAAction? { NSNull() }
    deinit { cancel?() }

    private static func rgba(_ color: CGColor) -> Double? {
        guard let channels = color.converted(to: LoomRasterSpace.sRGB, intent: .defaultIntent, options: nil)?.components,
              channels.count == 4, channels.allSatisfy({ $0.isFinite }) else { return nil }
        return channels.reduce(0) { $0 * 256 + Double((max(0, min(1, $1)) * 255).rounded()) }
    }

    private func unsupported(_ reason: String) {
        if failure != reason { NSLog("Loom GPUI unsupported: %@", reason) }
        failure = reason
        stagedImage = nil
        contents = nil
        borderColor = NSColor.magenta.cgColor
        borderWidth = 2
        cancel?()
        cancel = nil
    }

    func apply(_ next: LoomStrokeLayer, paint: LoomLinearGradient<[CGColor]>, scale: CGFloat,
               rotation: LoomScalarTrack, trim: LoomScalarTrack?, animated: Bool, view: LoomView?) {
        present()
        frame = next.bounds.cgRect
        contentsScale = scale
        let side = (bounds.width * scale).rounded()
        guard (1...1024).contains(side), bounds.width == bounds.height, next.stroke.rect.size.width > 0,
              next.stroke.rect.width == next.stroke.rect.height, next.stroke.rect.midX == bounds.midX, next.stroke.rect.midY == bounds.midY,
              next.stroke.width >= 0, next.stroke.width <= bounds.width else {
            unsupported("circular stroke outside 1...1024 pixels")
            return
        }
        let colors = paint.colors.compactMap(Self.rgba)
        guard paint.start == .zero, paint.end == .init(x: 0, y: 1), paint.colors.count == 2, colors.count == 2 else {
            unsupported("expected a vertical two-stop gradient, got \(paint.colors.count) stops")
            return
        }
        let now = LoomFrameCommit.transaction.targetTime ?? (view?.frameClock?.manual == true ? view?.frameClock?.frameTarget : nil) ?? CACurrentMediaTime()
        if model == nil || next.replicas != model?.replicas || failure != nil {
            started = now
            change = nil
        } else if let old = model, next.end != old.end {
            let from = end(at: now, default: old.end)
            change = animated ? (now, LoomScalarTrack(.strokeEnd, .tween(from, next.end), duration: 0.3, curve: .easeInOut)) : nil
        }
        failure = nil
        borderWidth = 0
        model = next
        palette = colors
        self.rotation = rotation
        self.trim = trim
        if cancel == nil {
            cancel = view?.loomFrames(maxFps: 0) { [weak self] _ in
                guard let self else { return }
                self.present()
                self.render(at: LoomFrameCommit.transaction.targetTime ?? CACurrentMediaTime())
            }
            clock = view?.frameClock
        }
        render(at: now)
    }

    private func end(at time: Double, default value: Double) -> Double {
        guard let change else { return value }
        return change.track.sample(elapsed: time - change.time) ?? value
    }

    private func present() {
        guard let stagedImage else { return }
        self.stagedImage = nil
        contents = stagedImage
    }

    private func render(at time: Double) {
        requestedTime = time
        if pending {
            queued = true
            return
        }
        guard failure == nil, let model, let angle = rotation?.sample(elapsed: time - started) else { return }
        let side = Int((bounds.width * contentsScale).rounded())
        let scale = Double(side) / bounds.width
        var request = [Double(side), model.stroke.rect.width * scale / 2, model.stroke.width * scale] + palette
        LoomStoryRingMotion.arcs(angle: angle, end: end(at: time, default: model.end), copies: model.replicas, trim: trim, elapsed: time - started) { from, sweep in
            request.append(from)
            request.append(sweep)
        }
        pending = true
        Self.worker.async { [weak self, request, rendersInSRGB] in
            let image = Self.image(request, side: side, sRGB: rendersInSRGB)
            DispatchQueue.main.async {
                guard let self else { return }
                defer {
                    self.pending = false
                    if self.queued {
                        self.queued = false
                        self.render(at: self.requestedTime)
                    }
                }
                guard self.failure == nil, self.rendersInSRGB == rendersInSRGB,
                      self.model?.stroke == model.stroke, self.model?.replicas == model.replicas,
                      self.palette.elementsEqual(request[3...4]), (self.bounds.width * self.contentsScale).rounded() == request[0] else { return }
                guard let image else { return self.unsupported("Metal render failed, check LOOM_GPUI_BUNDLE") }
                self.stagedImage = image
                let needsFirstImage = self.contents == nil && self.animation(forKey: StoryRingLayer.fadeKey) == nil
                if needsFirstImage || self.clock?.isRunning != true { self.present() }
            }
        }
    }

    private static func image(_ request: [Double], side: Int, sRGB: Bool) -> CGImage? {
        let bgra = sRGB && supportsBGRA
        let format = bgra ? LoomBitmap.bgra : CGImageAlphaInfo.last.rawValue
        if let lastFrame, lastFrame.1.bitmapInfo.rawValue == format, lastFrame.0 == request { return lastFrame.1 }
        let input: Any = bgra ? [bgraOperation, request] : request
        guard let data = renderer?.transformedValue(input) as? Data, data.count == side * side * 4,
              let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: LoomRasterSpace.sRGB, bitmapInfo: CGBitmapInfo(rawValue: format),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        lastFrame = (request, image)
        return image
    }
}
#endif
