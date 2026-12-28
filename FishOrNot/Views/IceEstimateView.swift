import SwiftUI

private struct IceEstimatorKey: EnvironmentKey { static let defaultValue = IceEstimator.live }
extension EnvironmentValues {
    var iceEstimator: IceEstimator { get { self[IceEstimatorKey.self] } set { self[IceEstimatorKey.self] = newValue } }
}

/// The estimated range drawn against the two DNR minimums people ask about first.
struct IceRangeBar: View {
    let estimate: IceEstimate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    private var top: Double { max(12, (estimate.high + 2).rounded(.up)) }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, x = { (inches: Double) in width * min(inches, top) / top }
            let start = x(Double(estimate.lowInches)), end = max(x(Double(estimate.highInches)), start + 14)
            ZStack(alignment: .topLeading) {
                Capsule().fill(.white.opacity(0.09)).frame(height: 16).offset(y: 20)
                // Everything left of the walking minimum glows warm, so the risky part of the range shows without reading.
                LinearGradient(stops: [.init(color: Palette.danger, location: 0), .init(color: Palette.ember, location: IceGuide.walk / top * 0.96),
                                       .init(color: Palette.ice, location: IceGuide.walk / top * 1.04), .init(color: Palette.ice, location: 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 16)
                    .mask(alignment: .leading) { Capsule().frame(width: grown ? end - start : 14).offset(x: start) }
                    .offset(y: 20)
                mark(x(IceGuide.walk), L10n.text("Walk %d", Int(IceGuide.walk)), above: true)
                mark(x(IceGuide.stay), L10n.text("Sit %d", Int(IceGuide.stay)), above: false)
            }
        }
        .frame(height: 56)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.15).delay(0.35)) { grown = true } }
        .accessibilityHidden(true)
    }

    private func mark(_ x: CGFloat, _ label: String, above: Bool) -> some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.75)).frame(width: 1.5, height: 22)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).fixedSize().offset(y: above ? -19 : 20)
        }
        .position(x: x, y: 28)
    }
}

/// The estimate with its number, its picture and where it came from.
struct IceEstimateSummary: View {
    let estimate: IceEstimate

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !estimate.thawing && estimate.highInches > 0 { IceRangeBar(estimate: estimate) }
            Text(estimate.explanation).font(.footnote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("iceEstimateSource")
        }
    }
}

extension String {
    /// Keeps a range such as "5–11 in" on one line.
    var unbrokenRanges: String { replacingOccurrences(of: #"(\d)–(\d+) (in|英寸)"#, with: "$1\u{2060}–\u{2060}$2\u{00A0}$3", options: .regularExpression) }
}

extension IceEstimate {
    /// One line that fits a card title. A trip on a later day names that day, because the ice keeps growing until then.
    func headline(for later: Date? = nil) -> String {
        if thawing { return L10n.text("No ice estimate during a thaw") }
        if highInches == 0 { return L10n.text("Probably no ice yet") }
        return (later.map { L10n.text("Ice estimate for %@: %@", MinnesotaTime.date($0), text) } ?? L10n.text("Ice estimate: %@", text)).unbrokenRanges
    }
    var explanation: String {
        if thawing { return L10n.text("It thawed more than it froze over the last week. Ice gets weaker before it gets thinner, so a number would mislead you.") }
        guard let since, highInches > 0 else { return L10n.text("Based on air temperatures since October 15. Nobody measured it.") }
        let f = DateFormatter(); f.timeZone = MinnesotaTime.calendar.timeZone; f.setLocalizedDateFormatFromTemplate("MMM d")
        let day = f.string(from: since)
        return reported ? L10n.text("Based on air temperatures since the lake was reported frozen on %@. Nobody measured it, and snow, wind and currents can make it thinner.", day)
            : L10n.text("Based on air temperatures since the cold set in on %@. Nobody measured it, and snow, wind and currents can make it thinner.", day)
    }
}
