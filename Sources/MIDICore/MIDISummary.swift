import Foundation

enum MIDIError: Error {
    case notAMIDIFile
}

/// The parts of a Standard MIDI File that the preview shows.
struct MIDISummary {
    /// Start and end are in ticks, the file's own time unit.
    struct Note: Equatable {
        var pitch: Int
        var start: Int
        var end: Int
    }

    /// One row in the preview: the notes a track plays on one channel.
    struct Part {
        var trackNumber: Int
        var name: String
        /// 1–16, or nil when the track has no notes.
        var channel: Int?
        /// General MIDI program, 0–127, or nil when the file doesn't set one.
        var program: Int?
        /// In the order they start.
        var notes: [Note]

        var pitches: [Int] { notes.map(\.pitch) }

        /// General MIDI reserves channel 10 for drums.
        var isDrums: Bool { channel == 10 }
    }

    var parts: [Part] = []
    var trackCount = 0
    var duration: TimeInterval = 0
    var beatsPerMinute = 120.0
    var timeSignature = "4/4"
    /// When the last note ends.
    private(set) var lengthInTicks = 0

    var noteCount: Int { parts.reduce(0) { $0 + $1.notes.count } }

    private var tempos: [(tick: Int, microsecondsPerBeat: Int)] = []
    private var hasTimeSignature = false

    init(data: Data) throws {
        let bytes = [UInt8](data)
        var file = ByteReader(bytes: bytes, position: 0, end: bytes.count)

        guard file.integer(byteCount: 4) == 0x4D54_6864,  // "MThd"
            let headerLength = file.integer(byteCount: 4), headerLength >= 6
        else { throw MIDIError.notAMIDIFile }

        var header = file.chunk(length: headerLength)
        guard header.integer(byteCount: 2) != nil,  // format
            header.integer(byteCount: 2) != nil,  // declared track count
            let division = header.integer(byteCount: 2)
        else { throw MIDIError.notAMIDIFile }

        while let id = file.integer(byteCount: 4), let length = file.integer(byteCount: 4) {
            let body = file.chunk(length: length)
            if id == 0x4D54_726B {  // "MTrk"
                trackCount += 1
                readTrack(body)
            }
        }

        tempos.sort { $0.tick < $1.tick }
        if let first = tempos.first {
            beatsPerMinute = 60_000_000 / Double(first.microsecondsPerBeat)
        }
        duration = seconds(atTick: lengthInTicks, division: division)
    }

    /// Reads events until the track ends. A damaged track keeps whatever was read before the damage.
    private mutating func readTrack(_ track: ByteReader) {
        var track = track
        var tick = 0
        var status: UInt8 = 0
        var name = ""
        var programs: [Int: Int] = [:]
        var notes: [Int: [Note]] = [:]
        // Positions in `notes[channel]` still waiting for their note-off, per channel and pitch.
        var sounding: [Int: [Int: [Int]]] = [:]

        events: while let delta = track.variableLengthInteger(), let first = track.byte() {
            tick += delta

            if first == 0xFF {
                guard let type = track.byte(), let length = track.variableLengthInteger() else { break events }
                var payload = track.chunk(length: length)
                switch type {
                case 0x03 where name.isEmpty:
                    name = payload.text()
                case 0x51:
                    if let tempo = payload.integer(byteCount: 3), tempo > 0 {
                        tempos.append((tick, tempo))
                    }
                case 0x58 where !hasTimeSignature:
                    if let beats = payload.byte(), let power = payload.byte(), power < 8 {
                        timeSignature = "\(beats)/\(1 << Int(power))"
                        hasTimeSignature = true
                    }
                case 0x2F:
                    break events
                default:
                    break
                }
                continue
            }

            if first == 0xF0 || first == 0xF7 {
                guard let length = track.variableLengthInteger() else { break events }
                _ = track.chunk(length: length)
                continue
            }

            // A data byte here means the previous status byte still applies ("running status").
            let value: UInt8
            if first & 0x80 != 0 {
                guard first < 0xF0, let next = track.byte() else { break events }
                status = first
                value = next & 0x7F
            } else {
                guard status != 0 else { break events }
                value = first
            }

            let kind = status >> 4
            let channel = Int(status & 0x0F) + 1
            if kind == 0xC {
                if programs[channel] == nil { programs[channel] = Int(value) }
                continue
            }
            if kind == 0xD { continue }

            guard let second = track.byte() else { break events }
            guard kind == 0x8 || kind == 0x9 else { continue }

            let pitch = Int(value)
            lengthInTicks = max(lengthInTicks, tick)
            if kind == 0x9 && second > 0 {
                sounding[channel, default: [:]][pitch, default: []].append(notes[channel]?.count ?? 0)
                notes[channel, default: []].append(Note(pitch: pitch, start: tick, end: tick))
            } else if let index = sounding[channel]?[pitch]?.first {
                sounding[channel]?[pitch]?.removeFirst()
                notes[channel]?[index].end = tick
            }
        }

        // Notes that were never switched off last until the track ends.
        for (channel, pitches) in sounding {
            for index in pitches.values.joined() { notes[channel]?[index].end = tick }
        }

        if notes.isEmpty {
            parts.append(Part(trackNumber: trackCount, name: name, channel: nil, program: nil, notes: []))
        }
        for channel in notes.keys.sorted() {
            parts.append(
                Part(
                    trackNumber: trackCount, name: name, channel: channel,
                    program: programs[channel], notes: notes[channel] ?? []))
        }
    }

    private func seconds(atTick end: Int, division: Int) -> TimeInterval {
        if division & 0x8000 != 0 {
            // SMPTE timing: frames per second is stored as a negative byte.
            let ticksPerSecond = (256 - (division >> 8)) * (division & 0xFF)
            return ticksPerSecond > 0 ? Double(end) / Double(ticksPerSecond) : 0
        }
        guard division > 0 else { return 0 }

        var microseconds = 0.0
        var position = 0
        var tempo = 500_000.0
        for change in tempos where change.tick < end {
            microseconds += Double(change.tick - position) / Double(division) * tempo
            position = change.tick
            tempo = Double(change.microsecondsPerBeat)
        }
        microseconds += Double(end - position) / Double(division) * tempo
        return microseconds / 1_000_000
    }
}

/// Bounds-checked reads over a range of the file. Reads past the end return nil.
private struct ByteReader {
    let bytes: [UInt8]
    var position: Int
    let end: Int

    mutating func byte() -> UInt8? {
        guard position < end else { return nil }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func integer(byteCount: Int) -> Int? {
        var value = 0
        for _ in 0..<byteCount {
            guard let next = byte() else { return nil }
            value = value << 8 | Int(next)
        }
        return value
    }

    mutating func variableLengthInteger() -> Int? {
        var value = 0
        for _ in 0..<4 {
            guard let next = byte() else { return nil }
            value = value << 7 | Int(next & 0x7F)
            if next & 0x80 == 0 { return value }
        }
        return nil
    }

    /// Splits off the next `length` bytes, or as many as are left.
    mutating func chunk(length: Int) -> ByteReader {
        let start = position
        position += min(length, end - position)
        return ByteReader(bytes: bytes, position: start, end: position)
    }

    func text() -> String {
        let raw = Data(bytes[position..<end])
        let decoded = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    }
}
