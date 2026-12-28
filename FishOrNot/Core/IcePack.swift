import Foundation

/// The packing list for an ice trip: DNR safety gear, plus what fits the target fish, the measured ice and the shelter.
struct PackItem: Identifiable, Equatable {
    enum Group: String, CaseIterable, Identifiable {
        case safety, fishing, ice, shelter
        var id: String { rawValue }
        var title: String { L10n.text(["safety": "Every time", "fishing": "For your fish", "ice": "For the ice you measured", "shelter": "For your shelter"][rawValue]!) }
    }
    let id: String
    let group: Group
    let icon: String
    let title: String
    var detail: String? = nil
}

enum IcePack {
    static let gearSourceURL = URL(string: "https://www.dnr.state.mn.us/safety/ice/ice-safety-gear.html")!

    /// Pike and lake trout need a bigger hole; six inches is enough for everything else here (DNR, Learn to ice fish).
    static func augerInches(for species: Species) -> Int { species == .pike ? 8 : 6 }

    static func items(species: Species, shelter: Bool, feelsLikeF: Double?, reading: IceReading?) -> [PackItem] {
        func item(_ id: String, _ group: PackItem.Group, _ icon: String, _ title: String, _ detail: String? = nil) -> PackItem {
            .init(id: id, group: group, icon: icon, title: L10n.text(title), detail: detail.map { L10n.text($0) })
        }
        var list = [
            item("float", .safety, "figure.water.fitness", "Float suit or foam life jacket", "Wear it. Do not rely on an inflatable in the cold."),
            item("picks", .safety, "hand.raised.fingers.spread.fill", "Ice picks", "Around your neck, not in the sled. They pull you out."),
            item("chisel", .safety, "hammer.fill", "Ice chisel", "Strike ahead of every few steps."),
            item("tape", .safety, "ruler.fill", "Tape measure", "Measure the hole, do not guess."),
            item("whistle", .safety, "speaker.wave.2.fill", "Whistle"),
            item("cleats", .safety, "shoeprints.fill", "Ice cleats"),
            item("phone", .safety, "iphone", "Charged phone, kept warm", "Tell someone which lake and when you will be back.")
        ]
        if let feelsLikeF, feelsLikeF < 15 {
            list.append(item("face", .safety, "thermometer.snowflake", "Face cover, mitts and hand warmers", "It will feel colder than the thermometer says."))
        }
        list += [
            .init(id: "auger", group: .fishing, icon: "tornado", title: L10n.text("%d-inch auger", augerInches(for: species)),
                  detail: L10n.text(species == .pike ? "Pike need the wider hole." : "Big enough for this fish."))
        ]
        switch species {
        case .walleye:
            list += [item("walleye-rod", .fishing, "figure.fishing", "Medium ice rod"),
                     item("walleye-lure", .fishing, "sparkle", "Jig or spoon tipped with a minnow", "Fish it close to the bottom."),
                     item("walleye-tipup", .fishing, "flag.fill", "Tip-up for your second line", "Stay within 200 feet of it.")]
        case .pike:
            list += [item("pike-tipup", .fishing, "flag.fill", "Tip-up with a strong leader", "Stay within 200 feet of it."),
                     item("pike-bait", .fishing, "drop.fill", "Sucker or shiner minnows", "Try 6 to 15 feet of water.")]
        case .crappie:
            list += [item("pan-rod", .fishing, "figure.fishing", "Short, soft panfish rod"),
                     item("crappie-lure", .fishing, "sparkle", "Small ice jig and a bobber", "Crappies often hang between the bottom and the ice."),
                     item("crappie-bait", .fishing, "drop.fill", "Crappie minnows or wax worms")]
        case .perch:
            list += [item("pan-rod", .fishing, "figure.fishing", "Short, soft panfish rod"),
                     item("perch-lure", .fishing, "sparkle", "Small jig or spoon", "Keep it near the bottom."),
                     item("perch-bait", .fishing, "drop.fill", "Wax worms or small minnows")]
        default:
            list += [item("pan-rod", .fishing, "figure.fishing", "Short, soft panfish rod"),
                     item("gill-lure", .fishing, "sparkle", "Tiny ice jig and a small bobber"),
                     item("gill-bait", .fishing, "drop.fill", "Wax worms")]
        }
        list.append(item("license", .fishing, "person.text.rectangle.fill", "Fishing license", "Two lines are allowed through the ice, one on designated trout water."))
        if let reading {
            switch reading.verdict {
            case .stayOff: break
            case .keepMoving:
                list.append(item("light-sled", .ice, "shippingbox.fill", "One light sled, on foot", "Leave the shelter and chair until you measure enough to sit for hours."))
            case .setUp:
                list.append(item("sled", .ice, "shippingbox.fill", "Sled, bucket or chair", "Spread people and gear apart."))
            }
            if reading.verdict != .stayOff {
                list.append(item(reading.inches >= 10 ? "power-auger" : "hand-auger", .ice, reading.inches >= 10 ? "bolt.fill" : "arrow.triangle.2.circlepath",
                                 reading.inches >= 10 ? "Power auger if you have one" : "A hand auger is enough",
                                 reading.inches >= 10 ? "Thick ice is slow work by hand." : nil))
            }
        }
        if shelter {
            list += [item("shelter", .shelter, "tent.fill", "Shelter and ice anchors", "Anchor it before you open it in wind."),
                     item("co", .shelter, "sensor.fill", "Carbon monoxide detector", "Needed with any heater inside."),
                     item("vents", .shelter, "wind", "Open vents, one high and one low")]
        }
        return list
    }
}
