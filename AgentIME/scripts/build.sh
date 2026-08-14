#!/usr/bin/env bash
# Build Code IME (universal when possible) + CLI — compatibility build
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
DIST="$REPO/dist"
APP="$DIST/Code.app"
MACOS="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"
SDK="$(xcrun --show-sdk-path)"
MIN_OS="13.0"
ENTITLEMENTS="$ROOT/Resources/Code.entitlements"

# Prefer universal; fall back to host arch
HOST_ARCH="$(uname -m)"
ARCHS=("arm64")
if [[ "$HOST_ARCH" == "arm64" ]] && xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1; then
  # Try x86_64 slice for Intel Macs under Rosetta / dual
  ARCHS=("arm64" "x86_64")
fi

cd "$ROOT"
mkdir -p "$MACOS" "$RES" "$DIST/bin" "$DIST/build"

compile_slice() {
  local arch="$1"
  local out="$2"
  local kind="$3" # cli | ime
  local target="${arch}-apple-macosx${MIN_OS}"
  if [[ "$kind" == "cli" ]]; then
    swiftc -O -target "$target" -sdk "$SDK" \
      -o "$out" \
      Sources/AgentIMECore/*.swift \
      Sources/agentime-cli/main.swift
  else
    swiftc -O -target "$target" -sdk "$SDK" \
      -module-name Code \
      -framework AppKit \
      -framework InputMethodKit \
      -o "$out" \
      Sources/AgentIMECore/*.swift \
      Sources/AgentIMEApp/*.swift
  fi
}

echo "==> compile CLI slices: ${ARCHS[*]}"
CLI_SLICES=()
for arch in "${ARCHS[@]}"; do
  slice="$DIST/build/agentime.$arch"
  if compile_slice "$arch" "$slice" cli; then
    CLI_SLICES+=("$slice")
    echo "  CLI $arch OK"
  else
    echo "  CLI $arch SKIP (toolchain may lack slice)"
  fi
done
[[ ${#CLI_SLICES[@]} -ge 1 ]] || { echo "CLI build failed"; exit 1; }
if [[ ${#CLI_SLICES[@]} -eq 1 ]]; then
  cp -f "${CLI_SLICES[0]}" "$DIST/bin/agentime"
else
  lipo -create -output "$DIST/bin/agentime" "${CLI_SLICES[@]}"
fi

echo "==> compile IME slices: ${ARCHS[*]}"
IME_SLICES=()
for arch in "${ARCHS[@]}"; do
  slice="$DIST/build/Code.$arch"
  if compile_slice "$arch" "$slice" ime; then
    IME_SLICES+=("$slice")
    echo "  IME $arch OK"
  else
    echo "  IME $arch SKIP"
  fi
done
[[ ${#IME_SLICES[@]} -ge 1 ]] || { echo "IME build failed"; exit 1; }
if [[ ${#IME_SLICES[@]} -eq 1 ]]; then
  cp -f "${IME_SLICES[0]}" "$MACOS/Code"
else
  lipo -create -output "$MACOS/Code" "${IME_SLICES[@]}"
fi

cp -f Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

mkdir -p "$RES/pinyin" "$DIST/share/pinyin" "$RES/zh-Hans.lproj" "$RES/en.lproj"

echo "==> pack lexicon (LZFSE + AES-GCM → words.lex)"
PACK_SWIFT="$DIST/PackLexicon.swift"
cat > "$PACK_SWIFT" <<'EOF'
import Foundation
import Compression
import CryptoKit

enum LexiconCodec {
    static let keyMaterial: [UInt8] = [
        0x43, 0x6F, 0x64, 0x65, 0x49, 0x4D, 0x45, 0x2D,
        0x6C, 0x65, 0x78, 0x2D, 0x76, 0x31, 0x2D, 0x6B,
        0x39, 0x71, 0x32, 0x77, 0x65, 0x38, 0x72, 0x74,
        0x37, 0x79, 0x75, 0x31, 0x6F, 0x70, 0x33, 0x61,
    ]
    static func pack(tsvData: Data) throws -> Data {
        let dstSize = tsvData.count + 4096
        var dst = Data(count: dstSize)
        let written = dst.withUnsafeMutableBytes { dstPtr -> Int in
            tsvData.withUnsafeBytes { srcPtr -> Int in
                guard let s = srcPtr.bindMemory(to: UInt8.self).baseAddress,
                      let d = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return -1 }
                return compression_encode_buffer(d, dstSize, s, tsvData.count, nil, COMPRESSION_LZFSE)
            }
        }
        guard written > 0 else { throw NSError(domain: "pack", code: 1) }
        let compressed = dst.prefix(written)
        let key = SymmetricKey(data: Data(keyMaterial))
        let sealed = try AES.GCM.seal(Data(compressed), using: key)
        guard let combined = sealed.combined else { throw NSError(domain: "pack", code: 2) }
        var out = Data("CLEX".utf8)
        out.append(1)
        out.append(combined)
        return out
    }
}

let src = URL(fileURLWithPath: CommandLine.arguments[1])
let dst = URL(fileURLWithPath: CommandLine.arguments[2])
let data = try Data(contentsOf: src)
let packed = try LexiconCodec.pack(tsvData: data)
try packed.write(to: dst)
print("packed \(data.count) → \(packed.count) bytes")
EOF
swiftc -O -target "arm64-apple-macosx${MIN_OS}" -sdk "$SDK" \
  -o "$DIST/PackLexicon" "$PACK_SWIFT"
"$DIST/PackLexicon" "$ROOT/Resources/pinyin/words.tsv" "$RES/pinyin/words.lex"
cp -f "$RES/pinyin/words.lex" "$DIST/share/pinyin/words.lex"
rm -f "$RES/pinyin/words.tsv" "$DIST/share/pinyin/words.tsv"
# Do NOT ship plaintext words.tsv inside the app bundle
cp -f Resources/pinyin/custom.tsv "$RES/pinyin/custom.tsv"
cp -f Resources/pinyin/custom.tsv "$DIST/share/pinyin/custom.tsv"
cp -f Resources/zh-Hans.lproj/InfoPlist.strings "$RES/zh-Hans.lproj/InfoPlist.strings"
cp -f Resources/en.lproj/InfoPlist.strings "$RES/en.lproj/InfoPlist.strings"
cp -f "$ENTITLEMENTS" "$RES/Code.entitlements"
rm -f "$DIST/PackLexicon" "$PACK_SWIFT"

echo "==> icon C (template: light/dark 自适应)"
ICON_SWIFT="$DIST/MakeIcon.swift"
cat > "$ICON_SWIFT" <<'EOF'
import AppKit
func makeIcon(size: CGFloat, inverted: Bool) -> NSImage {
  let s = NSSize(width: size, height: size)
  let img = NSImage(size: s)
  img.lockFocus()
  NSColor.clear.set()
  NSBezierPath(rect: NSRect(origin: .zero, size: s)).fill()
  // Template: black glyph; system tints for menu bar light/dark
  let color = inverted ? NSColor.white : NSColor.black
  let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: size * 0.72, weight: .bold),
    .foregroundColor: color
  ]
  let text = "C" as NSString
  let t = text.size(withAttributes: attrs)
  text.draw(at: NSPoint(x: (size - t.width) / 2, y: (size - t.height) / 2 - size * 0.04), withAttributes: attrs)
  img.unlockFocus()
  img.isTemplate = !inverted
  return img
}
let out = CommandLine.arguments[1]
let light = makeIcon(size: 32, inverted: false)
try light.tiffRepresentation!.write(to: URL(fileURLWithPath: out))
// Also write a white variant for apps that don't honor template
let darkOut = (out as NSString).deletingLastPathComponent + "/icon-dark.tiff"
let dark = makeIcon(size: 32, inverted: true)
try dark.tiffRepresentation!.write(to: URL(fileURLWithPath: darkOut))
EOF
swiftc -target "arm64-apple-macosx${MIN_OS}" -sdk "$SDK" -framework AppKit -o "$DIST/MakeIcon" "$ICON_SWIFT"
"$DIST/MakeIcon" "$RES/icon.tiff"
# Prefer template icon for menu (macOS 自动适配深浅色)
cp -f "$RES/icon.tiff" "$RES/icon-menu.tiff"
rm -f "$DIST/MakeIcon" "$ICON_SWIFT"

echo "==> codesign (adhoc; sandbox off for local enable)"
codesign --force --deep --sign - --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --verbose=2 "$APP" 2>&1 | tail -5 || true
xattr -cr "$APP" 2>/dev/null || true

echo "==> arch"
lipo -info "$MACOS/Code" || file "$MACOS/Code"
lipo -info "$DIST/bin/agentime" || file "$DIST/bin/agentime"

rm -rf "$DIST/AgentIME.app"
echo "OK: $APP"
echo "CLI: $DIST/bin/agentime"
echo "min macOS: $MIN_OS | sandbox: off(local) | UIDesignRequiresCompatibility: on"
