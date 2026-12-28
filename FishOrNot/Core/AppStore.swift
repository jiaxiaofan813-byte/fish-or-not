import Foundation
import Observation

@MainActor @Observable
final class AppStore {
    var preferences: Preferences { didSet { save() } }
    var gear: [GearItem] { didSet { save() } }
    var startingPoint: StartingPoint? { didSet { save() } }
    /// Tape measurements this person made, newest first. They stay on this device.
    private(set) var iceReadings: [IceReading] { didSet { save() } }
    /// Ticked packing-list items. A list left alone for a day and a half starts fresh for the next trip.
    private(set) var packed: Set<String> { didSet { save() } }
    private var packedAt: Date?
    private let defaults: UserDefaults
    private static let key = "fish-or-not.profile.v1"

    private struct Profile: Codable {
        var preferences: Preferences
        var gear: [GearItem]
        var startingPoint: StartingPoint?
        var iceReadings: [IceReading]?
        var packed: Set<String>?
        var packedAt: Date?
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let profile = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(Profile.self, from: $0)
        }
        preferences = profile?.preferences ?? Preferences()
        gear = profile?.gear ?? []
        startingPoint = profile?.startingPoint
        iceReadings = profile?.iceReadings ?? []
        packedAt = profile?.packedAt
        let fresh = profile?.packedAt.map { Date().timeIntervalSince($0) < 36 * 3600 } ?? false
        packed = fresh ? profile?.packed ?? [] : []
    }

    func save(_ reading: IceReading) { iceReadings = Array(([reading] + iceReadings).prefix(200)) }
    func removeReading(_ id: IceReading.ID) { iceReadings.removeAll { $0.id == id } }
    func readings(for waterID: String) -> [IceReading] { iceReadings.filter { $0.waterID == waterID } }
    /// Only a measurement made today counts; yesterday's ice is not today's ice.
    func todaysReading(for waterID: String, at date: Date = .now) -> IceReading? {
        iceReadings.first { $0.waterID == waterID && MinnesotaTime.calendar.isDate($0.measuredAt, inSameDayAs: date) }
    }
    func togglePacked(_ id: String) {
        packedAt = .now
        if packed.contains(id) { packed.remove(id) } else { packed.insert(id) }
    }
    func clearPacked() { packed = [] }

    private func save() {
        guard let data = try? JSONEncoder().encode(Profile(preferences: preferences, gear: gear, startingPoint: startingPoint?.kind == .manual ? startingPoint : nil,
                                                           iceReadings: iceReadings, packed: packed, packedAt: packedAt)) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
