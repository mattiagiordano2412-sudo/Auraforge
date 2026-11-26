import Foundation
import ActivityKit
struct ForgeSnapshot: Codable {
    var date: Date
    var workouts: Bool
    var steps: Int
    var tasks: Int
    var studied: Int
    static let empty = ForgeSnapshot(date: .distantPast, workouts: false, steps: 0, tasks: 0, studied: 0)
    static let group = "group.it.auraforge.personal"
    static func read() -> ForgeSnapshot {
        guard let defaults = UserDefaults(suiteName: group), let data = defaults.data(forKey: "snapshot"),
              let item = try? JSONDecoder().decode(Self.self, from: data),
              Calendar.current.isDateInToday(item.date) else { return .empty }
        return item
    }
}
@available(iOS 16.2, *)
struct ForgeTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var end: Date }
    var title: String
}
