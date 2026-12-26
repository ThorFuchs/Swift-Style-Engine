#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Resolves and builds the packages that draw with Swift-Styles against a chosen set of versions. Candidates get
# their tag only in copies of the repositories in the work directory. SwiftPM reads those as mirrors, so every
# requirement is resolved by version, as in an app. Nothing outside the work directory changes.
#
#   check-consumers.sh mirrors <released|baseline|candidate> <work directory>
#       released    the newest public tags, without Swift-Styles 1.0.0
#       baseline    the same with the candidates of the two engines
#       candidate   the same with Swift-Styles 1.0.0 as well
#   check-consumers.sh use <state> <work directory> <package directory>   the package takes those mirrors
#   check-consumers.sh draw <state> <work directory>                      client 17, into <work directory>/<state>/drawings
#   check-consumers.sh suite <state> <work directory> <package> <commit or tag>   that package's own tests; failed ones
#       go to <work directory>/<state>/<package>.failed
#
# Then Scripts/compare-consumers.py compares two states. The commits of the candidates come from the environment. A
# version that has a public tag is taken from it instead.
set -euo pipefail
styles=$(cd "$(dirname "$0")/.." && pwd)
github=https://github.com/ThorFuchs
: "${STYLES_CANDIDATE:=$(git -C "$styles" rev-parse HEAD)}"
: "${DIAGRAM_ENGINE_CANDIDATE:=d706c3453b7be794c4aa5f2eb4c80de9fdc1f5b7}"
: "${MARKDOWN_ENGINE_CANDIDATE:=2d3c7b9d379ea4f31b84220d153f512edb7a0f48}"
command=${1:-}; state=${2:-}
case "$state" in released | baseline | candidate) ;; *) sed -n '3,18s/^# \{0,1\}//p' "$0"; exit 2 ;; esac
work=$(mkdir -p "$3" && cd "$3" && pwd)
mirrors="$work/$state/mirrors"

mirror() { # package, version, commit of the candidate or nothing
  local copy="$mirrors/$1"
  git clone --quiet --bare "$github/$1.git" "$copy"
  if [ -n "$3" ] && ! git -C "$copy" rev-parse --quiet --verify "refs/tags/$2" > /dev/null; then
    git -C "$copy" cat-file -e "$3^{commit}" 2> /dev/null || git -C "$copy" fetch --quiet origin "$3"
    git -C "$copy" tag "$2" "$3"
    echo "$1 $2 is the candidate $3"
  fi
}

case "$command" in
mirrors)
  rm -rf "$mirrors" && mkdir -p "$mirrors"
  engine=""; markdown=""; new=""
  [ "$state" = released ] || { engine=$DIAGRAM_ENGINE_CANDIDATE; markdown=$MARKDOWN_ENGINE_CANDIDATE; }
  [ "$state" != candidate ] || new=$STYLES_CANDIDATE
  mirror Swift-Styles 1.0.0 "$new"
  # Without the candidate the newest Swift-Styles is the last 0.x, also once 1.0.0 is public.
  if [ -z "$new" ]; then
    for tag in $(git -C "$mirrors/Swift-Styles" tag -l '[1-9]*'); do git -C "$mirrors/Swift-Styles" tag -d "$tag"; done
  fi
  mirror Swift-Diagram-Engine 0.12.0 "$engine"
  mirror Swift-Markdown-Engine 0.5.1 "$markdown"
  ;;
use)
  cd "$4"
  for package in Swift-Styles Swift-Diagram-Engine Swift-Markdown-Engine; do
    [ "$(basename "$PWD")" = "$package" ] || swift package config set-mirror \
      --original "$github/$package.git" --mirror "file://$mirrors/$package"
  done
  rm -f Package.resolved
  # SwiftPM prints the reason when versions don't fit together.
  swift package resolve
  python3 - <<'PY'
import json
print("resolved versions")
for pin in sorted(json.load(open("Package.resolved"))["pins"], key=lambda pin: pin["identity"]):
    print(f'  {pin["identity"]} {pin["state"].get("version", "-")} {pin["state"]["revision"][:12]}')
PY
  ;;
draw)
  client="$work/$state/StableConsumers"
  rm -rf "$client" "$work/$state/drawings" && mkdir -p "$client"
  # Outside this checkout, so that nothing is taken from it by path.
  cp -R "$styles/Clients/17-StableConsumers/." "$client/"
  rm -rf "$client/.build" "$client/.swiftpm"
  "$0" use "$state" "$work" "$client" | tee "$work/$state/versions.txt"
  swift run --package-path "$client" stable-consumers "$styles/Examples/Petrol" "$work/$state/drawings"
  ;;
suite)
  package=$4
  copy="$work/$state/suites/$package"
  rm -rf "$copy" && mkdir -p "$(dirname "$copy")"
  git clone --quiet "$github/$package.git" "$copy"
  git -C "$copy" cat-file -e "$5^{commit}" 2> /dev/null || git -C "$copy" fetch --quiet origin "$5"
  git -C "$copy" checkout --quiet --detach "$5"
  "$0" use "$state" "$work" "$copy" | tee "$work/$state/$package.versions.txt"
  (cd "$copy" && swift build --build-tests) > "$work/$state/$package.build.log" 2>&1 || {
    tail -n 60 "$work/$state/$package.build.log"
    echo "$package does not build with $state"
    exit 1
  }
  result=0
  (cd "$copy" && swift test) > "$work/$state/$package.test.log" 2>&1 || result=$?
  # Names only: messages carry times and paths.
  { grep -aE '(✘|􀢄) +Test ' "$work/$state/$package.test.log" | grep -a ' failed after ' | sed -E 's/.*Test (.*) failed after .*/\1/'
    grep -aE "Test Case '.*' failed" "$work/$state/$package.test.log" | sed -E "s/.*Test Case '([^']*)' failed.*/\1/"
  } | sort -u > "$work/$state/$package.failed" || true
  grep -aE 'Test run with [1-9]|Executed [1-9][0-9]* tests?' "$work/$state/$package.test.log" | sort -u || { echo "no test ran"; exit 1; }
  echo "$package with $state: swift test ended with $result, $(wc -l < "$work/$state/$package.failed" | tr -d ' ') tests failed"
  ;;
*) sed -n '3,18s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
