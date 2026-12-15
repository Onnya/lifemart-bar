#!/bin/sh
# Build the classic app with older SDKs, including Live Activities when supported.
set -eu

cd "$(dirname "$0")/.."

# Never silently switch identities when a release signing key is missing.
case "${1:-}" in
    --adhoc) identity="-" ;;
    "")
        keychain="$HOME/Library/Keychains/login.keychain-db"
        identity=$(security find-identity -p codesigning "$keychain" |
            awk '/"LifemartBar Local Release"/ { print $2; exit }')
        if [ -z "$identity" ]; then
            echo "Run ./scripts/make-signing-cert.sh first or use ./scripts/bundle.sh --adhoc." >&2
            exit 1
        fi
        ;;
    *) echo "Usage: $0 [--adhoc]" >&2; exit 1 ;;
esac

live=0
if xcrun --sdk macosx --show-sdk-version | awk -F. '{ ok = $1 > 27 || ($1 == 27 && $2 >= 3) } END { exit !ok }'; then
    live=1
    swift build -c release -Xswiftc -DLIVE_ACTIVITIES
else
    swift build -c release
fi
bin=$(swift build -c release --show-bin-path)

app="build/LifemartBar.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/LifemartBar" "$app/Contents/MacOS/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>LifemartBar</string>
    <key>CFBundleIdentifier</key><string>io.github.onnya.lifemartbar</string>
    <key>CFBundleExecutable</key><string>LifemartBar</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.2.0</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

if [ "$live" = 1 ]; then
    info="$app/Contents/Info.plist"
    plutil -insert NSSupportsLiveActivities -bool true "$info"
    plutil -insert CFBundleURLTypes -json '[{"CFBundleURLSchemes":["lifemartbar"],"CFBundleURLName":"io.github.onnya.lifemartbar"}]' "$info"
    widget="$app/Contents/PlugIns/OrderWidget.appex"
    mkdir -p "$widget/Contents/MacOS"
    cp Widget/Info.plist "$widget/Contents/"
    # ExtensionFoundation must bootstrap before WidgetKit invokes the Swift entry point.
    xcrun --sdk macosx swiftc -target "$(uname -m)-apple-macosx27.3" \
        -application-extension -DLIVE_ACTIVITIES -Xlinker -e -Xlinker _NSExtensionMain \
        Sources/LifemartBar/OrderActivity.swift Widget/LiveWidget.swift \
        -o "$widget/Contents/MacOS/OrderWidget"
fi

sign() {
    if [ "$identity" = "-" ]; then
        codesign --force --sign - "$@"
    else
        codesign --force --keychain "$keychain" --sign "$identity" "$@"
    fi
}

if [ "$live" = 1 ]; then
    sign --entitlements Widget/Widget.entitlements "$widget"
fi
sign "$app"
codesign --verify --strict --deep "$app"
echo "Built $app"
