# finder-previews

A macOS Quick Look extension for MIDI files. Select a `.mid` file in Finder, press Space, and see what's in it without opening a music app.

The preview shows:

- the number of tracks and notes, the length, the tempo and the time signature
- each track's name, channel, instrument family, note count, pitch range and most-used notes
- a small piano roll for each track, all on the same timeline

It doesn't play the file. Middle C is shown as C4.

## Install

You need macOS 13 or later and Xcode. There is no prebuilt download.

```sh
git clone https://github.com/mherod/finder-previews.git
cd finder-previews
./build.sh install
```

This builds `MIDI Preview.app`, copies it to `~/Applications` and turns the extension on. The app only exists to carry the extension, because macOS doesn't load Quick Look extensions any other way. You don't need to open it.

If the preview doesn't appear, check that MIDI Preview is on in System Settings, in the Quick Look section of Login Items & Extensions.

To uninstall, delete `MIDI Preview.app` from `~/Applications`.

## Develop

```sh
swift test    # test the MIDI parser and the generated page
./build.sh    # build into build/ without installing
```

| Path | Contents |
| --- | --- |
| `Sources/MIDICore` | The MIDI parser and the HTML it is turned into |
| `Sources/Extension` | The Quick Look extension |
| `Sources/App` | The app that carries the extension |
| `Support` | Info.plist files and the extension's sandbox entitlements |

The build is signed for your own Mac only. Sharing a built copy would need a Developer ID signature and notarization.
