import SwiftUI

struct PackListView: View {
    let store: AppStore
    let assessment: LiveAssessment
    let reading: IceReading?
    @Environment(\.dismiss) private var dismiss

    private var items: [PackItem] {
        guard let best = assessment.best else { return [] }
        return IcePack.items(species: best.species, shelter: assessment.shelter, feelsLikeF: best.winter?.feelsLikeF, reading: reading)
    }

    var body: some View {
        let done = items.filter { store.packed.contains($0.id) }.count
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle().stroke(Palette.border, lineWidth: 6)
                            Circle().trim(from: 0, to: items.isEmpty ? 0 : Double(done) / Double(items.count))
                                .stroke(Palette.ember, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                            Text(verbatim: "\(done)").font(.headline).monospacedDigit().contentTransition(.numericText())
                        }.frame(width: 54, height: 54).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(done == items.count ? "Packed." : "Pack list").font(.title3.bold())
                            if let best = assessment.best { Text(verbatim: best.species.shortName + " · " + best.water.name).font(.subheadline).foregroundStyle(Palette.muted) }
                        }
                    }
                    .padding(.vertical, 4).accessibilityElement(children: .combine)
                }.listRowBackground(Palette.card)
                ForEach(PackItem.Group.allCases) { group in
                    let rows = items.filter { $0.group == group }
                    if !rows.isEmpty { Section(group.title) { ForEach(rows) { row($0) } }.listRowBackground(Palette.card) }
                }
                if let owned = assessment.best?.gear.owned, !owned.isEmpty {
                    Section("Bring from your gear") { ForEach(owned, id: \.self) { row(PackItem(id: "own-" + $0, group: .fishing, icon: "backpack", title: $0)) } }
                        .listRowBackground(Palette.card)
                }
                Section {
                    if reading == nil { Text("Measure the ice and this list adds what fits it.").font(.footnote).foregroundStyle(Palette.muted) }
                    Link("DNR ice safety gear", destination: IcePack.gearSourceURL).font(.footnote)
                    if done > 0 { Button("Clear all ticks", role: .destructive) { withAnimation { store.clearPacked() } }.font(.footnote) }
                }.listRowBackground(Palette.card)
            }
            .scrollContentBackground(.hidden).frame(maxWidth: 720).frame(maxWidth: .infinity).background(Palette.ink)
            .navigationTitle("Pack list").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("donePacking") } }
        }
    }

    private func row(_ item: PackItem) -> some View {
        let on = store.packed.contains(item.id)
        return Button {
            withAnimation(.spring(duration: 0.3)) { store.togglePacked(item.id) }
            let left = items.contains { !store.packed.contains($0.id) }
            Haptics.shared.play(left ? .tick : .done)
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: item.icon).foregroundStyle(on ? Palette.muted : Palette.ice).frame(width: 26).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.body.weight(.medium)).strikethrough(on).foregroundStyle(on ? Palette.muted : .white)
                    if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(Palette.muted) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Palette.ember : Palette.muted.opacity(0.5))
            }.frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("pack-" + item.id)
    }
}
