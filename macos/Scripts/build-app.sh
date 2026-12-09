#!/usr/bin/env bash
set -euo pipefail

macos_dir="$(cd "$(dirname "$0")/.." && pwd)"
configuration="${1:-release}"
case "$configuration" in
  release|debug) ;;
  *) echo "Usage: $0 [release|debug]" >&2; exit 2 ;;
esac

dev_dir="$(xcode-select -p)"
shadow_dir=""
cleanup() {
  if [[ -n "$shadow_dir" && -d "$shadow_dir" ]]; then
    rm -rf "$shadow_dir"
  fi
}
trap cleanup EXIT

# Work around macOS 14->15 CommandLineTools upgrade leftovers (stale module.modulemap / private.swiftinterface).
if [[ -f "$dev_dir/usr/include/swift/module.modulemap" && -f "$dev_dir/usr/include/swift/bridging.modulemap" ]]; then
  shadow_dir="$(mktemp -d "${TMPDIR:-/tmp}/lethe-clt.XXXXXX")"
  for entry in "$dev_dir"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "usr" ]]; then
      ln -s "$entry" "$shadow_dir/$name"
    fi
  done
  mkdir -p "$shadow_dir/usr/bin" "$shadow_dir/usr/include/swift" "$shadow_dir/usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule"
  for entry in "$dev_dir/usr"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "bin" && "$name" != "include" && "$name" != "lib" ]]; then
      ln -s "$entry" "$shadow_dir/usr/$name"
    fi
  done
  for entry in "$dev_dir/usr/bin"/*; do
    name="$(basename "$entry")"
    if [[ "$name" == swift* ]]; then
      cp -c "$entry" "$shadow_dir/usr/bin/$name"
    else
      ln -s "$entry" "$shadow_dir/usr/bin/$name"
    fi
  done
  for entry in "$dev_dir/usr/include"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "swift" ]]; then
      ln -s "$entry" "$shadow_dir/usr/include/$name"
    fi
  done
  for entry in "$dev_dir/usr/include/swift"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "module.modulemap" ]]; then
      ln -s "$entry" "$shadow_dir/usr/include/swift/$name"
    fi
  done
  for entry in "$dev_dir/usr/lib"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "swift" ]]; then
      ln -s "$entry" "$shadow_dir/usr/lib/$name"
    fi
  done
  mkdir -p "$shadow_dir/usr/lib/swift/pm/ManifestAPI"
  for entry in "$dev_dir/usr/lib/swift"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "pm" ]]; then
      ln -s "$entry" "$shadow_dir/usr/lib/swift/$name"
    fi
  done
  for entry in "$dev_dir/usr/lib/swift/pm"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "ManifestAPI" ]]; then
      ln -s "$entry" "$shadow_dir/usr/lib/swift/pm/$name"
    fi
  done
  for entry in "$dev_dir/usr/lib/swift/pm/ManifestAPI"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != "PackageDescription.swiftmodule" ]]; then
      ln -s "$entry" "$shadow_dir/usr/lib/swift/pm/ManifestAPI/$name"
    fi
  done
  for entry in "$dev_dir/usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule"/*; do
    name="$(basename "$entry")"
    if [[ "$name" != *.private.swiftinterface ]]; then
      ln -s "$entry" "$shadow_dir/usr/lib/swift/pm/ManifestAPI/PackageDescription.swiftmodule/$name"
    fi
  done
  export PATH="$shadow_dir/usr/bin:$PATH"
  export SDKROOT="$dev_dir/SDKs/MacOSX.sdk"
  swift_bin="$shadow_dir/usr/bin/swift"
else
  swift_bin="swift"
fi

"$swift_bin" build --package-path "$macos_dir" --configuration "$configuration"
bin_dir="$("$swift_bin" build --package-path "$macos_dir" --configuration "$configuration" --show-bin-path)"
app="$macos_dir/dist/LethePush.app"
mkdir -p "$app/Contents/MacOS"
install -m 755 "$bin_dir/LethePushMac" "$app/Contents/MacOS/LethePushMac"
install -m 644 "$macos_dir/Resources/Info.plist" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "$app"
