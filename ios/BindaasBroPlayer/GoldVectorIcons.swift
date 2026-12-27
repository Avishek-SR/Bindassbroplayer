import SwiftUI

private func goldShading(tint: Color?) -> GraphicsContext.Shading {
    if let tint = tint {
        return .color(tint)
    }
    return .linearGradient(
        Gradient(colors: [GoldPalette.goldBright, GoldPalette.goldHighlight, GoldPalette.goldPrimary, GoldPalette.goldRich, GoldPalette.goldBright]),
        startPoint: .zero,
        endPoint: CGPoint(x: 100, y: 100)
    )
}

private func goldBrush(tint: Color?, size: CGSize) -> GraphicsContext.Shading {
    if let tint = tint {
        return .color(tint)
    }
    return .linearGradient(
        Gradient(colors: [GoldPalette.goldBright, GoldPalette.goldHighlight, GoldPalette.goldPrimary, GoldPalette.goldRich, GoldPalette.goldBright]),
        startPoint: .zero,
        endPoint: CGPoint(x: size.width, y: size.height)
    )
}

struct BindaasMonogramIcon: View {
    var size: CGFloat = 56

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height

            let outerRect = RoundedRectangle(cornerRadius: w * 0.24)
                .path(in: CGRect(x: w * 0.06, y: h * 0.06, width: w * 0.88, height: h * 0.88))
            ctx.fill(
                outerRect,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xFFF4BD), Color(hex: 0xD9B23B), Color(hex: 0x8C640F)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: w, y: h)
                )
            )

            let innerRect = RoundedRectangle(cornerRadius: w * 0.21)
                .path(in: CGRect(x: w * 0.095, y: h * 0.095, width: w * 0.81, height: h * 0.81))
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

            let bevelRect = RoundedRectangle(cornerRadius: w * 0.19)
                .path(in: CGRect(x: w * 0.115, y: h * 0.115, width: w * 0.77, height: h * 0.77))
            ctx.stroke(
                bevelRect,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0xFFF4CC, alpha: 0.40), Color(hex: 0xD4AF37, alpha: 0.13), Color.black.opacity(0.07)]),
                    startPoint: CGPoint(x: w * 0.10, y: h * 0.10),
                    endPoint: CGPoint(x: w * 0.90, y: h * 0.90)
                ),
                lineWidth: w * 0.025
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
            VStack(alignment: .leading, spacing: 0) {
                Text("BINDAAS")
                    .font(.system(size: compact ? 15 : 27, weight: .heavy))
                    .tracking(compact ? 1.5 : 2.2)
                    .foregroundStyle(GoldPalette.goldMetallic)
                if !compact {
                    Text("BRO PLAYER • GOLD")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(2.6)
                        .foregroundStyle(GoldPalette.goldMetallic)
                }
            }
        }
    }
}

/// Exact port of Android GoldLiveTvIcon
struct GoldLiveTvIcon: View {
    var size: CGFloat = 72
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let sw = w * 0.065
            let brush = goldBrush(tint: tint, size: sz)
            let style = StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round)

            var a1 = Path()
            a1.move(to: CGPoint(x: w * 0.34, y: h * 0.16))
            a1.addLine(to: CGPoint(x: w * 0.50, y: h * 0.29))
            ctx.stroke(a1, with: brush, style: style)

            var a2 = Path()
            a2.move(to: CGPoint(x: w * 0.66, y: h * 0.16))
            a2.addLine(to: CGPoint(x: w * 0.50, y: h * 0.29))
            ctx.stroke(a2, with: brush, style: style)

            let screen = RoundedRectangle(cornerRadius: w * 0.10)
                .path(in: CGRect(x: w * 0.14, y: h * 0.30, width: w * 0.72, height: h * 0.52))
            ctx.stroke(screen, with: brush, style: style)

            var stand = Path()
            stand.move(to: CGPoint(x: w * 0.32, y: h * 0.87))
            stand.addLine(to: CGPoint(x: w * 0.68, y: h * 0.87))
            ctx.stroke(stand, with: brush, style: style)

            var play = Path()
            play.move(to: CGPoint(x: w * 0.43, y: h * 0.46))
            play.addLine(to: CGPoint(x: w * 0.63, y: h * 0.56))
            play.addLine(to: CGPoint(x: w * 0.43, y: h * 0.66))
            play.closeSubpath()
            ctx.fill(play, with: brush)
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldMoviesIcon
struct GoldMoviesIcon: View {
    var size: CGFloat = 44
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let sw = w * 0.075
            let brush = goldBrush(tint: tint, size: sz)

            var arc = Path()
            arc.addArc(
                center: CGPoint(x: w * 0.50, y: h * 0.50),
                radius: w * 0.36,
                startAngle: .degrees(-55),
                endAngle: .degrees(260),
                clockwise: false
            )
            ctx.stroke(arc, with: brush, style: StrokeStyle(lineWidth: sw, lineCap: .round))

            var play = Path()
            play.move(to: CGPoint(x: w * 0.42, y: h * 0.36))
            play.addLine(to: CGPoint(x: w * 0.67, y: h * 0.50))
            play.addLine(to: CGPoint(x: w * 0.42, y: h * 0.64))
            play.closeSubpath()
            ctx.stroke(play, with: brush, style: StrokeStyle(lineWidth: sw * 0.85, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldSeriesIcon
struct GoldSeriesIcon: View {
    var size: CGFloat = 44
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let sw = w * 0.068
            let brush = goldBrush(tint: tint, size: sz)
            let style = StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round)

            let box = RoundedRectangle(cornerRadius: w * 0.06)
                .path(in: CGRect(x: w * 0.16, y: h * 0.42, width: w * 0.68, height: h * 0.42))
            ctx.stroke(box, with: brush, style: style)

            var clap = Path()
            clap.move(to: CGPoint(x: w * 0.15, y: h * 0.34))
            clap.addLine(to: CGPoint(x: w * 0.80, y: h * 0.18))
            clap.addLine(to: CGPoint(x: w * 0.83, y: h * 0.30))
            clap.addLine(to: CGPoint(x: w * 0.18, y: h * 0.44))
            clap.closeSubpath()
            ctx.stroke(clap, with: brush, style: style)

            for (x1, y1, x2, y2) in [(0.32, 0.30, 0.38, 0.40), (0.52, 0.25, 0.58, 0.35), (0.70, 0.21, 0.75, 0.31)] {
                var stripe = Path()
                stripe.move(to: CGPoint(x: w * x1, y: h * y1))
                stripe.addLine(to: CGPoint(x: w * x2, y: h * y2))
                ctx.stroke(stripe, with: brush, style: style)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldAccountIcon
struct GoldAccountIcon: View {
    var size: CGFloat = 44
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let sw = w * 0.068
            let brush = goldBrush(tint: tint, size: sz)
            let style = StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round)

            let head1 = Path(ellipseIn: CGRect(x: w * 0.29, y: h * 0.20, width: w * 0.28, height: h * 0.28))
            ctx.stroke(head1, with: brush, style: style)

            var body1 = Path()
            body1.move(to: CGPoint(x: w * 0.18, y: h * 0.80))
            body1.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.80), control: CGPoint(x: w * 0.43, y: h * 0.52))
            ctx.stroke(body1, with: brush, style: style)

            let head2 = Path(ellipseIn: CGRect(x: w * 0.57, y: h * 0.27, width: w * 0.22, height: h * 0.22))
            ctx.stroke(head2, with: brush, style: style)

            var body2 = Path()
            body2.move(to: CGPoint(x: w * 0.64, y: h * 0.60))
            body2.addQuadCurve(to: CGPoint(x: w * 0.84, y: h * 0.78), control: CGPoint(x: w * 0.78, y: h * 0.62))
            ctx.stroke(body2, with: brush, style: style)
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldChangePlaylistIcon
struct GoldChangePlaylistIcon: View {
    var size: CGFloat = 44
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let sw = w * 0.068
            let brush = goldBrush(tint: tint, size: sz)
            let style = StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round)

            let h1 = Path(ellipseIn: CGRect(x: w * 0.58, y: h * 0.17, width: w * 0.20, height: h * 0.20))
            ctx.stroke(h1, with: brush, style: style)
            var a1 = Path()
            a1.addArc(center: CGPoint(x: w * 0.68, y: h * 0.49), radius: w * 0.14, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
            ctx.stroke(a1, with: brush, style: style)

            let h2 = Path(ellipseIn: CGRect(x: w * 0.22, y: h * 0.52, width: w * 0.20, height: h * 0.20))
            ctx.stroke(h2, with: brush, style: style)
            var a2 = Path()
            a2.addArc(center: CGPoint(x: w * 0.32, y: h * 0.84), radius: w * 0.14, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
            ctx.stroke(a2, with: brush, style: style)

            var sw1 = Path()
            sw1.addArc(center: CGPoint(x: w * 0.38, y: h * 0.36), radius: w * 0.16, startAngle: .degrees(185), endAngle: .degrees(260), clockwise: false)
            ctx.stroke(sw1, with: brush, style: style)

            var sw2 = Path()
            sw2.addArc(center: CGPoint(x: w * 0.64, y: h * 0.68), radius: w * 0.16, startAngle: .degrees(5), endAngle: .degrees(80), clockwise: false)
            ctx.stroke(sw2, with: brush, style: style)
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldSettingsIcon
struct GoldSettingsIcon: View {
    var size: CGFloat = 26
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let cx = w / 2, cy = h / 2
            let brush = goldBrush(tint: tint, size: sz)

            let ring = Path(ellipseIn: CGRect(x: cx - w * 0.20, y: cy - h * 0.20, width: w * 0.40, height: h * 0.40))
            ctx.stroke(ring, with: brush, style: StrokeStyle(lineWidth: w * 0.09, lineCap: .round))

            for i in 0..<8 {
                let rad = Double(i * 45) * .pi / 180.0
                var tooth = Path()
                tooth.move(to: CGPoint(x: cx + w * 0.29 * cos(rad), y: cy + h * 0.29 * sin(rad)))
                tooth.addLine(to: CGPoint(x: cx + w * 0.42 * cos(rad), y: cy + h * 0.42 * sin(rad)))
                ctx.stroke(tooth, with: brush, style: StrokeStyle(lineWidth: w * 0.12, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldReloadIcon
struct GoldReloadIcon: View {
    var size: CGFloat = 26
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let brush = goldBrush(tint: tint, size: sz)

            var arc = Path()
            arc.addArc(center: CGPoint(x: w * 0.50, y: h * 0.50), radius: w * 0.34, startAngle: .degrees(35), endAngle: .degrees(325), clockwise: false)
            ctx.stroke(arc, with: brush, style: StrokeStyle(lineWidth: w * 0.095, lineCap: .round))

            var arrow = Path()
            arrow.move(to: CGPoint(x: w * 0.64, y: h * 0.16))
            arrow.addLine(to: CGPoint(x: w * 0.84, y: h * 0.24))
            arrow.addLine(to: CGPoint(x: w * 0.70, y: h * 0.39))
            arrow.closeSubpath()
            ctx.fill(arrow, with: brush)
        }
        .frame(width: size, height: size)
    }
}

/// Exact port of Android GoldExitIcon
struct GoldExitIcon: View {
    var size: CGFloat = 26
    var tint: Color? = nil

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            let brush = goldBrush(tint: tint, size: sz)
            let style = StrokeStyle(lineWidth: w * 0.09, lineCap: .round, lineJoin: .round)

            var door = Path()
            door.move(to: CGPoint(x: w * 0.54, y: h * 0.18))
            door.addLine(to: CGPoint(x: w * 0.20, y: h * 0.18))
            door.addLine(to: CGPoint(x: w * 0.20, y: h * 0.82))
            door.addLine(to: CGPoint(x: w * 0.54, y: h * 0.82))
            ctx.stroke(door, with: brush, style: style)

            var arrow = Path()
            arrow.move(to: CGPoint(x: w * 0.42, y: h * 0.50))
            arrow.addLine(to: CGPoint(x: w * 0.82, y: h * 0.50))
            arrow.move(to: CGPoint(x: w * 0.68, y: h * 0.36))
            arrow.addLine(to: CGPoint(x: w * 0.82, y: h * 0.50))
            arrow.addLine(to: CGPoint(x: w * 0.68, y: h * 0.64))
            ctx.stroke(arrow, with: brush, style: style)
        }
        .frame(width: size, height: size)
    }
}
