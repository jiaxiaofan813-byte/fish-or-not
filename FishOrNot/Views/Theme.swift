import SwiftUI

/// Winter on a Minnesota lake: night navy, ice blue, and the ember light of a shanty window.
enum Palette {
    static let ink = Color(red: 0.027, green: 0.067, blue: 0.125)
    static let card = Color(red: 0.067, green: 0.129, blue: 0.212)
    static let ice = Color(red: 0.72, green: 0.90, blue: 0.97)
    static let ember = Color(red: 1.0, green: 0.62, blue: 0.30)
    static let danger = Color(red: 1.0, green: 0.36, blue: 0.33)
    static let muted = Color(red: 0.62, green: 0.73, blue: 0.82)
    static let border = Color.white.opacity(0.10)
}

struct DemoNotice: View {
    var body: some View {
        Label("DEMO · Fictional waters & weather", systemImage: "sparkle")
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.muted)
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(.white.opacity(0.05), in: Capsule())
            .accessibilityIdentifier("demoNotice")
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(LocalizedStringKey(title)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.border))
    }
}

/// A quiet secondary action; the home circle remains the primary visual anchor.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.ice)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(Palette.card.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.border))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

struct FishTargetRow: View {
    let species: Species
    var recommended = false
    var name: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            SpeciesThumbnail(species: species)
            VStack(alignment: .leading, spacing: 3) {
                Text(name ?? species.displayName).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                if species.photo?.representative == true {
                    Text("Representative photo").font(.caption2).foregroundStyle(Palette.muted)
                }
                if recommended {
                    Text("Recommended").font(.caption).foregroundStyle(Palette.ice)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
