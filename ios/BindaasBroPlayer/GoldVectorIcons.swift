import SwiftUI

struct BindaasMonogramIcon: View {
    var size: CGFloat = 56

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height

            let outerRect = RoundedRectangle(cornerRadius: w * 0.24).path(in: CGRect(x: w * 0.06, y: h * 0.06, width: w * 0.88, height: h * 0.88))
            ctx.fill(
                outerRect,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xFFF4BD), Color(hex: 0xD9B23B), Color(hex: 0x8C640F)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: w, y: h)
                )
            )

            let innerRect = RoundedRectangle(cornerRadius: w * 0.21).path(in: CGRect(x: w * 0.095, y: h * 0.095, width: w * 0.81, height: h * 0.81))
            ctx.fill(
                innerRect,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x1A161F), Color(hex: 0x0A080C), Color(hex: 0x040306)]),
                    startPoint: CGPoint(x: w * 0.5, y: h * 0.08),
                    endPoint: CGPoint(x: w * 0.5, y: h * 0.92)
                )
            )

            var glassSweep = Path()
            glassSweep.move(to: CGPoint(x: w * 0.12, y: h * 0.28))
            glassSweep.addQuadCurve(to: CGPoint(x: w * 0.30, y: h * 0.11), control: CGPoint(x: w * 0.12, y: h * 0.11))
            glassSweep.addLine(to: CGPoint(x: w * 0.80, y: h * 0.11))
            glassSweep.addLine(to: CGPoint(x: w * 0.42, y: h * 0.50))
            glassSweep.addLine(to: CGPoint(x: w * 0.12, y: h * 0.56))
            glassSweep.closeSubpath()
            ctx.fill(
                glassSweep,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.22), Color(hex: 0xFFD878, alpha: 0.06), .clear]),
                    startPoint: CGPoint(x: w * 0.12, y: h * 0.10),
                    endPoint: CGPoint(x: w * 0.62, y: h * 0.54)
                )
            )

            var bPath = Path()
            bPath.move(to: CGPoint(x: w * 0.31, y: h * 0.25))
            bPath.addLine(to: CGPoint(x: w * 0.57, y: h * 0.25))
            bPath.addCurve(
                to: CGPoint(x: w * 0.61, y: h * 0.495),
                control1: CGPoint(x: w * 0.70, y: h * 0.25),
                control2: CGPoint(x: w * 0.74, y: h * 0.47)
            )
            bPath.addCurve(
                to: CGPoint(x: w * 0.55, y: h * 0.76),
                control1: CGPoint(x: w * 0.74, y: h * 0.52),
                control2: CGPoint(x: w * 0.72, y: h * 0.76)
            )
            bPath.addLine(to: CGPoint(x: w * 0.31, y: h * 0.76))
            bPath.closeSubpath()
            ctx.fill(
                bPath,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xFFF7CB), Color(hex: 0xFFD866), Color(hex: 0xD9AE32), Color(hex: 0x9E7312)]),
                    startPoint: CGPoint(x: w * 0.28, y: h * 0.22),
                    endPoint: CGPoint(x: w * 0.75, y: h * 0.78)
                )
            )

            var topCut = Path()
            topCut.move(to: CGPoint(x: w * 0.42, y: h * 0.335))
            topCut.addLine(to: CGPoint(x: w * 0.54, y: h * 0.335))
            topCut.addCurve(
                to: CGPoint(x: w * 0.54, y: h * 0.445),
                control1: CGPoint(x: w * 0.60, y: h * 0.335),
                control2: CGPoint(x: w * 0.60, y: h * 0.445)
            )
            topCut.addLine(to: CGPoint(x: w * 0.42, y: h * 0.445))
            topCut.closeSubpath()
            ctx.fill(topCut, with: .color(Color(hex: 0x0A080C)))

            var botCut = Path()
            botCut.move(to: CGPoint(x: w * 0.42, y: h * 0.54))
            botCut.addLine(to: CGPoint(x: w * 0.56, y: h * 0.54))
            botCut.addCurve(
                to: CGPoint(x: w * 0.56, y: h * 0.675),
                control1: CGPoint(x: w * 0.63, y: h * 0.54),
                control2: CGPoint(x: w * 0.63, y: h * 0.675)
            )
            botCut.addLine(to: CGPoint(x: w * 0.42, y: h * 0.675))
            botCut.closeSubpath()
            ctx.fill(botCut, with: .color(Color(hex: 0x0A080C)))
        }
        .frame(width: size, height: size)
    }
}

struct BindaasBrandLogo: View {
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            BindaasMonogramIcon(size: compact ? 30 : 52)
            VStack(alignment: .leading, spacing: 1) {
                Text("BINDAAS")
                    .font(.system(size: compact ? 14 : 26, weight: .heavy, design: .rounded))
                    .tracking(compact ? 1.4 : 2.2)
                    .foregroundStyle(GoldPalette.goldMetallic)
                if !compact {
                    Text("BRO PLAYER • GOLD")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .tracking(2.4)
                        .foregroundStyle(GoldPalette.goldMetallic)
                }
            }
        }
    }
}

struct GoldLiveTvIcon: View {
    var size: CGFloat = 72
    var body: some View {
        Image(systemName: "play.tv")
            .font(.system(size: size * 0.65, weight: .semibold))
            .foregroundStyle(GoldPalette.goldMetallic)
            .frame(width: size, height: size)
    }
}

struct GoldMoviesIcon: View {
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "play.circle")
            .font(.system(size: size * 0.72, weight: .semibold))
            .foregroundStyle(GoldPalette.goldMetallic)
            .frame(width: size, height: size)
    }
}

struct GoldSeriesIcon: View {
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "film.stack")
            .font(.system(size: size * 0.68, weight: .semibold))
            .foregroundStyle(GoldPalette.goldMetallic)
            .frame(width: size, height: size)
    }
}

struct GoldAccountIcon: View {
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "person.2")
            .font(.system(size: size * 0.68, weight: .semibold))
            .foregroundStyle(GoldPalette.goldMetallic)
            .frame(width: size, height: size)
    }
}

struct GoldChangePlaylistIcon: View {
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath.circle")
            .font(.system(size: size * 0.70, weight: .semibold))
            .foregroundStyle(GoldPalette.goldMetallic)
            .frame(width: size, height: size)
    }
}
