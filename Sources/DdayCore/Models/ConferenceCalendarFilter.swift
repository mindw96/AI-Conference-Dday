import Foundation

public enum ConferenceCalendarFilter: RawRepresentable, Equatable, Sendable {
    case all
    case selected(Set<String>)

    public init(rawValue: String) {
        if let names = try? JSONDecoder().decode(Set<String>.self, from: Data(rawValue.utf8)) {
            self = .selected(names)
        } else {
            self = .all
        }
    }

    public var rawValue: String {
        guard case .selected(let names) = self else { return "" }
        // An array of Swift strings always has a JSON representation.
        return String(decoding: try! JSONEncoder().encode(names.sorted()), as: UTF8.self)
    }

    public func toggling(_ name: String) -> Self {
        guard case .selected(var names) = self else { return .selected([name]) }
        if !names.insert(name).inserted { names.remove(name) }
        return .selected(names)
    }

    public func applying(to conferences: [Conference]) -> [Conference] {
        guard case .selected(let names) = self else { return conferences }
        return conferences.filter { names.contains($0.name) }
    }
}
