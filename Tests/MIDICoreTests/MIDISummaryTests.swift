import XCTest

@testable import MIDICore

final class MIDISummaryTests: XCTestCase {
    func testReadsTracksNotesAndTiming() throws {
        let conductor = track([
            0x00, 0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40,  // 1,000,000 µs per beat = 60 BPM
            0x00, 0xFF, 0x58, 0x04, 0x03, 0x02, 0x18, 0x08,  // 3/4
        ])
        let bass = track([
            0x00, 0xFF, 0x03, 0x04, 0x42, 0x61, 0x73, 0x73,  // name "Bass"
            0x00, 0xC1, 0x21,  // channel 2, program 33
            0x00, 0x91, 0x24, 0x64,  // C2 on
            0x60, 0x24, 0x00,  // running status, velocity 0 = off, 96 ticks later
            0x00, 0x2B, 0x64,  // G2 on
            0x60, 0x81, 0x2B, 0x40,  // G2 off
        ])
        let summary = try MIDISummary(data: file([conductor, bass]))

        XCTAssertEqual(summary.trackCount, 2)
        XCTAssertEqual(summary.noteCount, 2)
        XCTAssertEqual(summary.beatsPerMinute, 60, accuracy: 0.001)
        XCTAssertEqual(summary.timeSignature, "3/4")
        XCTAssertEqual(summary.duration, 2, accuracy: 0.001)

        XCTAssertNil(summary.parts[0].channel)
        XCTAssertEqual(summary.parts[1].name, "Bass")
        XCTAssertEqual(summary.parts[1].channel, 2)
        XCTAssertEqual(summary.parts[1].program, 33)
        XCTAssertEqual(
            summary.parts[1].notes,
            [.init(pitch: 36, start: 0, end: 96), .init(pitch: 43, start: 96, end: 192)])
        XCTAssertEqual(summary.lengthInTicks, 192)
    }

    func testUnfinishedNotesLastUntilTheTrackEnds() throws {
        let held = track([
            0x00, 0x90, 0x3C, 0x64,
            0x00, 0x90, 0x40, 0x64,
            0x60, 0x80, 0x40, 0x40,
        ])
        let notes = try MIDISummary(data: file([held])).parts[0].notes
        XCTAssertEqual(notes, [.init(pitch: 60, start: 0, end: 96), .init(pitch: 64, start: 0, end: 96)])
    }

    func testLanePlacesNotesByTimeAndPitch() {
        let lane = PreviewHTML.lane(
            [.init(pitch: 71, start: 0, end: 50), .init(pitch: 60, start: 50, end: 100)], lengthInTicks: 100)
        // Twelve pitches fill the lane: the high note starts top left, the low one bottom centre.
        XCTAssertTrue(lane.contains("M0 0.0h698"), lane)
        XCTAssertTrue(lane.contains("M700 40.3h698"), lane)
        XCTAssertEqual(PreviewHTML.lane([], lengthInTicks: 100), "")
    }

    func testLaneSkipsNotesTooDenseToSee() {
        let notes = (0..<100_000).map { MIDISummary.Note(pitch: 60, start: $0, end: $0 + 1) }
        let drawn = PreviewHTML.lane(notes, lengthInTicks: 100_000).components(separatedBy: "M").count - 1
        XCTAssertLessThanOrEqual(drawn, 1400)
    }

    func testDurationFollowsTempoChanges() throws {
        let notes = track([
            0x00, 0x90, 0x3C, 0x64,
            0x60, 0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40,  // 60 BPM after one beat at the default 120
            0x60, 0x80, 0x3C, 0x40,
        ])
        XCTAssertEqual(try MIDISummary(data: file([notes])).duration, 1.5, accuracy: 0.001)
    }

    func testSplitsOneTrackIntoItsChannels() throws {
        let mixed = track([
            0x00, 0x90, 0x3C, 0x64,
            0x00, 0x99, 0x24, 0x64,
        ])
        let summary = try MIDISummary(data: file([mixed]))
        XCTAssertEqual(summary.parts.map(\.channel), [1, 10])
        XCTAssertEqual(summary.parts.map(\.isDrums), [false, true])
    }

    func testKeepsNotesReadBeforeATruncation() throws {
        let whole = file([track([0x00, 0x90, 0x3C, 0x64, 0x00, 0x40, 0x64])])
        for length in 0..<whole.count {
            _ = try? MIDISummary(data: whole.prefix(length))  // must not crash
        }
        XCTAssertEqual(try MIDISummary(data: whole.prefix(whole.count - 6)).parts[0].pitches, [60])
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try MIDISummary(data: Data("not a midi file".utf8)))
        XCTAssertThrowsError(try MIDISummary(data: Data()))
    }

    func testNoteSummary() {
        XCTAssertEqual(PreviewHTML.noteName(60), "C4")
        XCTAssertEqual(PreviewHTML.noteName(0), "C-1")
        XCTAssertEqual(PreviewHTML.mostUsed([67, 60, 72, 64, 67, 48]), ["C", "G", "E"])
    }

    func testEscapesTrackNames() throws {
        let named = track([0x00, 0xFF, 0x03, 0x03, 0x3C, 0x62, 0x3E])  // "<b>"
        let html = PreviewHTML.page(for: try MIDISummary(data: file([named])), fileName: "a&b.mid")
        XCTAssertTrue(html.contains("&lt;b&gt;"))
        XCTAssertTrue(html.contains("a&amp;b.mid"))
    }

    // MARK: - Building MIDI files

    /// 96 ticks per beat, so a delta of 0x60 is one beat.
    private func file(_ tracks: [[UInt8]]) -> Data {
        Data([0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 1, 0, UInt8(tracks.count), 0, 96] + tracks.joined())
    }

    private func track(_ events: [UInt8]) -> [UInt8] {
        let body = events + [0x00, 0xFF, 0x2F, 0x00]
        return [0x4D, 0x54, 0x72, 0x6B, 0, 0, 0, UInt8(body.count)] + body
    }
}
