import Foundation

// Claude Desktop stores explicit Code session marks in Chromium local storage.
// Read one key from immutable tables and recent log batches without opening
// LevelDB, taking its writer lock, or copying the profile to disk.
final class ClaudeUnread {
    private static let key = Array("_https://claude.ai\0\u{1}epitaxy-unread-v1".utf8)
    private struct Record {
        let sequence: Int
        let ids: Set<String>
    }
    private var cache = [URL: (stamp: Stamp, record: Record?)]()
    private var last: Set<String>?

    func load(_ directory: URL) -> Set<String>? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return last }
        var current = [URL: (stamp: Stamp, record: Record?)]()
        for url in files where ["ldb", "log", "sst"].contains(url.pathExtension) {
            guard let stamp = Stamp(url) else { continue }
            if let old = cache[url], old.stamp == stamp {
                current[url] = old
                continue
            }
            do {
                let bytes = Array(try Data(contentsOf: url))[...]
                let record = try url.pathExtension == "log" ? Self.log(bytes) : Self.table(bytes)
                current[url] = (stamp, record)
            } catch {
                // A compaction or partial write can race the scan. Retry on the next poll.
                current[url] = cache[url]
            }
        }
        cache = current
        if let newest = current.values.compactMap(\.record).max(by: { $0.sequence < $1.sequence }) {
            last = newest.ids
        }
        return last
    }

    private static func record(_ sequence: Int, _ value: Bytes?) throws -> Record {
        guard var value else { return Record(sequence: sequence, ids: []) }
        let encoding = try value.integer(1)
        guard let text = String(bytes: value, encoding: encoding == 1 ? .isoLatin1 : .utf16LittleEndian),
              let state = object(Data(text.utf8))?["state"] as? Object,
              let ids = state["explicitUnreadIds"] as? [String] else { throw InvalidRecord() }
        return Record(sequence: sequence, ids: Set(ids))
    }

    // LevelDB splits WriteBatch records across 32 KiB log blocks.
    private static func log(_ bytes: Bytes) throws -> Record? {
        var input = bytes, batch = Bytes()
        var latest: Record?
        while !input.isEmpty {
            var block = try input.take(min(input.count, 32768))
            while block.count >= 7 {
                _ = try block.take(4) // checksum
                let length = try block.integer(2), kind = try block.integer(1)
                if kind == 0 { break }
                let fragment = try block.take(length)
                if kind == 1 || kind == 2 { batch = fragment }
                else if kind == 3 || kind == 4 { batch.append(contentsOf: fragment) }
                else { throw InvalidRecord() }
                guard kind == 1 || kind == 4 else { continue }
                let sequence = try batch.integer(8), count = try batch.integer(4)
                for i in 0..<count {
                    let type = try batch.integer(1)
                    guard type <= 1 else { throw InvalidRecord() }
                    let name = try batch.blob()
                    let value = try type == 1 ? batch.blob() : nil
                    if name.elementsEqual(key) { latest = try record(sequence + i, value) }
                }
            }
        }
        return latest
    }

    // The index identifies the first data block that can contain our key.
    // Within it, versions of the same key are sorted newest first.
    private static func table(_ bytes: Bytes) throws -> Record? {
        guard bytes.suffix(8).elementsEqual([0x57,0xfb,0x80,0x8b,0x24,0x75,0x47,0xdb]) else {
            throw InvalidRecord()
        }
        var footer = bytes.suffix(48)
        _ = try footer.varint() // metaindex handle
        _ = try footer.varint()
        guard let index = try lookup(bytes.block(&footer)) else { return nil }
        var handle = index.value
        guard let entry = try lookup(bytes.block(&handle)), entry.name.dropLast(8).elementsEqual(key)
        else { return nil }
        var tag = entry.name.suffix(8)
        let type = try tag.integer(1)
        return try record(tag.integer(7), type == 0 ? nil : entry.value)
    }

    private static func lookup(_ block: Bytes) throws -> (name: Bytes, value: Bytes)? {
        var tail = block.suffix(4)
        let restarts = try tail.integer(4)
        var entries = block, name = Bytes()
        entries = try entries.take(block.count - 4 * (restarts + 1))
        while !entries.isEmpty {
            let shared = try entries.varint(), added = try entries.varint(), length = try entries.varint()
            guard shared <= name.count else { throw InvalidRecord() }
            name = name.prefix(shared)
            name.append(contentsOf: try entries.take(added))
            let value = try entries.take(length)
            guard name.count >= 8 else { throw InvalidRecord() }
            if !name.dropLast(8).lexicographicallyPrecedes(key) { return (name, value) }
        }
        return nil
    }
}

private typealias Bytes = ArraySlice<UInt8>
private struct InvalidRecord: Error {}

private extension ArraySlice where Element == UInt8 {
    mutating func take(_ n: Int) throws -> Bytes {
        guard n >= 0, n <= count else { throw InvalidRecord() }
        defer { removeFirst(n) }
        return prefix(n)
    }

    mutating func integer(_ n: Int) throws -> Int {
        let bytes = try take(n)
        if n == 8 && bytes.last != 0 { throw InvalidRecord() } // LevelDB sequences are 56 bits
        return bytes.reversed().reduce(0) { ($0 << 8) | Int($1) }
    }

    mutating func varint() throws -> Int {
        var result = 0
        for shift in stride(from: 0, through: 56, by: 7) {
            let byte = try integer(1)
            result |= (byte & 127) << shift
            if byte < 128 { return result }
        }
        throw InvalidRecord()
    }

    mutating func blob() throws -> Bytes {
        let length = try varint()
        return try take(length)
    }

    func block(_ handle: inout Bytes) throws -> Bytes {
        let offset = try handle.varint(), size = try handle.varint()
        var data = dropFirst(offset)
        var block = try data.take(size)
        switch try data.integer(1) {
        case 0: return block
        case 1: return try block.snappy()
        default: throw InvalidRecord()
        }
    }

    // Raw Snappy blocks use literals and backward copies, including overlapping copies.
    mutating func snappy() throws -> Bytes {
        let length = try varint()
        var output = Bytes()
        while !isEmpty {
            let tag = try integer(1), kind = tag & 3
            if kind == 0 {
                let code = tag >> 2
                let size = try 1 + (code < 60 ? code : integer(code - 59))
                guard size <= length - output.count else { throw InvalidRecord() }
                output.append(contentsOf: try take(size))
            } else {
                let size = kind == 1 ? 4 + ((tag >> 2) & 7) : 1 + (tag >> 2)
                let distance = try kind == 1 ? ((tag >> 5) << 8) + integer(1) : integer(kind == 2 ? 2 : 4)
                guard distance > 0, distance <= output.count, size <= length - output.count else { throw InvalidRecord() }
                for _ in 0..<size { output.append(output[output.endIndex - distance]) }
            }
        }
        guard output.count == length else { throw InvalidRecord() }
        return output
    }
}
