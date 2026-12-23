// Modified by the SkyPhone CN project for the public 113 release.
import SwiftUI

/// Compact and full-size versions of the independent SkyPhone CN waveform.
struct SkydiveEmblem: View {
    let size: CGFloat
    var compact = false

    var body: some View {
        Image(compact ? "SkydiveIcon" : "SkydiveHero")
            .resizable()
            .frame(width:size,height:size)
            .scaleEffect(compact ? 1.185 : 1.235)
            .mask {
                ZStack {
                    Image("SkydiveMark").resizable()
                    Circle().frame(width:size*0.49,height:size*0.49)
                }.frame(width:size,height:size)
            }
            .accessibilityLabel("SkyPhone")
    }
}
