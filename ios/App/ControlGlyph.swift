import SwiftUI
import UIKit

/// The driving surface, indicators and button library all use the same artwork.
struct ControlGlyph: View {
    let key: ActionKey
    var size: CGFloat = 21

    // Apple has renamed several vehicle symbols. Keep the most important ones
    // as scalable paths, and resolve every other symbol against the installed OS.
    private static let names = Dictionary(uniqueKeysWithValues:ActionKey.allCases.map { key -> (ActionKey,String) in
        let fallback: String
        switch key {
        case .engineBrake: fallback = "gearshape.fill"
        case .beacon: fallback = "lightbulb.fill"
        case .mirrors: fallback = "rectangle.split.2x1.fill"
        case .sideShortcut: fallback = "square.grid.2x2.fill"
        case .park: fallback = "p.circle"
        case .airHorn, .horn: fallback = "speaker.wave.3.fill"
        default: fallback = "circle.grid.2x2.fill"
        }
        let name = [key.symbol,fallback,"circle.fill"].first { UIImage(systemName:$0) != nil }
        return (key,name ?? "circle.fill")
    })
    var body: some View {
        Group {
            switch key {
            case .high,.lights,.wiper,.wiperDown:
                VehicleMark(key:key)
                    .stroke(style:StrokeStyle(lineWidth:max(1.35,size*0.088),lineCap:.round,lineJoin:.round))
                    .aspectRatio(1,contentMode:.fit)
            default:
                Image(systemName:Self.names[key] ?? "circle.fill")
                    .resizable().scaledToFit().fontWeight(.semibold)
            }
        }
        .frame(width:size,height:size)
        .accessibilityHidden(true)
    }
}

private struct VehicleMark: Shape {
    let key:ActionKey
    func path(in rect:CGRect) -> Path {
        var path=Path()
        func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {
            CGPoint(x:rect.minX+x*rect.width/24,y:rect.minY+y*rect.height/24)
        }
        if key == .lights || key == .high {
            path.move(to:point(12,4))
            path.addCurve(to:point(12,20),control1:point(26,4),control2:point(26,20))
            path.addQuadCurve(to:point(12,4),control:point(9,12))
            path.closeSubpath()
            for y:CGFloat in [6,10,14,18] {
                path.move(to:point(1.5,y+(key == .lights ? 2.8 : 0)))
                path.addLine(to:point(7.4,y))
            }
        } else {
            path.move(to:point(2,6))
            path.addQuadCurve(to:point(22,6),control:point(12,0.7))
            path.addLine(to:point(18.8,17.5))
            path.addQuadCurve(to:point(5.2,17.5),control:point(12,15))
            path.closeSubpath()
            path.move(to:point(12,21));path.addLine(to:point(16.3,8))
            path.move(to:point(11.7,6.7));path.addLine(to:point(19.5,9.2))
            if key == .wiperDown {
                path.move(to:point(2,21));path.addLine(to:point(8,21))
            }
        }
        return path
    }
}
