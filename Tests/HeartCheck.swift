import Foundation
import CoreGraphics

@main
struct HeartCheck {
    static let location = CGPoint(x:0.91, y:0.515)
    static func sample(_ red: Bool, _ bg: UInt32, flood: Bool = false) -> ScreenSample {
        let width = 390, height = 844
        var pixels = [UInt32](repeating:bg,count:width*height)
        for j in -24...24 {
            for i in -24...24 {
                let lobe = (abs(i)-7)*(abs(i)-7) + (j+5)*(j+5) < 85
                guard flood || lobe || (j >= -3 && abs(i) + j < 16) else { continue }
                pixels[(434+j)*width+355+i] = red ? 0xfffe2c55 : 0xffffffff
            }
        }
        return pixels.withUnsafeBytes { raw in
            ScreenSample(base:raw.baseAddress!,width:width,height:height,stride:width*4)
        }
    }
    static func media(_ color: UInt32, toolbar: Bool) -> ScreenSample {
        let width = 390, height = 844
        var p = [UInt32](repeating:color,count:width*height)
        if toolbar {
            for y in 666..<805 {
                for x in 0..<width { p[y*width+x] = x%14 < 7 ? 0xffffffff : 0xff221a30 }
            }
        }
        return p.withUnsafeBytes { ScreenSample(base:$0.baseAddress!,width:width,height:height,stride:width*4) }
    }

    // Build full, top-left BGRA screenshots rather than injecting sample
    // coordinates into the detector. No phone, account or real tap required.
    static func rail(liked: Bool = false, light: Bool = false, duplicate: Bool = false,
                     comment: Bool = true, cover: Bool = false, shift: Int = 0,
                     square: Bool = false, commentShift: Int = 0) -> CGImage {
        let width = 390, height = 844
        let bg: UInt32 = light ? 0xffe4e4e4 : 0xff334157
        let ink: UInt32 = light ? 0xff181818 : 0xffffffff
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info)!
        let buffer = ctx.data!.assumingMemoryBound(to:UInt32.self)
        for i in 0..<(width*height) { buffer[i] = bg }
        let cx = 355, cy = 434+shift
        for j in -16...16 {
            for i in -16...16 {
                let lobe = (abs(i)-7)*(abs(i)-7) + (j+5)*(j+5) < 85
                if square || lobe || (j >= 0 && abs(i)+j < 16) {
                    if !cover || abs(i) > 4 {
                        buffer[(cy+j)*width+cx+i] = liked ? 0xfffe2c55 : ink
                    }
                    if duplicate { buffer[(cy+j-94)*width+cx+i] = ink }
                }
                let dot = (abs(i) <= 1 || abs(abs(i)-7) <= 1) && abs(j) <= 1
                if comment && i*i+j*j <= 225 && !dot {
                    buffer[(cy+69+j)*width+cx+commentShift+i] = ink
                }
            }
        }
        return ctx.makeImage()!
    }

    static func checkRail() {
        for light in [true,false] {
            for liked in [true,false] {
                guard let heart = ScreenSample.videoHeart(in:rail(liked:liked,light:light)),
                      let other = ScreenSample.videoHeart(in:rail(liked:!liked,light:light)),
                      let moved = ScreenSample.videoHeart(in:rail(liked:liked,light:light,shift:20)) else {
                    fatalError("Missing filled heart or aligned comments control")
                }
                precondition(heart.liked == liked && heart.samePosition(as:other))
                precondition(!heart.samePosition(as:moved))
                precondition(abs(heart.point.x-location.x) < 0.004 && abs(heart.point.y-location.y) < 0.004)
            }
        }
        for invalid in [rail(duplicate:true),rail(comment:false),rail(cover:true),
                        rail(square:true),rail(commentShift:-16),rail(shift:-190)] {
            precondition(ScreenSample.videoHeart(in:invalid) == nil)
        }
    }
    static func main() {
        checkRail()
        let time = Date()
        let home = media(0xff507040,toolbar:false)
        let transition = media(0xff762642,toolbar:true), opened = media(0xff243588,toolbar:true)
        for kind in [ScreenConfirmation.Kind.launch,.tap,.navigation,.scroll] {
            var page = ScreenConfirmation(before:home,kind:kind)
            precondition(!page.accepts(transition,at:time))
            precondition(page.accepts(opened,at:time+0.17))
            var video = ScreenConfirmation(before:transition,kind:kind)
            precondition(!video.accepts(opened,at:time))
            precondition(!video.accepts(media(0xff205628,toolbar:true),at:time+0.17))
        }
        for initial in [false,true] {
            let before = sample(initial,0xff303030)
            let first = sample(!initial,0xff208050), next = sample(!initial,0xff284ac2)
            var match = ScreenConfirmation(before:before,kind:.tap,tapTarget:location)
            precondition(!match.accepts(first,at:time))
            precondition(!match.accepts(first,at:time))
            precondition(match.accepts(next,at:time+0.2))
            var interrupted = ScreenConfirmation(before:before,kind:.tap,tapTarget:location)
            precondition(!interrupted.accepts(first,at:time))
            interrupted.captureInterrupted()
            precondition(!interrupted.accepts(next,at:time+0.2))
            var miss = ScreenConfirmation(before:before,kind:.tap,tapTarget:CGPoint(x:0.84,y:0.7))
            precondition(!miss.accepts(first,at:time))
            precondition(!miss.accepts(next,at:time+0.2))
            var stayed = ScreenConfirmation(before:before,kind:.tap,tapTarget:location)
            precondition(!stayed.accepts(sample(initial,0xff208050),at:time))
            precondition(!stayed.accepts(sample(initial,0xff284ac2),at:time+0.2))
            var swipe = ScreenConfirmation(before:before,kind:.scroll,tapTarget:location)
            precondition(!swipe.accepts(first,at:time))
            precondition(!swipe.accepts(next,at:time+0.2))
            let full = sample(initial,0xff303030,flood:true)
            precondition(sample(!initial,0xff208050,flood:true).iconChange(from:full,at:location) == nil)
        }
        print("Moving media with changed and unchanged controls, both color transitions, interruption and no-op cases passed")
    }
}
