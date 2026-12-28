import SwiftUI

/// Turns a tape measurement into what DNR minimums say about it. The estimate shows as a faint band until the first measurement replaces it.
struct IceCheckView: View {
    let store: AppStore
    let water: WaterRecord?
    var estimate: IceEstimate? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inches: Double?
    @State private var kind: IceKind = .clear
    @State private var saved = false

    private var reading: IceReading? {
        inches.map { IceReading(waterID: water?.id, waterName: water?.name ?? "", inches: $0, kind: kind) }
    }
    private var color: Color {
        switch reading?.verdict { case nil: Palette.ice; case .stayOff: Palette.danger; case .keepMoving: Palette.ember; case .setUp: Palette.ice }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    let layout = geometry.size.width >= 700 ? AnyLayout(HStackLayout(alignment: .top, spacing: 22)) : AnyLayout(VStackLayout(spacing: 18))
                    layout {
                        VStack(spacing: 14) {
                            verdict
                            section.frame(height: max(230, geometry.size.height * (geometry.size.width >= 700 ? 0.56 : 0.38)))
                            kindPicker
                        }
                        VStack(spacing: 18) {
                            loads
                            if water != nil { saveButton }
                            advice
                            history
                        }
                    }
                    .padding(20).frame(maxWidth: 980).frame(maxWidth: .infinity)
                }
            }
            .background(Palette.ink)
            .navigationTitle(water?.name ?? L10n.text("Ice check")).navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("doneIceCheck") } }
            .onAppear {
                if inches == nil, let water, let today = store.todaysReading(for: water.id) { inches = today.inches; kind = today.kind; saved = true }
            }
        }
    }

    // MARK: Verdict

    private var verdict: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .black)).foregroundStyle(color)
                .minimumScaleFactor(0.6).lineLimit(1).contentTransition(.opacity).accessibilityIdentifier("iceVerdict")
            Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 40, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: reading?.verdict)
    }
    private var title: LocalizedStringKey {
        switch reading?.verdict { case nil: "What does the tape say?"; case .stayOff: "STAY OFF."; case .keepMoving: "WALK, DON'T SIT."; case .setUp: "MEETS THE MINIMUM." }
    }
    private var detail: String {
        guard let reading else { return L10n.text("Drill a hole near shore, hook the tape under the ice, then drag the ice below to match.") }
        switch reading.verdict {
        case .stayOff: return L10n.text("Walking needs at least %@ of this ice.", IceReading.text(reading.required(IceGuide.walk)))
        case .keepMoving: return L10n.text("Enough for walking. Sitting in one spot for over 2 hours needs %@.", IceReading.text(reading.required(IceGuide.stay)))
        case .setUp: return L10n.text("Enough by DNR guidelines for one person to walk and sit for hours. Keep people and gear spread out.")
        }
    }

    // MARK: Cross-section

    private var section: some View {
        HStack(spacing: 12) {
            GeometryReader { geometry in
                IceSection(inches: inches ?? 0, kind: kind, color: color, empty: inches == nil, estimate: estimate.flatMap { $0.thawing || $0.highInches == 0 ? nil : $0 }, still: reduceMotion)
                    .contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { set((($0.location.y - IceSection.surface) / IceSection.scale(geometry.size.height) * 2).rounded() / 2) })
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.border))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ice thickness")
            .accessibilityValue(inches.map { IceReading.text($0) } ?? L10n.text("Not measured"))
            .accessibilityAdjustableAction { set((inches ?? 0) + ($0 == .increment ? 0.5 : -0.5)) }
            .accessibilityIdentifier("iceThickness")
            VStack(spacing: 12) {
                stepButton("minus", "Thinner", -0.5)
                stepButton("plus", "Thicker", 0.5)
            }
        }
    }
    private func stepButton(_ icon: String, _ label: LocalizedStringKey, _ change: Double) -> some View {
        Button { set((inches ?? 0) + change) } label: { Image(systemName: icon).font(.title3.bold()).frame(width: 50, height: 50) }
            .foregroundStyle(Palette.ice).background(Palette.card, in: Circle()).overlay(Circle().strokeBorder(Palette.border))
            .buttonRepeatBehavior(.enabled).accessibilityLabel(label).accessibilityIdentifier(change < 0 ? "iceThinner" : "iceThicker")
    }
    private func set(_ value: Double) {
        let next = min(max(value, IceReading.limit.lowerBound), IceReading.limit.upperBound)
        guard next != inches else { return }
        let before = reading?.verdict
        inches = next; saved = false
        let after = reading?.verdict
        Haptics.shared.play(before == after ? .tick : after == .stayOff ? .danger : .threshold)
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Kind of ice", selection: $kind) { ForEach(IceKind.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).accessibilityIdentifier("iceKind")
                .onChange(of: kind) { saved = false; Haptics.shared.play(.tick) }
            Text(kind == .clear ? "Clear ice is hard, blue or see-through." : "White or snowy ice is about half as strong, so every minimum doubles.")
                .font(.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: What it carries

    private var loads: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [.init(.flexible(), spacing: 10), .init(.flexible())], spacing: 10) {
                ForEach(IceGuide.loads.filter { !$0.referenceOnly }) { load in tile(load) }
            }
            DisclosureGroup("Cars and trucks") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(IceGuide.loads.filter(\.referenceOnly)) { load in
                        LabeledContent(L10n.text(load.title), value: range(load))
                    }
                    Text("DNR reference numbers only. This app never clears a vehicle to drive on ice.").font(.caption).foregroundStyle(Palette.muted)
                    Link("DNR ice thickness guidelines", destination: IceGuide.sourceURL).font(.caption)
                }.padding(.top, 8)
            }.font(.subheadline)
        }
    }
    private func range(_ load: IceGuide.Load) -> String {
        let factor = kind == .clear ? 1.0 : 2.0, low = load.range.lowerBound * factor, high = load.range.upperBound * factor
        return low == high ? IceReading.text(low) : L10n.text("%@ to %@", low.formatted(), IceReading.text(high))
    }
    private func tile(_ load: IceGuide.Load) -> some View {
        let status = reading.map { IceGuide.status(of: load, clearInches: $0.clearInches) } ?? .below
        let tint = status == .meets ? Palette.ice : status == .lowEnd ? Palette.ember : Palette.muted.opacity(0.55)
        let words = switch status { case .meets: "Meets minimum"; case .lowEnd: "Low end of range"; default: "Not enough" }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: load.icon).font(.title3)
                Spacer()
                Image(systemName: status == .meets ? "checkmark.circle.fill" : status == .lowEnd ? "exclamationmark.circle.fill" : "circle.dashed")
            }.foregroundStyle(tint)
            Text(L10n.text(load.title)).font(.subheadline.weight(.semibold)).foregroundStyle(status == .below ? Palette.muted : .white).fixedSize(horizontal: false, vertical: true)
            Text(range(load)).font(.caption).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(14)
        .background(status == .below ? Palette.card.opacity(0.6) : Palette.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(status == .below ? Palette.border : tint.opacity(0.6)))
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: status)
        .accessibilityElement(children: .combine)
        .accessibilityValue(inches == nil ? "" : L10n.text(words))
        .accessibilityIdentifier("load-" + load.id)
    }

    private var saveButton: some View {
        Button {
            guard let reading else { return }
            store.save(reading); saved = true
            Haptics.shared.play(reading.verdict == .stayOff ? .danger : .done)
        } label: { Label(saved ? "Saved for today" : "Save this reading", systemImage: saved ? "checkmark" : "square.and.arrow.down") }
            .buttonStyle(EmberButtonStyle()).disabled(inches == nil || saved).accessibilityIdentifier("saveIceReading")
    }

    private var advice: some View {
        SectionCard(title: "On the ice") {
            Label("Test again every 150 feet. One hole says nothing about the next.", systemImage: "arrow.left.and.right")
            Label("Keep away from inlets, springs, bridges, pressure ridges and dark patches.", systemImage: "exclamationmark.triangle")
            Label("Wear a float suit or life jacket, and never go alone.", systemImage: "person.2")
            Text("No ice is ever 100% safe. These are DNR minimums, not a promise.").font(.footnote.weight(.semibold)).foregroundStyle(Palette.ember)
        }.font(.subheadline)
    }

    @ViewBuilder private var history: some View {
        if let water, case let list = store.readings(for: water.id), !list.isEmpty {
            SectionCard(title: "Your readings here") {
                ForEach(list.prefix(12)) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text("%@, %@", IceReading.text(item.inches), item.kind.title.lowercased())).font(.subheadline.weight(.semibold))
                            Text(MinnesotaTime.timestamp(item.measuredAt)).font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button(role: .destructive) { store.removeReading(item.id); saved = false } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                            .buttonStyle(.plain).foregroundStyle(Palette.muted).accessibilityLabel("Delete reading")
                    }
                }
                Text("Only today's reading counts. Ice changes overnight.").font(.caption).foregroundStyle(Palette.muted)
            }
        }
    }
}

private struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 9) {
                path.move(to: CGPoint(x: x, y: rect.maxY)); path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            }
        }
    }
}

/// A slice through the lake: snow, ice as thick as the measurement, a tape in the hole, and water below.
private struct IceSection: View {
    static let surface: CGFloat = 34
    static func scale(_ height: CGFloat) -> CGFloat { (height - surface - 26) / IceReading.limit.upperBound }
    let inches: Double
    let kind: IceKind
    let color: Color
    let empty: Bool
    let estimate: IceEstimate?
    let still: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, step = Self.scale(size.height), bottom = Self.surface + inches * step, tape = size.width * 0.42
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
                    let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                    ZStack {
                        HoleWater(time: time)
                        SwimmingFish(species: .perch, width: size.width * 0.28, time: time * 0.7, power: 0.1).opacity(0.75)
                            .position(x: size.width * (0.72 + 0.10 * sin(time * 0.4)), y: min(size.height - 26, max(bottom + 44, size.height * 0.80)) + sin(time * 0.9) * 4)
                    }
                }
                LinearGradient(colors: [Color(red: 0.05, green: 0.14, blue: 0.27), Color(red: 0.20, green: 0.33, blue: 0.47)], startPoint: .top, endPoint: .bottom).frame(height: Self.surface)
                Canvas { context, size in draw(&context, size, step: step, bottom: bottom, tape: tape) }
                if empty {
                    let end = estimate.map { min(Double($0.highInches), IceReading.limit.upperBound) } ?? 0
                    if let estimate {
                        // Where the bottom of the ice may be. Hatched, because nobody has seen it.
                        let y = Self.surface + Double(estimate.lowInches) * step
                        ZStack { Hatch().stroke(Palette.ice.opacity(0.35), lineWidth: 1.2); Rectangle().strokeBorder(Palette.ice.opacity(0.5), style: .init(lineWidth: 1, dash: [3, 4])) }
                            .frame(width: size.width - 36, height: max(4, Self.surface + end * step - y)).clipped().offset(x: 36, y: y)
                        Text(L10n.text("Estimate: %@", estimate.text)).font(.caption.weight(.bold)).foregroundStyle(.white).shadow(color: .black, radius: 3)
                            .position(x: size.width * 0.72, y: Self.surface + end * step + 13)
                    }
                    Label("Drag down", systemImage: "arrow.down").font(.subheadline.weight(.bold)).foregroundStyle(Palette.ice)
                        .position(x: tape, y: min(size.height - 20, Self.surface + step * max(9, end + 4)))
                } else {
                    // Thin ice puts the number under the walking line instead of on top of it.
                    let line = Self.surface + (kind == .clear ? IceGuide.walk : IceGuide.walk * 2) * step
                    let y = bottom < line + 4 && bottom + 40 > line - 16 ? line + 24 : bottom + 24
                    Text(IceReading.text(inches)).font(.system(.title, design: .rounded, weight: .black)).monospacedDigit()
                        .foregroundStyle(color).shadow(color: .black.opacity(0.6), radius: 5)
                        .position(x: size.width * 0.74, y: min(max(y, Self.surface + 26), size.height - 20))
                }
            }
        }
        // The drawing has a fixed scale, so its labels stop growing before they cover the ruler. The verdict above it grows fully.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, step: CGFloat, bottom: CGFloat, tape: CGFloat) {
        let top = Self.surface, white = kind == .white
        // The underside is slightly uneven, like real ice.
        var ice = Path(); ice.move(to: CGPoint(x: 0, y: top)); ice.addLine(to: CGPoint(x: size.width, y: top))
        for i in stride(from: 24, through: 0, by: -1) {
            let x = size.width * CGFloat(i) / 24
            ice.addLine(to: CGPoint(x: x, y: max(top, bottom + sin(Double(i) * 1.7) * min(2.5, inches))))
        }
        ice.closeSubpath()
        let colors: [Color] = white ? [Color(red: 0.90, green: 0.95, blue: 0.98).opacity(0.96), Color(red: 0.70, green: 0.80, blue: 0.87).opacity(0.94)]
            : [Color(red: 0.66, green: 0.88, blue: 0.96).opacity(0.88), Color(red: 0.24, green: 0.55, blue: 0.70).opacity(0.72)]
        context.fill(ice, with: .linearGradient(.init(colors: colors), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: max(bottom, top + 1))))
        var inside = context; inside.clip(to: ice)
        for i in 0..<(white ? 150 : 34) {
            let n = Double(i), x = (n * 0.6180).truncatingRemainder(dividingBy: 1) * size.width, y = top + (n * 0.4142).truncatingRemainder(dividingBy: 1) * 24 * step, r = white ? 1.2 + abs(sin(n)) * 2 : 0.8 + abs(sin(n)) * 1.4
            inside.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(white ? Color(red: 0.55, green: 0.67, blue: 0.76).opacity(0.35) : .white.opacity(0.5)))
        }
        if !white {
            for i in 0..<5 {
                let n = Double(i); var crack = Path(); var p = CGPoint(x: size.width * (0.08 + n * 0.21), y: top + 6); crack.move(to: p)
                for s in 0..<9 { p.x += 11 * sin(n * 3 + Double(s) * 1.9); p.y += step * 1.6; crack.addLine(to: p) }
                inside.stroke(crack, with: .color(.white.opacity(0.35)), lineWidth: 0.9)
            }
        }
        // Drilled hole with the tape hooked under the ice.
        let hole = CGRect(x: tape - 15, y: top, width: 30, height: max(0, bottom - top))
        context.fill(Path(hole), with: .color(Color(red: 0.03, green: 0.12, blue: 0.21).opacity(0.85)))
        if inches > 0 {
            let strip = CGRect(x: tape - 6, y: 6, width: 12, height: bottom - 6)
            context.fill(Path(roundedRect: strip, cornerRadius: 1.5), with: .color(Palette.ember))
            for i in 0...Int(inches * 2) {
                let y = bottom - CGFloat(i) / 2 * step, long = i % 2 == 0
                context.stroke(Path { $0.move(to: CGPoint(x: tape - 6, y: y)); $0.addLine(to: CGPoint(x: tape - 6 + (long ? 7 : 4), y: y)) }, with: .color(Palette.ink.opacity(0.7)), lineWidth: 1)
            }
            context.fill(Path(CGRect(x: tape - 17, y: bottom - 1, width: 23, height: 3.5)), with: .color(.white))
        }
        // Snow on top.
        var snow = Path(); snow.move(to: CGPoint(x: 0, y: top + 3))
        for i in 0...24 { snow.addLine(to: CGPoint(x: size.width * CGFloat(i) / 24, y: top - 5 - 3 * sin(Double(i) * 0.9) - 2 * sin(Double(i) * 2.3))) }
        snow.addLine(to: CGPoint(x: size.width, y: top + 3)); snow.closeSubpath()
        var cover = context; cover.clip(to: Path(CGRect(x: tape - 17, y: 0, width: 34, height: size.height)), options: .inverse)
        cover.fill(snow, with: .color(.white))
        // Ruler, and the walking minimum for this kind of ice.
        for i in stride(from: 0, through: 24, by: 2) {
            let y = top + CGFloat(i) * step, major = i % 4 == 0
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: major ? 12 : 7, y: y)) }, with: .color(.white.opacity(0.7)), lineWidth: 1)
            if major && i > 0 { context.draw(Text(verbatim: "\(i)").font(.caption2.weight(.semibold)).foregroundStyle(.white), at: CGPoint(x: 24, y: y)) }
        }
        let walk = top + (white ? 2 : 1) * IceGuide.walk * step
        context.stroke(Path { $0.move(to: CGPoint(x: 36, y: walk)); $0.addLine(to: CGPoint(x: size.width, y: walk)) }, with: .color(.white.opacity(0.85)), style: .init(lineWidth: 1.2, dash: [5, 5]))
        context.draw(Text(L10n.text("Walking minimum")).font(.caption2.weight(.bold)).foregroundStyle(inches * step > walk - top && white ? Palette.ink : .white), at: CGPoint(x: size.width - 10, y: walk - 9), anchor: .trailing)
    }
}
