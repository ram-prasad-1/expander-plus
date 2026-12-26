#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="Expander Plus Local Signing"
KEYCHAIN="$HOME/Library/Keychains/expander-plus-signing.keychain-db"
KEYCHAIN_PASSWORD="expander-plus"
BUNDLE_ID="com.expanderplus.app"
APP="build/ExpanderPlus.app"

# A stable self-signed identity keeps the Accessibility grant across rebuilds.
ensure_identity() {
  if [[ ! -f "$KEYCHAIN" ]]; then
    local tmp
    tmp="$(mktemp -d)"
    cat > "$tmp/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -config "$tmp/cert.cnf" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
      -out "$tmp/identity.p12" -passout pass:expander -name "$IDENTITY"
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
    security set-keychain-settings "$KEYCHAIN"
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
    security import "$tmp/identity.p12" -k "$KEYCHAIN" -P expander -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
    rm -rf "$tmp"
  fi
  local existing
  existing=("${(@f)$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')}")
  if [[ ! " ${existing[*]} " == *" $KEYCHAIN "* ]]; then
    security list-keychains -d user -s "${existing[@]}" "$KEYCHAIN"
  fi
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
}

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/ExpanderPlus"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/ExpanderPlus"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>Expander Plus</string>
  <key>CFBundleDisplayName</key><string>Expander Plus</string>
  <key>CFBundleExecutable</key><string>ExpanderPlus</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
</dict>
</plist>
PLIST

if ensure_identity && codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" --identifier "$BUNDLE_ID" "$APP"; then
  echo "Signed with '$IDENTITY'"
else
  echo "Self-signed identity unavailable: using ad hoc signing (Accessibility must be re-granted after each rebuild)"
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
fi

INSTALLED="$HOME/Applications/ExpanderPlus.app"
mkdir -p "$HOME/Applications"
rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
echo "Built $APP and installed $INSTALLED"
