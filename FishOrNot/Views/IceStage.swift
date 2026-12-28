import SwiftUI

extension Species {
    /// Illustration used for the fish that swims. Species without their own drawing use the walleye.
    var iceSprite: (name: String, aspect: CGFloat) {
        switch self {
        case .pike: ("ice-pike", 1001 / 334)
        case .crappie: ("ice-crappie", 980 / 621)
        case .bluegill: ("ice-bluegill", 971 / 686)
        case .perch: ("ice-perch", 995 / 509)
        default: ("ice-walleye", 985 / 449)
        }
    }
}

/// The frozen lake behind the home and answer screens.
struct WinterBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            Image(geometry.size.width > geometry.size.height * 0.6 ? "winter-scene-wide" : "winter-scene")
                .resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}

/// The winter scene, tinted by the answer and dark enough to read on.
struct AnswerBackdrop: View {
    let tint: Color
    var body: some View {
        ZStack {
            WinterBackdrop()
            LinearGradient(colors: [tint, Palette.ink.opacity(0.62), Palette.ink.opacity(0.94)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.62)).ignoresSafeArea()
        }
    }
}

struct Snowfall: View {
    let time: Double
    var density = 70

    var body: some View {
        Canvas { context, size in
            func part(_ value: Double) -> Double { value - value.rounded(.down) }
            func scatter(_ n: Double, _ salt: Double) -> Double { part(sin(n * 12.9898 + salt) * 43758.5453) }
            for i in 0..<density {
                let n = Double(i), depth = scatter(n, 1), radius = 0.6 + depth * 1.6
                let y = part(scatter(n, 2) + time * (0.016 + depth * 0.036)) * (size.height + 12) - 6
                let x = part(scatter(n, 3) + time * 0.006 * depth + sin(time * 0.45 + n) * 0.012) * size.width
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.22 + depth * 0.5)))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Cracks that run out from the hole when it is pressed. Drawn from fixed numbers so they always look the same.
private struct Cracks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0..<9 {
            let n = Double(i), base = n / 9 * 2 * .pi + 0.35 * sin(n * 5.1), reach = 0.74 + 0.34 * abs(sin(n * 2.7))
            for step in 0...5 {
                let r = 0.46 + (reach - 0.46) * Double(step) / 5, angle = base + 0.10 * sin(n * 3.3 + Double(step) * 2.1)
                let point = CGPoint(x: rect.midX + cos(angle) * r * rect.width, y: rect.midY + sin(angle) * r * rect.height)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

/// The one big control: a hole in the ice with something moving underneath.
struct IceHoleButton: View {
    static let flatten: CGFloat = 0.74
    let width: CGFloat
    let phase: HomeTransitionPhase
    let running: Bool
    let action: () -> Void
    @State private var lastDrag = Date.distantPast

    var body: some View {
        // A swipe that starts on the hole is someone trying to scroll, not a question.
        Button { if Date().timeIntervalSince(lastDrag) > 0.3 { action() } } label: {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                hole(time)
            }
        }
        .buttonStyle(HolePress())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { _ in lastDrag = .now })
        .accessibilityLabel(Text("home.action"))
        .accessibilityHint(Text("Compares nearby lakes, drives and forecasts"))
        .accessibilityIdentifier("fishButton")
    }

    private func hole(_ time: Double) -> some View {
        let height = width * Self.flatten, water = CGSize(width: width * 0.88, height: height * 0.88)
        // One slow pass every 14 seconds, in alternating directions.
        let lap = (time / 14).truncatingRemainder(dividingBy: 2), forward = lap < 1, progress = forward ? lap : lap - 1
        return ZStack {
            Cracks().trim(from: 0, to: phase == .idle ? 0 : 1)
                .stroke(.white.opacity(0.8), style: .init(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: width, height: height)
            ZStack {
                HoleWater(time: time, ripple: phase == .idle ? 0 : 0.35)
                SwimmingFish(species: .walleye, width: width * 0.52, time: time * 0.6, power: 0.09)
                    .brightness(-0.12).saturation(0.7).opacity(0.62)
                    .scaleEffect(x: forward ? 1 : -1)
                    .offset(x: (progress * 2 - 1) * width * 0.86 * (forward ? 1 : -1), y: height * (0.20 + 0.03 * sin(time * 0.8)))
            }
            .frame(width: water.width, height: water.height)
            .clipShape(Ellipse())
            Image("ice-rim").resizable().frame(width: width, height: height)
            VStack(spacing: 5) {
                Text("home.action").font(.system(size: width * 0.098, weight: .black, design: .rounded))
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .shadow(color: .black.opacity(0.7), radius: 6)
                Text("Tap the hole").font(.system(size: max(12, width * 0.04), weight: .semibold)).foregroundStyle(Palette.ice)
            }
            .foregroundStyle(.white).frame(width: water.width * 0.86).offset(y: -height * 0.10)
            .opacity(phase == .idle ? 1 : 0)
        }
        .frame(width: width, height: height)
        .contentShape(Ellipse())
    }

    private struct HolePress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.965 : 1)
                .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { if configuration.isPressed { Haptics.shared.play(.press) } }
        }
    }
}

// MARK: - Under the ice

/// Every moving part of the reveal, so one animation carries them together.
private struct RevealPose: VectorArithmetic {
    enum Part: Int, CaseIterable { case fishX, fishY, angle, flip, power, scale, lureX, lureY, hooked, open, warmth, frost, flash, shake }
    private var values: [Double]
    init(_ parts: [Part: Double] = [:]) { values = Part.allCases.map { parts[$0] ?? 0 } }
    subscript(_ part: Part) -> Double { get { values[part.rawValue] } set { values[part.rawValue] = newValue } }

    static let zero = Self()
    static func + (a: Self, b: Self) -> Self { var c = a; for i in c.values.indices { c.values[i] += b.values[i] }; return c }
    static func - (a: Self, b: Self) -> Self { var c = a; for i in c.values.indices { c.values[i] -= b.values[i] }; return c }
    mutating func scale(by rhs: Double) { for i in values.indices { values[i] *= rhs } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    /// Positions are fractions of the view; `reach` is half the fish's length in the same units.
    static func at(_ phase: HomeTransitionPhase, reach: Double) -> Self {
        var pose = Self([.fishX: -0.2 - reach, .fishY: 0.54, .power: 0.10, .scale: 1, .lureX: 0.5, .lureY: 0.49, .open: 1])
        switch phase {
        case .idle, .pressed: pose[.lureY] = -0.12
        case .dive: pose[.lureY] = 0.10
        case .lineDown: break
        case .approach:
            pose[.fishX] = 0.47 - reach; pose[.fishY] = 0.51; pose[.power] = 0.16
        case .strike:
            pose[.fishX] = 0.55; pose[.fishY] = 0.50; pose[.angle] = -16; pose[.power] = 0.24; pose[.hooked] = 1; pose[.shake] = 1; pose[.warmth] = 0.25; pose[.scale] = 1.08
        case .haul:
            pose[.fishX] = 0.53; pose[.fishY] = 0.02; pose[.angle] = -68; pose[.power] = 0.22; pose[.hooked] = 1; pose[.warmth] = 1; pose[.flash] = 1; pose[.scale] = 1.15
        case .inspect:
            pose[.fishX] = 0.42 - reach; pose[.fishY] = 0.53; pose[.angle] = -5; pose[.power] = 0.07
        case .turnAway:
            pose[.fishX] = 0.36 - reach * 0.8; pose[.fishY] = 0.55; pose[.flip] = 1; pose[.power] = 0.14
        case .refreeze:
            pose[.fishX] = -0.3 - reach; pose[.fishY] = 0.63; pose[.flip] = 1; pose[.power] = 0.2; pose[.open] = 0; pose[.frost] = 1
        }
        return pose
    }
}

struct UnderIceView: View {
    let phase: HomeTransitionPhase
    let species: Species
    let still: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, fish = min(size.width * 0.66, size.height * 0.26 * species.iceSprite.aspect, 460)
            TimelineView(.animation(paused: still)) { timeline in
                Stage(pose: .at(phase, reach: fish / 2 / size.width), species: species, size: size, fish: fish, still: still,
                      time: still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }

    private struct Stage: View, Animatable {
        var pose: RevealPose
        let species: Species
        let size: CGSize
        let fish: CGFloat
        let still: Bool
        let time: Double
        var animatableData: RevealPose { get { pose } set { pose = newValue } }

        var body: some View {
            let shake = CGSize(width: sin(time * 61) * 5 * pose[.shake], height: cos(time * 53) * 4 * pose[.shake])
            let center = CGPoint(x: pose[.fishX] * size.width + shake.width, y: pose[.fishY] * size.height + shake.height + sin(time * 1.7) * 4)
            let facing = cos(pose[.flip] * .pi), angle = pose[.angle] * .pi / 180
            let reach = fish * 0.47 * pose[.scale] * facing
            let mouth = CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
            // The lure hangs from the hole and jigs a little; once taken, it stays in the fish's mouth.
            let jig = still ? 0 : sin(time * 2.3) * 5 + max(0, sin(time * 1.15)) * 9
            let rest = CGPoint(x: pose[.lureX] * size.width + sin(time * 1.1) * 3, y: pose[.lureY] * size.height - jig)
            let hook = pose[.hooked], lure = CGPoint(x: rest.x + (mouth.x - rest.x) * hook, y: rest.y + (mouth.y - rest.y) * hook)
            let lureHeight = min(96, size.height * 0.14)
            ZStack {
                UnderIceBackground(size: size, time: time, warmth: pose[.warmth], open: pose[.open])
                if !still { distantFish }
                bubbles(from: mouth, strength: pose[.shake])
                Path { path in
                    path.move(to: CGPoint(x: size.width / 2, y: 0)); path.addLine(to: CGPoint(x: lure.x, y: lure.y - (1 - hook) * lureHeight * 0.46))
                }
                .stroke(.white.opacity(0.65 * (1 - pose[.frost])), lineWidth: 1)
                Image("ice-spoon").resizable().scaledToFit().frame(height: lureHeight)
                    .rotationEffect(.degrees(still ? 0 : sin(time * 1.9) * 7 + hook * -34), anchor: .top)
                    .position(lure)
                SwimmingFish(species: species, width: fish, time: time, power: pose[.power])
                    .scaleEffect(x: facing * pose[.scale], y: pose[.scale])
                    .rotationEffect(.degrees(pose[.angle]))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 16)
                    .position(center)
                if pose[.frost] > 0 {
                    FrostOverlay(amount: pose[.frost])
                }
                RevealCover.fish.opacity(max(0, pose[.flash] * 1.6 - 0.6))
            }
        }

        /// Faint shapes in the distance, so waiting for forecasts still looks alive.
        private var distantFish: some View {
            ForEach(0..<3) { i in
                let n = Double(i), lap = (time * (0.045 + n * 0.012) + n * 0.37).truncatingRemainder(dividingBy: 1), left = i == 1
                SwimmingFish(species: [.perch, .crappie, .pike][i], width: fish * (0.20 + n * 0.05), time: time + n * 3, power: 0.12)
                    .scaleEffect(x: left ? -1 : 1).brightness(-0.35).saturation(0.2).opacity(0.34 * (1 - pose[.warmth])).blur(radius: 1.6)
                    .position(x: (left ? 1.2 - lap * 1.4 : lap * 1.4 - 0.2) * size.width, y: (0.62 + n * 0.10 + 0.012 * sin(time * 0.6 + n)) * size.height)
            }
        }

        private func bubbles(from mouth: CGPoint, strength: Double) -> some View {
            Canvas { context, size in
                for i in 0..<18 {
                    let n = Double(i), life = (time * (0.10 + 0.05 * sin(n)) + n * 0.618).truncatingRemainder(dividingBy: 1), radius = 1 + 2.4 * abs(sin(n * 1.7))
                    let x = (0.5 + 0.42 * sin(n * 12.9)) * size.width + sin(time * 1.4 + n) * 5, y = (1 - life) * size.height
                    context.stroke(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.22 * sin(life * .pi))), lineWidth: 0.8)
                }
                guard strength > 0.02 else { return }
                for i in 0..<26 {
                    let n = Double(i), a = n * 2.39996, r = (18 + 74 * (n * 0.618).truncatingRemainder(dividingBy: 1)) * strength, radius = 1.5 + 3 * abs(sin(n))
                    context.fill(Path(ellipseIn: CGRect(x: mouth.x + cos(a) * r, y: mouth.y + sin(a) * r - 20 * strength, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.5 * strength)))
                }
            }
        }
    }
}

/// The last picture of the reveal and the first picture of the answer, so the two screens meet without a cut.
enum RevealCover {
    static let fish = LinearGradient(colors: [Color(red: 1, green: 0.90, blue: 0.70), Color(red: 0.98, green: 0.62, blue: 0.32)], startPoint: .top, endPoint: .bottom)
    static let escape = Color(red: 0.42, green: 0.61, blue: 0.72)
}

struct RevealArrival: ViewModifier {
    let fish: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var done = false
    private static let seconds = 0.45

    func body(content: Content) -> some View {
        content.overlay {
            if !done && !reduceMotion {
                // Driven by the clock: a page with nothing moving on it holds back an ordinary fade until the push is over.
                TimelineView(.animation) { timeline in
                    let progress = min(1, max(0, timeline.date.timeIntervalSince(start ?? timeline.date) / Self.seconds))
                    Group { if fish { RevealCover.fish } else { FrostOverlay(amount: 1) } }
                        .opacity(pow(1 - progress, 2))
                }
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .task {
            guard start == nil else { return }
            start = .now
            try? await Task.sleep(for: .seconds(Self.seconds))
            done = true
        }
    }
}
