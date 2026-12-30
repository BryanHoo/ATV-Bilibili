#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

# 两版分别编译相应的 Swift 源文件。只在临时副本中访问私有查找逻辑，排除初始化和网络。
for version in 6cb3a83 worktree; do
  if [[ $version == worktree ]]; then
    lookup='urlsByHost[host]'
  else
    lookup='urlString(forHost: host).flatMap { URL(string: $0) }'
  fi
  for file in Keys Component/Player/{MediaRangeDownloader,MediaBytePipe,MediaRangeTransport,MediaDownloadBudget} \
              Extensions/Array+. Component/Video/VideoSequenceProvider Module/ViewController/FeedFlowModels \
              Module/ViewController/TVRecommendBrowserViewController; do
    target="$build/${file##*/}.swift"
    if [[ $version == worktree ]]; then
      cp "BilibiliLive/$file.swift" "$target"
    else
      git show "$version:BilibiliLive/$file.swift" > "$target"
    fi
  done
  # 保留真实分页入口，用预生成的固定数据代替网络、账号和 UI。
  sed -i '' -n '/^final class TVRecommendFeedFlowDataSource/,$p' "$build/TVRecommendBrowserViewController.swift"
  cat >>"$build/MediaRangeDownloader.swift" <<EOF

extension MediaRangeDownloader {
    func run(_ names: [String], repeats: Int) -> Int {
        var n = 0
        for i in 0..<repeats {
            let host = names[i % names.count]
            let url = $lookup
            n += url!.absoluteString.utf8.count
        }
        return n
    }
}
EOF
  cat >>"$build/MediaRangeDownloader.swift" <<'SWIFT'
@main enum Benchmark {
    static func main() async throws {
        for size in [1, 4, 8, 16] {
            let hosts = (0..<size).map { "edge-\($0).example.org" }
            let candidates = hosts.map { "https://\($0)/video/2026/12/30/10293102123-1-80281.m4s?expires=1234567890&source=test&token=" + String(repeating: "abcd1234", count: 48) }
            let d = MediaRangeDownloader(candidates: candidates, referer: "")
            let iterations = 8192
            var samples = [UInt64]()
            for _ in 0..<9 {
                let t = DispatchTime.now().uptimeNanoseconds
                let checksum = await d.run(hosts, repeats: iterations)
                samples.append(DispatchTime.now().uptimeNanoseconds - t)
                precondition(checksum == (0..<iterations).reduce(0) { $0 + candidates[$1 % size].utf8.count })
            }
            print(size, "hosts", samples.sorted()[4], "ns /", iterations, "lookups")
        }
        try await paging()
    }
}
SWIFT
  cat >> "$build/TVRecommendBrowserViewController.swift" <<'SWIFT'
import Foundation
struct ApiRequest {
    let mid: Int
    static func getToken() -> Self? { .init(mid: 1) }
}
extension FeedFlowItem {
    func toTVRecommendItem() -> FeedFlowItem? { self }
}
@MainActor struct WebRequest {
    static var pages: [[FeedFlowItem]] = []
    let item: [FeedFlowItem]
    static func requestTopFeedRecommend(pageIndex: Int, pageSize: Int = 12) async throws -> Self {
        .init(item: pages[pageIndex - 1])
    }
}
extension Benchmark {
    @MainActor static func paging() async throws {
        for i in 0..<2000 {
            WebRequest.pages.append((0..<12).map { FeedFlowItem(aid: i * 12 + $0 + 1, title: "test", ownerName: "", coverURL: nil) })
        }
        for pages in [10, 100, 500, 1000, 2000] {
            var samples = [UInt64]()
            for _ in 0..<5 {
                let subject = TVRecommendFeedFlowDataSource()
                var checksum = 0
                let start = DispatchTime.now().uptimeNanoseconds
                for _ in 0..<pages {
                    let result = try await subject.loadMoreItems(targetCount: 12, maxSourcePages: 3)
                    checksum += result.reduce(0) { $0 + $1.aid }
                }
                samples.append(DispatchTime.now().uptimeNanoseconds - start)
                let count = pages * 12
                precondition(checksum == count * (count + 1) / 2)
            }
            print(pages, "pages", samples.sorted()[2], "ns")
        }
    }
}
SWIFT
  swiftc -O -whole-module-optimization -swift-version 6 "$build"/*.swift -o "$build/$version"
done

for version in 6cb3a83 worktree; do
  echo "$version"
  "$build/$version"
done
