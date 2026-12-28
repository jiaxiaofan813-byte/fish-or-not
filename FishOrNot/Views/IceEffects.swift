import SwiftUI

private func part(_ value: Double) -> Double { value - value.rounded(.down) }
private func blend(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> Color {
    Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
}

/// A fish that swims: the tail beats, the head stays on course. The picture is drawn as thin upright slices, each shifted along a wave.
struct SwimmingFish: View {
    let species: Species
    let width: CGFloat
    let time: Double
    var power = 0.10

    var body: some View {
        let sprite = species.iceSprite, height = width / sprite.aspect, margin = height * 0.2
        Canvas { context, _ in
            let image = context.resolve(Image(sprite.name)), slices = 36, beat = time * 9
            // Bending toward and away from the viewer makes the tail look shorter and longer.
            func place(_ u: Double) -> Double {
                let reach = max(0, (0.62 - u) / 0.62)
                return u < 0.62 ? 0.62 - (0.62 - u) * (1 - power * reach * (0.5 + 0.5 * sin(beat)) * 0.9) : u
            }
            for i in 0..<slices {
                let u0 = Double(i) / Double(slices), u1 = Double(i + 1) / Double(slices)
                let x0 = place(u0) * width, x1 = place(u1) * width, reach = max(0, (0.62 - u0) / 0.62)
                let y = margin + sin(beat - reach * 2.4) * power * 1.1 * reach * reach * height * 0.5
                let stretch = (x1 - x0) / (width / Double(slices))
                var slice = context
                slice.clip(to: Path(CGRect(x: x0 - 0.35, y: 0, width: x1 - x0 + 0.7, height: height + margin * 2)))
                slice.draw(image, in: CGRect(x: x0 - u0 * width * stretch, y: y, width: width * stretch, height: height))
            }
        }
        .frame(width: width, height: height + margin * 2).padding(.vertical, -margin)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Dark water with slow light in it. `ripple` runs from 0 to 1 after a press.
struct HoleWater: View {
    let time: Double
    var ripple = 0.0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.19, blue: 0.31), Color(red: 0.012, green: 0.05, blue: 0.11)], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                for i in 0..<5 {
                    let n = Double(i), w = size.width * (0.5 + 0.12 * sin(n * 2)), h = size.height * 0.16
                    let x = size.width * (0.5 + 0.34 * sin(time * 0.11 + n * 1.9)), y = size.height * (0.2 + 0.15 * n + 0.03 * sin(time * 0.3 + n))
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: h * 0.55))
                        layer.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)), with: .color(Color(red: 0.25, green: 0.55, blue: 0.70).opacity(0.16)))
                    }
                }
                guard ripple > 0 else { return }
                for lag in [0.0, 0.22] {
                    let r = max(0, ripple - lag) * 1.3
                    context.stroke(Path(ellipseIn: CGRect(x: size.width * (0.5 - r / 2), y: size.height * (0.5 - r / 2), width: size.width * r, height: size.height * r)),
                                   with: .color(.white.opacity(0.5 * (1 - ripple))), lineWidth: 2)
                }
            }
        }
    }
}

/// The view under the ice: a lit hole overhead, light falling through it, dark water below. `warmth` turns it to sunrise.
struct UnderIceBackground: View {
    let size: CGSize
    let time: Double
    let warmth: Double
    let open: Double

    var body: some View {
        let light = blend((0.55, 0.85, 0.95), (1.0, 0.80, 0.50), warmth)
        ZStack(alignment: .top) {
            LinearGradient(stops: [
                .init(color: blend((0.09, 0.32, 0.45), (0.98, 0.62, 0.32), warmth), location: 0),
                .init(color: blend((0.03, 0.15, 0.27), (0.74, 0.32, 0.22), warmth), location: 0.42),
                .init(color: blend((0.008, 0.035, 0.085), (0.18, 0.09, 0.17), warmth), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                let mid = size.width / 2, mouth = min(size.width * 0.17, 120)
                // Shafts widen with depth and drift slowly against each other.
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 16)); layer.blendMode = .plusLighter
                    for i in 0..<5 {
                        let n = Double(i) - 2, sway = sin(time * 0.35 + n * 1.7) * 0.05, foot = size.height * (0.72 + 0.08 * sin(n * 3))
                        var beam = Path()
                        beam.move(to: CGPoint(x: mid + (n * 0.34 - 0.24) * mouth, y: 0)); beam.addLine(to: CGPoint(x: mid + (n * 0.34 + 0.24) * mouth, y: 0))
                        beam.addLine(to: CGPoint(x: mid + (n * 0.17 + 0.085 + sway) * size.width, y: foot)); beam.addLine(to: CGPoint(x: mid + (n * 0.17 - 0.085 + sway) * size.width, y: foot))
                        beam.closeSubpath()
                        let strength = (0.17 + 0.07 * sin(time * 0.5 + n * 2.1)) * (0.12 + 0.88 * open)
                        layer.fill(beam, with: .linearGradient(.init(colors: [light.opacity(strength), light.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: foot)))
                    }
                }
                // The rough underside of the ice, brighter where it is thin around the hole.
                var under = Path(); under.move(to: .zero)
                let depth = max(34, size.height * 0.062)
                for i in 0...48 {
                    let t = Double(i) / 48
                    under.addLine(to: CGPoint(x: t * size.width, y: depth * (0.86 + 0.13 * sin(t * 31) + 0.09 * sin(t * 67 + 1))))
                }
                under.addLine(to: CGPoint(x: size.width, y: 0)); under.closeSubpath()
                let ice = blend((0.42, 0.67, 0.79), (1.0, 0.82, 0.62), warmth)
                context.fill(under, with: .linearGradient(.init(colors: [ice.opacity(0.95), ice.opacity(0.42)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)))
                var vein = context; vein.clip(to: under)
                for i in 0..<22 {
                    let n = Double(i), x = part(n * 0.618) * size.width
                    vein.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x + 16 * sin(n * 2), y: depth * 0.6)); $0.addLine(to: CGPoint(x: x + 26 * sin(n * 3.1), y: depth)) }, with: .color(.white.opacity(0.28)), lineWidth: 0.8)
                }
                let opening = CGRect(x: mid - mouth * open, y: -depth, width: mouth * 2 * open, height: depth * 2.1)
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: 18)); glow.fill(Path(ellipseIn: opening.insetBy(dx: -12, dy: -10)), with: .color(light.opacity(0.6 * open)))
                }
                context.fill(Path(ellipseIn: opening), with: .color(blend((0.88, 0.97, 1.0), (1.0, 0.95, 0.82), warmth)))
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Frost growing in from the edges until it covers the view. `amount` runs from 0 to 1.
struct FrostOverlay: View {
    let amount: Double

    var body: some View {
        Canvas { context, size in
            let mid = CGPoint(x: size.width / 2, y: size.height / 2), corner = hypot(mid.x, mid.y), clear = corner * (1 - amount * 1.12)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(.init(stops: [
                .init(color: RevealCover.escape.opacity(clear > 0 ? 0 : min(1, -clear / corner * 9)), location: 0),
                .init(color: RevealCover.escape.opacity(min(1, amount * 1.4)), location: 1)
            ]), center: mid, startRadius: max(0, clear), endRadius: max(1, clear + corner * 0.42)))
            // Fern-shaped crystals grow in from the edges and stay on the pane; the answer opens under the same frost and melts it.
            let fade = 1 - 0.35 * max(0, (amount - 0.88) / 0.12), perimeter = 2 * (size.width + size.height), count = Int(perimeter / 26)
            // Four strokes in all: one per crystal is slow enough to hold up the answer.
            var shades = [Path](repeating: Path(), count: 4)
            for i in 0..<count {
                let n = Double(i), along = part(n / Double(count) + 0.006 * sin(n * 9.1)) * perimeter, root: CGPoint, inward: Double
                switch along {
                case ..<size.width: root = CGPoint(x: along, y: 0); inward = .pi / 2
                case ..<(size.width + size.height): root = CGPoint(x: size.width, y: along - size.width); inward = .pi
                case ..<(size.width * 2 + size.height): root = CGPoint(x: size.width * 2 + size.height - along, y: size.height); inward = -.pi / 2
                default: root = CGPoint(x: 0, y: perimeter - along); inward = 0
                }
                let length = corner * (0.16 + 0.42 * abs(sin(n * 2.3))) * min(1, amount * 1.35), lean = 0.55 * sin(n * 4.7), segments = 9
                let shade = i % shades.count
                var point = root, heading = inward + lean
                shades[shade].move(to: root)
                for s in 1...segments {
                    heading -= lean * 0.13
                    point = CGPoint(x: point.x + cos(heading) * length / Double(segments), y: point.y + sin(heading) * length / Double(segments))
                    shades[shade].addLine(to: point)
                    let twig = length * 0.20 * (1 - Double(s) / Double(segments + 1))
                    for side in [-0.85, 0.85] { shades[shade].addLine(to: CGPoint(x: point.x + cos(heading + side) * twig, y: point.y + sin(heading + side) * twig)); shades[shade].move(to: point) }
                }
            }
            for (i, crystals) in shades.enumerated() { context.stroke(crystals, with: .color(.white.opacity((0.30 + 0.10 * Double(i)) * fade)), lineWidth: 1) }
        }
    }
}
