import Foundation

/// One snapshot of the connected desktops. Detached displays keep their history
/// in StateStore, but don't reserve images until they return.
public struct WallpaperSelection {
    public let slot: String
    public let images: [WallpaperAsset]
    public let current: String?
    public let owners: [String: String]
    private let eligible: [String]
    private let assignments: [String: String]

    public init(slot: String, slots: [String], visible: Set<String>, previous: [String: String],
                images: [WallpaperAsset]) {
        self.slot = slot
        self.images = images
        let active = Set(slots)
        let valid = Set(images.map(\.id))
        let attached = previous.filter { active.contains($0.key) && valid.contains($0.value) }
        assignments = attached
        current = attached[slot]
        let used = Dictionary(attached.map { ($0.value, $0.key) }, uniquingKeysWith: { a, b in
            visible.contains(a) ? a : b
        })
        owners = used
        let ids = images.map(\.id)
        // If every image is taken, allow exchanges with hidden desktops only.
        let hasSpare = ids.contains { used[$0] == nil }
        eligible = ids.filter { id in
            guard let owner = used[id], owner != slot else { return true }
            return !hasSpare && !visible.contains(owner) && attached[slot] != nil
        }
    }

    public static func sorted(_ images: [WallpaperAsset]) -> [WallpaperAsset] {
        images.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func adjacent(forward: Bool) -> String? {
        guard !eligible.isEmpty else { return nil }
        guard let current, let index = eligible.firstIndex(of: current) else {
            return forward ? eligible.first : eligible.last
        }
        guard eligible.count > 1 else { return nil }
        return eligible[(index + (forward ? 1 : eligible.count - 1)) % eligible.count]
    }

    public func selecting(_ id: String) -> [String: String]? {
        guard images.contains(where: { $0.id == id }) else { return nil }
        var next = assignments
        let conflicts = assignments.filter { $0.key != slot && $0.value == id }
        if !conflicts.isEmpty {
            guard let current, current != id, conflicts.count == 1,
                  assignments.values.filter({ $0 == current }).count == 1,
                  let owner = conflicts.keys.first else { return nil }
            next[owner] = current
        }
        next[slot] = id
        return next
    }
}
