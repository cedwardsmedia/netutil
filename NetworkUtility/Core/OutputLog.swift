import Foundation

/// Text printed by a tool, kept as pieces so the view can append only what's new.
struct OutputLog: Sendable {
    private(set) var chunks: [String] = []
    /// Changes whenever earlier chunks are removed, so a view knows to redraw.
    private(set) var generation = 0
    private var size = 0
    private let limit: Int

    /// An unlimited ping can run for days, so old output is dropped past `limit` bytes.
    init(limit: Int = 4_000_000) {
        self.limit = limit
    }

    var isEmpty: Bool { chunks.isEmpty }
    var text: String { chunks.joined() }

    mutating func append(_ text: String) {
        guard !text.isEmpty else { return }
        chunks.append(text)
        size += text.utf8.count
        guard size > limit else { return }
        var dropped = 0
        while size > limit / 2, dropped < chunks.count - 1 {
            size -= chunks[dropped].utf8.count
            dropped += 1
        }
        if dropped > 0 {
            chunks.removeFirst(dropped)
            generation += 1
        }
    }

    mutating func clear() {
        chunks = []
        size = 0
        generation += 1
    }
}

/// Decodes UTF-8 that arrives in arbitrary pieces, and drops carriage returns.
struct StreamDecoder {
    private var pending: [UInt8] = []

    mutating func decode(_ bytes: some Sequence<UInt8>) -> String {
        pending.append(contentsOf: bytes.lazy.filter { $0 != 0x0D && $0 != 0 })
        let held = Self.incompleteSuffixLength(pending)
        let ready = pending.dropLast(held)
        let text = String(decoding: ready, as: UTF8.self)
        pending = Array(pending.suffix(held))
        return text
    }

    mutating func finish() -> String {
        defer { pending = [] }
        return String(decoding: pending, as: UTF8.self)
    }

    /// How many bytes at the end belong to a character that hasn't fully arrived.
    private static func incompleteSuffixLength(_ bytes: [UInt8]) -> Int {
        for length in 1...3 where length <= bytes.count {
            let byte = bytes[bytes.count - length]
            if byte & 0xC0 == 0x80 { continue }
            let needed = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
            return needed > length ? length : 0
        }
        return 0
    }
}
