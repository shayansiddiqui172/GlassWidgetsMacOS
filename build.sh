#!/bin/zsh
# Build Glass Widgets with xcodebuild and install it to ~/Applications.
# Requires: full Xcode (not just Command Line Tools) with your Apple ID added in
# Xcode > Settings > Accounts.
set -euo pipefail
cd "${0:A:h}"

TEAM=$(cat Config/Signing.local.xcconfig 2>/dev/null | grep -E '^DEVELOPMENT_TEAM *=' | sed 's/.*= *//' | tr -d ' ' || true)
if [[ -z "$TEAM" ]]; then
  # Derive the Team ID (certificate OU) from the first Apple Development identity.
  SHA=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
  if [[ -n "${SHA:-}" ]]; then
    TEAM=$(security find-certificate -a -Z -p -c "Apple Development" | awk -v s="$SHA" '
      /^SHA-1 hash:/{keep=($3==s)} keep' | openssl x509 -noout -subject -nameopt multiline 2>/dev/null |
      awk -F'= ' '/organizationalUnitName/{print $2; exit}')
  fi
fi
[[ -n "$TEAM" ]] || { echo "Set DEVELOPMENT_TEAM in Config/Signing.local.xcconfig (Xcode > Settings > Accounts)."; exit 1; }
echo "Using team $TEAM"

# The Xcode project is generated from project.yml (it is not committed).
command -v xcodegen >/dev/null || { echo "Install XcodeGen first: brew install xcodegen"; exit 1; }
xcodegen generate --quiet
xcodebuild -project GlassWidgets.xcodeproj -scheme GlassWidgets -configuration Release \
  -derivedDataPath build -destination 'platform=macOS,arch=arm64' -allowProvisioningUpdates -quiet \
  DEVELOPMENT_TEAM="$TEAM" build

APP="build/Build/Products/Release/Glass Widgets.app"
mkdir -p ~/Applications
rm -rf ~/Applications/"Glass Widgets.app"
cp -R "$APP" ~/Applications/
codesign --verify --deep --strict ~/Applications/"Glass Widgets.app" && echo "Signature OK"
open ~/Applications/"Glass Widgets.app"
echo "Installed to ~/Applications/Glass Widgets.app"
