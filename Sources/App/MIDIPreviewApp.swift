import SwiftUI

/// macOS only loads Quick Look extensions that ship inside an app, so this app exists to carry one.
@main
struct MIDIPreviewApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Text("MIDI Preview is installed").font(.headline)
                Text("Select a MIDI file in Finder and press Space.").foregroundStyle(.secondary)
            }
            .padding(40)
        }
        .windowResizability(.contentSize)
    }
}
