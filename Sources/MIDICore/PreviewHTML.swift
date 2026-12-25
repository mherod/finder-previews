import Foundation

enum PreviewHTML {
    static func page(for summary: MIDISummary, fileName: String) -> String {
        let facts = [
            count(summary.trackCount, "track"),
            count(summary.noteCount, "note"),
            time(summary.duration),
            "\(Int(summary.beatsPerMinute.rounded())) BPM",
            summary.timeSignature,
        ]
        let rows = summary.parts
            .map { row($0) + lane($0.notes, lengthInTicks: summary.lengthInTicks) }
            .joined(separator: "\n")
        return document(
            title: fileName,
            body: """
                <p class="facts">\(facts.joined(separator: " · "))</p>
                <table>
                <thead><tr><th>Track</th><th>Instrument</th><th class="number">Notes</th><th>Range</th><th>Most used</th></tr></thead>
                <tbody>
                \(rows)
                </tbody>
                </table>
                <div class="axis"><span>0:00</span><span>\(time(summary.duration))</span></div>
                """)
    }

    static func errorPage(fileName: String) -> String {
        document(title: fileName, body: "<p class=\"facts\">This file isn’t a readable MIDI file.</p>")
    }

    /// Middle C (60) is C4.
    static func noteName(_ pitch: Int) -> String {
        "\(pitchClasses[pitch % 12])\(pitch / 12 - 1)"
    }

    /// The pitch classes played most often, most frequent first.
    static func mostUsed(_ pitches: [Int], limit: Int = 4) -> [String] {
        var counts = [Int](repeating: 0, count: 12)
        for pitch in pitches { counts[pitch % 12] += 1 }
        return counts.indices
            .filter { counts[$0] > 0 }
            .sorted { (counts[$1], $0) < (counts[$0], $1) }
            .prefix(limit)
            .map { pitchClasses[$0] }
    }

    /// A miniature piano roll: time runs left to right and higher notes sit higher.
    /// Every lane spans the whole file, so the lanes line up with each other.
    static func lane(_ notes: [MIDISummary.Note], lengthInTicks: Int) -> String {
        let pitches = notes.map(\.pitch)
        guard lengthInTicks > 0, let low = pitches.min(), let high = pitches.max() else { return "" }

        let width = 1400  // About two units per point, so the smallest note and gap are one point.
        let height = 44.0
        // Show at least an octave, centred, so a track that plays one note doesn't fill its lane.
        let rowCount = max(high - low + 1, 12)
        let rowHeight = height / Double(rowCount)
        let noteHeight = max(rowHeight, 2)
        let firstRow = Double(rowCount - (high - low + 1)) / 2

        // How far each pitch is already drawn. Skipping covered notes keeps very dense files small.
        var drawn = [Int](repeating: 0, count: 128)
        var path = ""
        for note in notes {
            let start = min(note.start * width / lengthInTicks, width - 2)
            let end = min(max(start + 2, note.end * width / lengthInTicks - 2), width)
            let left = max(start, drawn[note.pitch])
            guard end > left else { continue }
            drawn[note.pitch] = end

            let top = min((Double(high - note.pitch) + firstRow) * rowHeight, height - noteHeight)
            path += "M\(left) \(decimal(top))h\(end - left)v\(decimal(noteHeight))h-\(end - left)z"
        }
        return """
            <tr class="lane"><td colspan="5"><svg viewBox="0 0 \(width) \(Int(height))" \
            preserveAspectRatio="none" role="img" aria-label="Notes over time"><path d="\(path)"/></svg></td></tr>
            """
    }

    private static let pitchClasses = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    /// General MIDI groups its 128 programs into families of eight.
    private static let instrumentFamilies = [
        "Piano", "Chromatic percussion", "Organ", "Guitar", "Bass", "Strings", "Ensemble", "Brass",
        "Reed", "Pipe", "Synth lead", "Synth pad", "Synth effects", "World", "Percussive", "Sound effects",
    ]

    private static func row(_ part: MIDISummary.Part) -> String {
        let name = part.name.isEmpty ? "Track \(part.trackNumber)" : escape(part.name)
        let pitches = part.pitches
        guard let channel = part.channel, let low = pitches.min(), let high = pitches.max() else {
            return "<tr class=\"empty\"><td>\(name)</td><td>–</td><td class=\"number\">0</td><td>–</td><td>–</td></tr>"
        }

        let instrument =
            part.isDrums ? "Drums" : part.program.map { instrumentFamilies[$0 / 8] } ?? "Not set"
        // Drum pitches select a drum, so a pitch range would be misleading.
        let range = part.isDrums ? "–" : low == high ? noteName(low) : "\(noteName(low)) to \(noteName(high))"
        let common = part.isDrums ? "–" : mostUsed(pitches).joined(separator: " ")
        return """
            <tr><td>\(name) <span class="channel">ch \(channel)</span></td><td>\(instrument)</td>\
            <td class="number">\(pitches.count)</td><td>\(range)</td><td>\(common)</td></tr>
            """
    }

    private static func document(title: String, body: String) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
        :root { color-scheme: light dark; --note: #257de0; }
        @media (prefers-color-scheme: dark) { :root { --note: #338ced; } }
        body { font: 13px -apple-system, sans-serif; margin: 24px; }
        h1 { font-size: 18px; margin: 0 0 4px; overflow-wrap: anywhere; }
        .facts, .channel, .empty, .axis, th { opacity: 0.6; }
        .facts { margin: 0 0 20px; }
        table { border-collapse: collapse; width: 100%; }
        th, td { text-align: left; padding: 7px 12px 7px 0; }
        th, .empty td, .lane td { border-bottom: 1px solid rgba(128, 128, 128, 0.25); }
        th { font-weight: 500; }
        .number { text-align: right; font-variant-numeric: tabular-nums; padding-right: 24px; }
        .lane td { padding: 0 0 8px; }
        .lane svg { display: block; width: 100%; height: 44px; border-radius: 4px; background: rgba(128, 128, 128, 0.1); }
        .lane path { fill: var(--note); }
        .axis { display: flex; justify-content: space-between; margin-top: 6px; font-size: 11px; }
        </style>
        </head>
        <body>
        <h1>\(escape(title))</h1>
        \(body)
        </body>
        </html>
        """
    }

    private static func count(_ value: Int, _ noun: String) -> String {
        "\(value) \(noun)\(value == 1 ? "" : "s")"
    }

    private static func time(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
