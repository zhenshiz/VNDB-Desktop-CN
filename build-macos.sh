#!/bin/bash
# Run on macOS with Xcode Command Line Tools. Both the Swift host and Node are universal.
set -euo pipefail
cd "$(dirname "$0")"
case "$*" in
  ""|--sample) ;;
  *) echo 'Usage: ./build-macos.sh [--sample]' >&2; exit 2 ;;
esac

cache="$PWD/build/macos/cache"
mkdir -p "$cache" dist
stage="$(mktemp -d "$PWD/build/macos/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="VNDB Desktop CN.app"
contents="$stage/$app/Contents"
resources="$contents/Resources"
service="$resources/service-v5"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$service/data" "$service/tools"

# Pinned official archives from https://nodejs.org/dist/v22.23.2/SHASUMS256.txt
node_version=v22.23.2
prepare_node() {
  local name="node-$node_version-darwin-$1"
  local file="$cache/$name.tar.gz"
  if [[ ! -f "$file" ]] || [[ "$(shasum -a 256 "$file" | cut -d' ' -f1)" != "$2" ]]; then
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 300 \
      "https://nodejs.org/dist/$node_version/$name.tar.gz" -o "$stage/$name.tar.gz"
    [[ "$(shasum -a 256 "$stage/$name.tar.gz" | cut -d' ' -f1)" == "$2" ]] || {
      echo "SHA-256 mismatch: $name" >&2; exit 1;
    }
    mv "$stage/$name.tar.gz" "$file"
  fi
  tar -xzf "$file" -C "$stage" "$name/bin/node" "$name/LICENSE"
}
prepare_node arm64 61130f394c1630d211dd50aecc4353d379480f36d3ac913cd85dbba1aed585c6
prepare_node x64 58e99022c2ff89395576cc7fd4d98cea24bb68081475d5f88b801ee8729fb026
node="$contents/Helpers/node"
lipo -create "$stage"/node-*/bin/node -output "$node"
codesign --force --sign - "$node"
cp "$stage/node-$node_version-darwin-arm64/LICENSE" "$resources/Node-LICENSE.txt"
cp LICENSE "$resources/LICENSE"

# Copy only application resources. Never include profiles, local logs, or download caches.
cp service-v5/{bridge.cjs,server.js,package.json} "$service/"
cp -R service-v5/{public,src} "$service/"
cp service-v5/tools/top-tags.json "$service/tools/"
cp service-v5/data/{aliases,extscores-snapshot,glossary,reading-tag-labels}.json "$service/data/"
if [[ "$*" == --sample ]]; then
  cp service-v5/data/{catalog-sample.jsonl,tags.json,home-top.json} "$service/data/"
else
  "$node" macos/prepare-catalog.mjs "$cache" "$service/data"
fi
version="$("$node" -p "require('./service-v5/version.json').appVersion")"
"$node" -e '
  const version = require("./service-v5/version.json");
  version.repo = "zhenshiz/VNDB-Desktop-CN";
  version.shellVersion = "1.0.0";
  version.builtAt = new Date().toISOString();
  console.log(JSON.stringify(version, null, 2));
' > "$service/version.json"
cp macos/Info.plist "$contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$contents/Info.plist"
plutil -lint "$contents/Info.plist"

icons="$stage/AppIcon.iconset"
mkdir "$icons"
sips -s format png desktop-src/vndb-app-icon.ico --out "$stage/icon.png" >/dev/null
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$stage/icon.png" --out "$icons/icon_${size}x$size.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$stage/icon.png" --out "$icons/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/AppIcon.icns"

for arch in arm64 x86_64; do
  xcrun swiftc -O -target "$arch-apple-macosx13.0" macos/*.swift -o "$stage/VNDBDesktop-$arch"
done
lipo -create "$stage"/VNDBDesktop-* -output "$contents/MacOS/VNDBDesktop"
codesign --force --sign - "$stage/$app"
codesign --verify --deep --strict --verbose=2 "$stage/$app"

suffix=""
if [[ "$*" == --sample ]]; then suffix="-sample"; fi
archive="VNDB-Desktop-CN-v$version-macOS-universal$suffix.zip"
ditto -c -k --keepParent --norsrc "$stage/$app" "$stage/$archive"
if [[ -e "dist/$app" ]]; then mv "dist/$app" "$stage/old.app"; fi
mv "$stage/$app" "$stage/$archive" dist/
(cd dist && shasum -a 256 "$archive" > "$archive.sha256")
printf '已构建 dist/%s 和 dist/%s\n' "$app" "$archive"
