import Foundation

public struct SearchCacheKey: Hashable, Sendable {
    public let normalizedQuery: String
    public let includeLegacy63: Bool

    public init(normalizedQuery: String, includeLegacy63: Bool) {
        self.normalizedQuery = normalizedQuery
        self.includeLegacy63 = includeLegacy63
    }
}

public final class SearchLRUCache {
    private struct Entry {
        let items: [SearchPlaceItem]
        let storedAt: Date
    }

    public let capacity: Int
    public let ttlSeconds: TimeInterval
    private let now: () -> Date
    private var storage: [SearchCacheKey: Entry] = [:]
    private var order: [SearchCacheKey] = []

    public var count: Int { storage.count }

    public init(
        capacity: Int = 128,
        ttlSeconds: TimeInterval = 86_400,
        now: @escaping () -> Date = Date.init
    ) {
        self.capacity = max(1, capacity)
        self.ttlSeconds = max(1, ttlSeconds)
        self.now = now
    }

    public func get(for key: SearchCacheKey) -> [SearchPlaceItem]? {
        guard let entry = storage[key] else { return nil }
        let elapsed = now().timeIntervalSince(entry.storedAt)
        if elapsed < 0 || elapsed >= ttlSeconds {
            remove(key)
            return nil
        }
        promote(key)
        return entry.items
    }

    public func set(_ items: [SearchPlaceItem], for key: SearchCacheKey) {
        storage[key] = Entry(items: items, storedAt: now())
        promote(key)
        while order.count > capacity {
            let evicted = order.removeFirst()
            storage.removeValue(forKey: evicted)
        }
    }

    public func removeAll() {
        storage.removeAll()
        order.removeAll()
    }

    private func promote(_ key: SearchCacheKey) {
        order.removeAll(where: { $0 == key })
        order.append(key)
    }

    private func remove(_ key: SearchCacheKey) {
        storage.removeValue(forKey: key)
        order.removeAll(where: { $0 == key })
    }
}
