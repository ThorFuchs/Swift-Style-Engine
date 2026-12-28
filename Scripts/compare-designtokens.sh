#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# The DesignTokens compatibility facade against Swift-DesignTokens 0.3.0, as recorded in
# Golden/DesignTokens-0.3.0 (tests, public symbols, digests of the resources):
#   1. the record itself is unchanged;
#   2. the 0.3.0 test files, unchanged, against the facade (FontResolution on, Fonts 0.3.x) in a temporary
#      package;
#   3. both public APIs, with what the facade adds and what it lacks;
#   4. the four bundled JSON resources by SHA-256.
# Usage: compare-designtokens.sh <work directory>
set -euo pipefail
work=$(mkdir -p "$1" && cd "$1" && pwd)
styles=$(cd "$(dirname "$0")/.." && pwd)
legacy="$styles/Golden/DesignTokens-0.3.0"
legacy_count=11  # what 0.3.0 ran on its own

digests() { if command -v sha256sum > /dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

echo "== 1. the record of Swift-DesignTokens 0.3.0"
(cd "$legacy" && digests -c SHA256SUMS)

echo "== 2. the 0.3.0 tests against the facade"
contract="$work/contract"
rm -rf "$contract" && mkdir -p "$contract/Tests/ContractTests"
cp "$legacy"/Tests/*.swift "$contract/Tests/ContractTests/"
cat > "$contract/Package.swift" <<MANIFEST
// swift-tools-version: 6.1
import PackageDescription
let package = Package(
    name: "FacadeContract",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "$styles", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", "0.3.1"..<"0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.0"),
        // The recorded tests list the font catalogues they were qualified with; the last is that of Fonts 0.3.x.
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", "0.3.1"..<"0.4.0"),
    ],
    targets: [.testTarget(name: "ContractTests", dependencies: [
        .product(name: "Fonts", package: "Swift-Fonts"),
        .product(name: "DesignTokens", package: "Swift-Style-Engine"),
        .product(name: "Typography", package: "Swift-Typography"),
        .product(name: "ColorKit", package: "Swift-Color"),
    ])],
    swiftLanguageModes: [.v6]
)
MANIFEST
# The legacy tests use `@testable import DesignTokens`; the facade is checked through its public API.
sed -i.orig 's/^@testable import DesignTokens/import DesignTokens/' "$contract"/Tests/ContractTests/*.swift
rm -f "$contract"/Tests/ContractTests/*.orig
swift test --package-path "$contract" --scratch-path "$work/facade" 2>&1 | tee "$work/facade.log" | grep -E "Test run with|error:|✘" || true
grep -q "Test run with .* passed" "$work/facade.log"
facade_count=$(grep -oE "Test run with [0-9]+ tests" "$work/facade.log" | tail -1 | grep -oE "[0-9]+")
echo "0.3.0: $legacy_count tests; facade: $facade_count tests"
[ "$legacy_count" = "$facade_count" ]

echo "== 3. public API"
swift build --traits FontResolution --package-path "$styles" --scratch-path "$work/styles" --target DesignTokens \
  -Xswiftc -emit-symbol-graph -Xswiftc -emit-symbol-graph-dir -Xswiftc "$work/symbols-facade" > /dev/null
python3 "$styles/Scripts/compare-symbols.py" "$legacy/public-symbols.json" "$work/symbols-facade"

echo "== 4. resources"
checked=0
while read -r expected name; do
  ours="$styles/Sources/DesignTokensCore/TokenData/$name"
  [ -f "$ours" ] || ours="$styles/Sources/DesignTokens/TokenData/$name"
  actual=$(digests "$ours" | cut -d' ' -f1)
  [ "$actual" = "$expected" ] || { echo "DIFFERENT $name: $actual, 0.3.0 has $expected"; exit 1; }
  echo "same  $name  ${actual:0:16}"
  checked=$((checked + 1))
done < "$legacy/resources.sha256"
[ "$checked" = 4 ]
