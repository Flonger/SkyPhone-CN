// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone edition. Screen comparisons stop at equivalent decision limits.
import CoreGraphics
import CoreVideo
import Foundation

// Pace only the outgoing stream. A pending action or a new sharing
// boundary always takes priority over idle throttling.
struct ScreenPacing {
    private var lastAttempt = Date.distantPast
    private var unchanged = 0

    mutating func shouldRender(_ stamp: Date, urgent: Bool, voiceActive: Bool = false, highLatency: Bool = false) -> Bool {
        // Recheck the page promptly when voice breaks an idle spell. If RTT is
        // elevated, reserve bandwidth for speech by spacing nonessential video.
        let interval = voiceActive ? (highLatency ? 0.25 : 0.09) : (unchanged >= 3 ? 0.32 : 0.125)
        guard stamp > lastAttempt, urgent || stamp.timeIntervalSince(lastAttempt) >= interval else { return false }
        lastAttempt = stamp
        return true
    }

    mutating func rendered(duplicate: Bool) {
        unchanged = duplicate ? min(3,unchanged+1) : 0
    }
}

// The worker writes a pooled buffer once. From then on the app only reads it.
struct PreparedScreen: @unchecked Sendable {
    let buffer: CVPixelBuffer
    let duplicate: Bool
    var sample = ScreenSample()
    var switchChanged = false
}

actor SkydiveRenderer {
    private var pool: CVPixelBufferPool?
    private var previous: CVPixelBuffer?
    private var previousTime = Date.distantPast
    private let width: Int
    private let height: Int

    init(width:Int,height:Int) {
        self.width = width
        self.height = height
    }

    // Only use the early frame for a localized green switch transition.
    // Other taps, scrolling lists and unrelated animations use the normal gate.
    private func changedSwitch(at point: CGPoint, base: UnsafeRawPointer, stride: Int) -> Bool {
        guard point.x > 0.73, let previous, CVPixelBufferGetBytesPerRow(previous) == stride,
              CVPixelBufferLockBaseAddress(previous,.readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(previous,.readOnly) }
        guard let old = CVPixelBufferGetBaseAddress(previous) else { return false }
        let cx = Int(point.x * Double(width)), cy = Int(point.y * Double(height))
        var gained = 0, lost = 0, outside = 0, samples = 0
        for y in Swift.stride(from:height/12,to:height-height/12,by:max(1,width/160)) {
            for x in Swift.stride(from:0,to:width,by:max(1,width/160)) {
                let offset = y*stride + x*4
                let a = old.load(fromByteOffset:offset,as:UInt32.self)
                let b = base.load(fromByteOffset:offset,as:UInt32.self)
                if abs(x-cx) < width/8 && abs(y-cy) < width/18 {
                    func green(_ pixel: UInt32) -> Bool {
                        let g = Int((pixel >> 8) & 255)
                        return g > 120 && g > Int((pixel >> 16) & 255)+48 && g > Int(pixel & 255)+36
                    }
                    if green(a) && !green(b) { lost += 1 }
                    if !green(a) && green(b) { gained += 1 }
                    samples += 1
                } else if a != b {
                    outside += 1
                    if outside > 24 { return false }
                }
            }
        }
        return samples > 0 && abs(gained-lost)*10 > samples
    }

    func prepare(_ image:CGImage, time:Date, compareWith:Date?,
                 tapTarget: CGPoint? = nil, reference: Date? = nil) -> PreparedScreen? {
        guard !Task.isCancelled else { return nil }
        if pool == nil {
            let format: [CFString:Any] = [
                kCVPixelBufferIOSurfacePropertiesKey:[:] as CFDictionary,
                kCVPixelBufferWidthKey:width, kCVPixelBufferHeightKey:height,
                kCVPixelBufferPixelFormatTypeKey:kCVPixelFormatType_32BGRA,
                kCVPixelBufferCGImageCompatibilityKey:true,
                kCVPixelBufferCGBitmapContextCompatibilityKey:true
            ]
            guard CVPixelBufferPoolCreate(nil,nil,format as CFDictionary,&pool) == kCVReturnSuccess else { return nil }
        }
        var output: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil,pool,&output) == kCVReturnSuccess,
              let pixel = output, CVPixelBufferLockBaseAddress(pixel,[]) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixel,[]) }
        let stride = CVPixelBufferGetBytesPerRow(pixel)
        guard let base = CVPixelBufferGetBaseAddress(pixel),
              let context = CGContext(data:base,width:width,height:height,bitsPerComponent:8,bytesPerRow:stride,
                space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        context.flush()
        if compareWith == previousTime, let previous, CVPixelBufferGetBytesPerRow(previous) == stride,
           CVPixelBufferLockBaseAddress(previous,.readOnly) == kCVReturnSuccess {
            defer { CVPixelBufferUnlockBaseAddress(previous,.readOnly) }
            // Ignore clock / Dynamic Island animation only for duplicate
            // suppression. Every submitted frame still includes the full UI.
            let offset = (height / 20) * stride
            if let last = CVPixelBufferGetBaseAddress(previous),
               memcmp(base.advanced(by:offset),last.advanced(by:offset),stride*height-offset) == 0 {
                return PreparedScreen(buffer:pixel,duplicate:true)
            }
        }
        let changed = tapTarget.map { reference == previousTime && changedSwitch(at:$0,base:base,stride:stride) } ?? false
        previous = pixel
        previousTime = time
        return PreparedScreen(buffer:pixel,duplicate:false,sample:ScreenSample(base:base,width:width,height:height,stride:stride),switchChanged:changed)
    }
}

// Keep only a sparse in-memory reference to the view sent to the model.
// Exclude system status and home indicator animation from action confirmation.
struct ScreenSample: Sendable {
    private var pixels: [UInt32] = []
    private var width = 0, height = 0
    init() {}
    init(base: UnsafeRawPointer, width: Int, height: Int, stride: Int) {
        self.width = width
        self.height = height
        let columns = (width-2*(width/32)+max(1,width/160)-1)/max(1,width/160)
        let rows = (height-height/12-height/16+max(1,height/240)-1)/max(1,height/240)
        pixels.reserveCapacity(rows*columns)
        for y in Swift.stride(from:height/12,to:height-height/16,by:max(1,height/240)) {
            for x in Swift.stride(from:width/32,to:width-width/32,by:max(1,width/160)) {
                pixels.append(base.load(fromByteOffset:y*stride+x*4,as:UInt32.self))
            }
        }
    }

    private static func differs(_ a: UInt32, _ b: UInt32) -> Bool {
        if a == b { return false }
        for shift in [0,8,16] {
            if abs(Int((a >> shift) & 255) - Int((b >> shift) & 255)) > 24 { return true }
        }
        return false
    }

    // Return min(actual changes, limit). An unbounded call still counts every pixel.
    func changed(from other: Self, stoppingAt limit: Int = .max) -> Int? {
        guard !pixels.isEmpty, pixels.count == other.pixels.count else { return nil }
        guard limit > 0 else { return 0 }
        var changed = 0
        for index in pixels.indices where Self.differs(pixels[index], other.pixels[index]) {
            changed += 1
            if changed == limit { break }
        }
        return changed
    }

    var count: Int { pixels.count }

    // A video, carousel or map may never become stationary. Accept a changed
    // interface only when multiple detailed tiles of new chrome have settled
    // on two frames. This releases an observation, never an extra input.
    func settledInterface(from original: Self, after prior: Self) -> Bool {
        guard min(width,height) >= 240, width == original.width, height == original.height,
              width == prior.width, height == prior.height, pixels.count == prior.count,
              pixels.count == original.count else { return false }
        let step = max(1,width/160)
        let cols = (width-2*(width/32)+step-1)/step
        let rows = pixels.count / cols
        var tiles = 0, columnMask = 0, rowMask = 0
        // Skip the video center. Sample a band at each end of the screen.
        for y in [0,1,2,9,10,11] {
            for x in 0..<8 {
                let ys = (rows*y/12)..<(rows*(y+1)/12)
                let xs = (cols*x/8)..<(cols*(x+1)/8)
                let area = xs.count * ys.count
                let allowance = area/50
                var changed = 0, moving = 0, edges = 0
                scan: for row in ys {
                    var index = row*cols+xs.lowerBound
                    var last = pixels[index]
                    for _ in xs {
                        let pixel = pixels[index]
                        if Self.differs(pixel,prior.pixels[index]) {
                            moving += 1
                            if moving > allowance { break scan }
                        }
                        if Self.differs(pixel,original.pixels[index]) { changed += 1 }
                        if Self.differs(pixel,last) { edges += 1 }
                        last = pixel
                        index += 1
                    }
                }
                guard moving <= allowance, changed*6 >= area, edges*25 >= area else { continue }
                tiles += 1
                columnMask |= 1 << x
                rowMask |= 1 << y
                if tiles >= 6 && columnMask.nonzeroBitCount >= 4 && rowMask.nonzeroBitCount >= 2 { return true }
            }
        }
        return false
    }

    // A video can keep moving long after a white/red control on its right edge toggles.
    // Check ONLY the vicinity of an actual tap against the frame that preceded it.
    // Never issue input here. A second fresh observation must show the same change.
    struct IconChange {
        let on: Bool
        let changed: Set<Int>
        func agrees(with prior: Self) -> Bool {
            on == prior.on && changed.intersection(prior.changed).count * 10 >=
                max(changed.count,prior.changed.count) * 7
        }
    }
    private static func iconColor(_ pixel: UInt32) -> Int {
        let r = Int((pixel >> 16) & 255), g = Int((pixel >> 8) & 255), b = Int(pixel & 255)
        if min(r,g,b) >= 210 && max(r,g,b) - min(r,g,b) <= 32 { return 1 }
        if r >= 190 && r-g >= 90 && r-b >= 52 && g <= 136 && b <= 177 { return 2 }
        return 0
    }
    func iconChange(from other: Self, at tap: CGPoint) -> IconChange? {
        guard width >= 240, height > width, width == other.width, height == other.height,
              pixels.count == other.pixels.count, (0.79...0.979).contains(tap.x),
              (0.20...0.88).contains(tap.y) else { return nil }
        let dx = max(1,width/160), dy = max(1,height/240)
        let columns = (width - 2 * (width/32) + dx - 1) / dx
        let rows = pixels.count / columns
        let cx = Int(tap.x * CGFloat(width)) - width/32
        let cy = Int(tap.y * CGFloat(height)) - height/12
        let radius = max(1,width*6/100), outer = radius*3/2
        let x1 = max(0,(cx-outer)/dx), x2 = min(columns-1,(cx+outer)/dx)
        let y1 = max(0,(cy-outer)/dy), y2 = min(rows-1,(cy+outer)/dy)
        guard x1 < x2, y1 < y2 else { return nil }
        var red = Set<Int>(), white = Set<Int>()
        var inner = 0, ring = 0, outside = 0
        for row in y1...y2 {
            for col in x1...x2 {
                let idx = row * columns + col
                let distance = max(abs(col*dx-cx),abs(row*dy-cy))
                let inside = distance <= radius
                if inside { inner += 1 } else { ring += 1 }
                let a = Self.iconColor(other.pixels[idx]), b = Self.iconColor(pixels[idx])
                guard a + b == 3 else { continue }
                if !inside { outside += 1; continue }
                if b == 2 { red.insert(idx) } else { white.insert(idx) }
            }
        }
        let more = red.count > white.count ? red : white
        guard more.count >= max(12,inner/9), more.count <= 4*inner/5,
              min(red.count,white.count)*5 <= more.count, outside*7 <= ring,
              more.contains(where: { index in
                  abs((index % columns)*dx-cx) < radius/2 && abs((index / columns)*dy-cy) < radius/2
              }) else { return nil }
        return IconChange(on:red.count > white.count,changed:more)
    }
    var hasContent: Bool {
        guard let first = pixels.first else { return false }
        return pixels.lazy.filter { Self.differs(first,$0) }.prefix(8).count == 8
    }
}

extension ScreenSample {
    struct VideoHeart: Sendable {
        let point: CGPoint
        let liked: Bool

        func samePosition(as other: Self) -> Bool {
            abs(point.x-other.point.x) <= 0.009 && abs(point.y-other.point.y) <= 0.005
        }
    }

    // The sparse moving-media sample cannot resolve the notch or distinguish
    // a heart from a round button. Inspect a fresh, upright portrait screenshot
    // on demand, independently of the existing post-tap comparison.
    static func videoHeart(in image: CGImage) -> VideoHeart? {
        guard image.width >= 320, image.width < image.height,
              (0.40...0.61).contains(Double(image.width)/Double(image.height)) else { return nil }
        let width = 390, height = Int((390.0*Double(image.height)/Double(image.width)).rounded())
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info),
              let base = ctx.data else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image,in:CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height)))
        ctx.flush()
        defer { withExtendedLifetime(ctx) {} }
        let pixels = base.assumingMemoryBound(to:UInt32.self)
        // A zero border lets each flood fill stop safely even on a solid page.
        var mask = [UInt8](repeating:0,count:width*height)
        for y in (height/5)..<(height*9/10) {
            for x in 309..<(width-1) {
                let i = y*width+x, pixel = pixels[i]
                guard pixel >> 24 >= 230 else { return nil }
                let r = Int((pixel >> 16) & 255), g = Int((pixel >> 8) & 255), b = Int(pixel & 255)
                if r >= 205, g < 120, b <= 153, r-b >= 88, r-g >= 112 {
                    mask[i] = 2
                } else if min(r,g,b) >= 236, max(r,g,b)-min(r,g,b) <= 18 {
                    mask[i] = 1
                } else if max(r,g,b) <= 43, max(r,g,b)-min(r,g,b) <= 18 {
                    mask[i] = 3
                }
            }
        }
        var hearts: [RailIcon] = [], comments: [RailIcon] = []
        var queue: [Int] = []
        for y in (height/5)..<(height*9/10) {
            for x in 309..<(width-1) {
                let seed = y*width+x, color = mask[seed]
                guard color != 0 else { continue }
                queue.removeAll(keepingCapacity:true)
                queue.append(seed)
                mask[seed] = 0
                var cursor = 0, left = x, right = x, bottom = y
                while cursor < queue.count {
                    let i = queue[cursor]
                    cursor += 1
                    left = min(left,i%width)
                    right = max(right,i%width)
                    bottom = max(bottom,i/width)
                    for neighbor in [i-width,i-1,i+1,i+width] where mask[neighbor] == color {
                        mask[neighbor] = 0
                        queue.append(neighbor)
                    }
                }
                let w = right-left+1, h = bottom-y+1
                guard (22...46).contains(w), (20...45).contains(h),
                      left > 309, right < width-2, queue.count*2 >= w*h else { continue }
                let icon = RailIcon(x:(left+right)/2,y:(y+bottom)/2,color:color)
                var rows = [Int](repeating:0,count:h)
                var top = [Int](repeating:h,count:w)
                var centers = [Int](repeating:0,count:h)
                var filled = [Bool](repeating:false,count:w*h)
                for i in queue {
                    let col = i%width-left, row = i/width-y
                    rows[row] += 1
                    top[col] = min(top[col],row)
                    centers[row] += col
                    filled[row*w+col] = true
                }
                // Two lobes, central cleft, broad solid shoulders and an
                // approximately centered, progressively narrowing tip.
                let middle = w/2
                let notch = max(top[middle-1],top[middle],top[middle+1])
                let peak = max(top[(w/8)..<(w*2/5)].min()!,top[(w*3/5)..<(w*7/8)].min()!)
                let solid = (h/3...h/2).allSatisfy { row in
                    rows[row]*4 >= w*3 && (w/4...w*3/4).allSatisfy { filled[row*w+$0] }
                }
                let tapered = rows[h*3/4] < rows[h/2] && rows[h-2]*3 < w &&
                    rows[h*3/4]*10 >= w*3 && rows[h*3/4]*10 <= w*7
                let centered = (h/4..<h).allSatisfy { row in
                    abs(centers[row]-middle*rows[row]) <= max(2,w/10)*rows[row]
                }
                if w*10 >= h*9, w*10 <= h*14, notch-peak >= 2, notch <= h/3,
                   solid, tapered, centered, queue.count*10 >= w*h*5, queue.count*10 <= w*h*8 {
                    hearts.append(icon)
                    if hearts.count > 1 { return nil }
                } else if color != 2, w*10 >= h*8, w*10 <= h*14, queue.count*10 >= w*h*6 {
                    // The filled comment bubble has a row of three inset dots.
                    // A circle, avatar, star, plus or solid square is insufficient.
                    for row in (h*3/10)...(h*6/10) {
                        var holes = 0, ink = false, gap = 0
                        for col in 0..<w {
                            if filled[row*w+col] {
                                if ink && gap >= 2 && gap <= w/4 { holes += 1 }
                                gap = 0
                                ink = true
                            } else if ink { gap += 1 }
                        }
                        if holes == 3 { comments.append(icon); break }
                    }
                }
            }
        }
        guard hearts.count == 1, let heart = hearts.first,
              (342...368).contains(heart.x), (height*32/100...height*71/100).contains(heart.y),
              comments.filter({
                  abs($0.x-heart.x) <= 6 && (48...94).contains($0.y-heart.y) &&
                  (heart.color == 2 || $0.color == heart.color)
              }).count == 1 else { return nil }
        let point = CGPoint(x:(CGFloat(heart.x)+0.5)/CGFloat(width),y:(CGFloat(heart.y)+0.5)/CGFloat(height))
        return VideoHeart(point:point,liked:heart.color == 2)
    }

    private struct RailIcon {
        let x: Int
        let y: Int
        let color: UInt8
    }
}

struct ScreenConfirmation {
    enum Kind { case tap, navigation, scroll, launch }
    let before: ScreenSample
    let kind: Kind
    private var candidate: ScreenSample?
    private let tapTarget: CGPoint?
    private var pendingIcon: ScreenSample.IconChange?
    private var last = Date.distantPast

    private var unchangedFrames = 0

    // A single frame can still be the capture in flight at input time.
    // Two unchanged observations are a no-op, not a capture outage.
    var unchanged: Bool { unchangedFrames >= 2 }

    // iOS can keep delivering the previous app while Home or a launch
    // is pending. Those frames alone cannot rule out a delayed handoff.
    var needsRecovery: Bool { kind == .launch || !unchanged }

    mutating func captureInterrupted() {
        // Never compare across a gap. Require fresh evidence after recovery.
        candidate = nil
        pendingIcon = nil
        unchangedFrames = 0
    }

    init(before: ScreenSample, kind: Kind, tapTarget: CGPoint? = nil) {
        self.before = before
        self.kind = kind
        self.tapTarget = tapTarget
    }

    // Identical copies of the old screen, blank launch frames and a moving
    // transition cannot confirm an action. A timeout is handled as failure.
    mutating func accepts(_ sample: ScreenSample, at stamp: Date, switchChanged: Bool = false) -> Bool {
        guard stamp > last else { return false }
        last = stamp
        if kind == .tap && switchChanged { return true }
        if kind == .tap, let tapTarget {
            let change = sample.iconChange(from:before,at:tapTarget)
            let prior = pendingIcon
            pendingIcon = change
            if let change, let prior, change.agrees(with:prior) { return true }
        }
        // A small spinner can keep changing on an otherwise stationary list.
        // Require broader motion for scrolling without penalizing small taps.
        let minimum: Int
        switch kind {
        case .launch: minimum = max(8,sample.count/50)
        case .scroll: minimum = max(4,sample.count/400)
        case .tap, .navigation: minimum = 4
        }
        // The allowed motion saturates at 1% of the sample. Past four times
        // that cap, further changes cannot affect either test below.
        let motionCap = sample.count / 100
        let changeLimit = max(minimum, 4 * motionCap)
        guard sample.hasContent, let changed = sample.changed(from: before, stoppingAt: changeLimit) else {
            captureInterrupted()
            return false
        }
        unchangedFrames = changed < minimum ? unchangedFrames + 1 : 0
        guard changed >= minimum else {
            candidate = nil
            return false
        }
        defer { candidate = sample }
        let motionLimit = min(changed / 4, motionCap)
        // Reject once over the threshold. Acceptance still requires a full scan.
        guard let candidate, let motion = sample.changed(from: candidate, stoppingAt: motionLimit + 1) else { return false }
        if motion <= motionLimit { return true }
        return changed >= motionCap && sample.settledInterface(from:before,after:candidate)
    }
}
