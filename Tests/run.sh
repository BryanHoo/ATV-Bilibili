#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  BilibiliLive/AccountStore.swift BilibiliLive/Extensions/Array+..swift BilibiliLive/Extensions/Data+Binary.swift BilibiliLive/Component/Player/SidxParseUtil.swift BilibiliLive/Component/Player/MediaRangeTransport.swift BilibiliLive/Component/Player/MediaDownloadBudget.swift BilibiliLive/Component/Player/MediaBytePipe.swift \
  BilibiliLive/Request/RequestError.swift BilibiliLive/Request/BiliResponse.swift BilibiliLive/Request/UpSpaceListData.swift BilibiliLive/Module/Live/LiveLineQueue.swift BilibiliLive/Component/Player/StreamMenuFormatting.swift \
  BilibiliLive/Module/Live/LiveWSHeader.swift BilibiliLive/Component/Video/MaskProvider/MaskData.swift \
  BilibiliLive/Module/ViewController/FeaturedContentSafetyFilter.swift BilibiliLive/Extensions/String.swift \
  BilibiliLive/Component/Video/VideoSequenceProvider.swift BilibiliLive/Component/Video/WatchProgress.swift BilibiliLive/Extensions/URL+VideoCover.swift \
  BilibiliLive/Extensions/TimeInterval+Extension.swift Tests/CoreTests.swift -o "$build/CoreTests"
"$build/CoreTests"
