#!/bin/bash
# Usage: ./build.sh            build into build/
#        ./build.sh install    build, then install to ~/Applications and turn the preview on
set -euo pipefail
cd "$(dirname "$0")"

APP="build/MIDI Preview.app"
EXTENSION="$APP/Contents/PlugIns/MIDIPreviewExtension.appex"
SWIFTC=(xcrun --sdk macosx swiftc -O -parse-as-library -target "$(uname -m)-apple-macos13.0")

mkdir -p "$APP/Contents/MacOS" "$EXTENSION/Contents/MacOS"
cp Support/App-Info.plist "$APP/Contents/Info.plist"
cp Support/Extension-Info.plist "$EXTENSION/Contents/Info.plist"

"${SWIFTC[@]}" -module-name MIDIPreview \
  Sources/App/*.swift -o "$APP/Contents/MacOS/MIDIPreview"

# Extensions have no main(): the system enters through NSExtensionMain.
"${SWIFTC[@]}" -module-name MIDIPreviewExtension -application-extension \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/MIDICore/*.swift Sources/Extension/*.swift \
  -o "$EXTENSION/Contents/MacOS/MIDIPreviewExtension"

# Ad hoc signatures only work on this Mac. macOS ignores extensions that aren't sandboxed.
codesign --force --sign - --entitlements Support/Extension.entitlements "$EXTENSION"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  INSTALLED="$HOME/Applications/MIDI Preview.app"
  mkdir -p "$HOME/Applications"
  ditto "$APP" "$INSTALLED"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED"
  pluginkit -a "$INSTALLED/Contents/PlugIns/MIDIPreviewExtension.appex"
  pluginkit -e use -i local.midi-preview.extension
  qlmanage -r >/dev/null 2>&1
  echo "Installed $INSTALLED"
fi
