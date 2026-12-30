#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  BilibiliLive/{Keys,AccountStore,QRLoginFlow}.swift \
  BilibiliLive/Extensions/{Array+.,Data+Binary,Int,String,URL+VideoCover,TimeInterval+Extension}.swift \
  BilibiliLive/Component/Player/{MediaRangeDownloader,MediaRangeTransport,MediaDownloadBudget,MediaBytePipe}.swift \
  BilibiliLive/Component/Player/{BVideoUrlUtils,SidxParseUtil,StreamMenuFormatting}.swift \
  BilibiliLive/Component/Video/{MaskProvider/MaskData,VideoSequenceProvider,WatchProgress}.swift \
  BilibiliLive/Request/{BangumiInfo,DynamicFeedInfo,RequestError,BiliResponse,UpSpaceListData}.swift \
  BilibiliLive/Module/Live/{LiveLineQueue,LiveWSHeader}.swift \
  BilibiliLive/Module/ViewController/{FeaturedContentSafetyFilter,FeedFlowModels}.swift \
  Tests/{CoreTests,Properties}.swift -o "$build/CoreTests"
python3 Tests/RangeServer.py "$build/CoreTests"

# Z3 对 sat 也会返回零。每一条性质都必须得到 unsat，缺失、未知和反例均令测试失败。
if command -v z3 >/dev/null; then
  expected=$(grep -c '^(check-sat)' Tests/Invariants.smt2)
  z3 Tests/Invariants.smt2 | awk -v n="$expected" '
    $0 != "unsat" { print "第 " NR " 项证明未通过", $0; exit 1 }
    END { if (NR != n || !n) exit 1 }
  '
  echo "$expected 项整数不变量验证通过"
fi
