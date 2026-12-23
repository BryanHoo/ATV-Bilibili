#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  BilibiliLive/AccountStore.swift BilibiliLive/Extensions/Array+..swift BilibiliLive/Component/Player/SidxParseUtil.swift \
  Tests/CoreTests.swift -o "$build/CoreTests"
"$build/CoreTests"
