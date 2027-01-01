import Foundation

extension CoreTests {
    // 有限输入域逐一枚举，不依赖随机种子。每个前缀本身也是一种操作序列。
    private static func enumerate<T>(_ values: [T], depth: Int, prefix: [T] = [], check: ([T]) -> Void) {
        check(prefix)
        guard depth > 0 else { return }
        for value in values {
            enumerate(values, depth: depth - 1, prefix: prefix + [value], check: check)
        }
    }

    @MainActor
    static func checkSequences() async {
        // 0d1d9f9、7149e39。改变分页边界、标题或缺省 cid，顺序与首次出现的元数据均应保持一致。
        let pool = [PlayInfo(aid: 1), PlayInfo(aid: 1, cid: nil, title: "重命名"),
                    PlayInfo(aid: 1, cid: 2), PlayInfo(aid: 2), PlayInfo(aid: 1, epid: 2), PlayInfo(aid: 1, seasonId: 2)]
        enumerate(pool, depth: 4) { items in
            var expected = [PlayInfo]()
            func identity(_ item: PlayInfo) -> [Int] {
                [item.aid, item.cid ?? 0, item.epid ?? 0, item.seasonId ?? 0]
            }
            for item in items where !expected.contains(where: { identity($0) == identity(item) }) {
                expected.append(item)
            }
            for cut in 0...items.count {
                let queue = VideoSequenceProvider(seq: Array(items.prefix(cut)))
                queue.append(Array(items.dropFirst(cut)))
                queue.append(items)
                precondition(queue.playSeq == expected, "分页点 \(cut)，输入 \(items)")
                if cut < items.count {
                    let selected = VideoSequenceProvider(seq: items, currentIndex: cut)
                    precondition(selected.current().map(identity) == identity(items[cut]))
                }
            }
            let ids = items.map(\.aid)
            precondition(ids.uniqued() == ids.indices.filter { !ids[..<$0].contains(ids[$0]) }.map { ids[$0] })
        }
        for temporary in [true, false] {
            let provider = VideoSequenceProvider(seq: Array(pool.suffix(2)), currentIndex: 1)
            provider.onNeedMore = { [weak provider] in
                if temporary {
                    provider?.pushTemporary(pool[0])
                } else {
                    provider?.setCurrentIndex(0)
                    provider?.setCurrentIndex(1)
                }
                provider?.append([PlayInfo(aid: 3)])
            }
            let next = await provider.moveNext()
            precondition(next == nil && provider.current() == (temporary ? pool[0] : pool.last))
        }
    }

    static func checkStreams() {
        // c82d30f、624a956。自动切线每次永久排除一个 URL，手选只恢复目标。
        let urls = ["a", "b", "a", "c"]
        let lines = urls.map { LivePlayUrlInfo(formate: "fmp4", url: $0, current_qn: 80, codec_name: "hevc") }
        enumerate(["a", "b", "c", "unknown", ""], depth: 5) { actions in
            var queue = LiveLineQueue(lines)
            var model = ["a", "b", "c"]
            for action in actions {
                if action.isEmpty {
                    queue.failCurrent()
                    if !model.isEmpty { model.removeFirst() }
                } else {
                    queue.select(action)
                    if urls.contains(action) { model = [action] + model.filter { $0 != action } }
                }
            }
            for url in model {
                precondition(queue.current?.url == url, "切线操作 \(actions)")
                queue.failCurrent()
            }
            precondition(queue.current == nil && queue.candidates == lines)
        }

        // 5d8dd02、624a956。独立优先级表，覆盖同档回退、并列和超出画质上限。
        enumerate(["avc1", "hev1", "av01", "dvh1", "hvc1"], depth: 3) { codecs in
            for preferAVC in [false, true] {
                let ranks = preferAVC ? ["avc1": 3, "hev1": 2, "hvc1": 2, "dvh1": 2, "av01": 0]
                    : ["avc1": 1, "hev1": 2, "hvc1": 2, "dvh1": 3, "av01": 0]
                let input = codecs.enumerated().map { i, codec in
                    VODStreamCandidate(id: i == 2 ? 116 : 80, width: nil, height: nil, frameRate: nil,
                                       codecs: codec, bandwidth: 1000, fallbackDescription: nil, streamIndex: i)
                }
                let sorted = StreamMenuFormatting.sortVODStreams(input.reversed(), preferAvc: preferAVC)
                for limit in [64, 80, 116] {
                    let allowed = input.filter { $0.id <= limit }
                    let expected = (allowed.isEmpty ? input : allowed).max {
                        ($0.id, ranks[$0.codecs]!, -$0.streamIndex) < ($1.id, ranks[$1.codecs]!, -$1.streamIndex)
                    }
                    precondition(StreamMenuFormatting.initialVODStreamIndex(sortedStreams: sorted, qualityLimit: limit) == expected?.streamIndex)
                }
            }
        }
        for fps in ["inf", "nan", "1e100", "60//1", "/30/1", "-30/-1", "0", "1/0"] {
            precondition(StreamMenuFormatting.formatFrameRate(fps) == nil, fps)
        }
        for fps in [24, 25, 30, 60, 120] {
            precondition(StreamMenuFormatting.formatFrameRate("\(fps * 1000)/1001") == "\(fps)fps")
        }
        // 233929b、44c2c95。备用地址可为空，普通 CDN 必须稳定地排在带端口或 PCDN 域名的地址之前。
        enumerate(["a.example", "b.example", "c.example:80", "d.szbdyd.com", "a.mcdn.bilivideo.cn"], depth: 3) { hosts in
            let candidates = hosts.map { "https://\($0)/video?key=abc" }
            guard let base = candidates.first else { return }
            let fast = candidates.filter { $0.contains(".example/") }
            let peers = candidates.filter { !$0.contains(".example/") }
            let backups = candidates.count == 1 ? nil : Array(candidates.dropFirst())
            precondition(BVideoUrlUtils.sortUrls(base: base, backup: backups) == fast + peers)
        }
    }

    static func checkRanges() async throws {
        // 50beaed、74a86cd。枚举短文件的所有端点，校验闭区间的单位、响应头及越界语义。
        for total: Int64 in 0...12 {
            for start: Int64 in 0...14 {
                let open = MediaRangeParsing.parse(header: "bytes=\(start)-", fileLength: total)
                if start < total {
                    let suffix = MediaRangeParsing.parse(header: "bytes=-\(total - start)", fileLength: total)
                    let expected = try MediaByteRange(start: start, end: total - 1)
                    precondition(open == suffix && open == .single(expected))
                } else {
                    precondition(open == .unsatisfiable(total: total))
                }
                for end in start...14 {
                    let range = try MediaByteRange(start: start, end: end)
                    let parsed = MediaRangeParsing.parse(header: "BYTES=\(start)-\(end)", fileLength: total)
                    precondition(parsed == (end < total ? .single(range) : .unsatisfiable(total: total)))
                    let headers = MediaRangeResponseHeaders.partialContent(range: range, totalLength: total)
                    let response = HTTPURLResponse(url: URL(string: "https://example.org")!, statusCode: 206,
                                                   httpVersion: nil, headerFields: headers)!
                    precondition(range.matchesPartialResponse(response) == (end < total))
                }
            }
        }
        let downloader = MediaRangeDownloader(candidates: [], referer: "")
        for size: Int64 in [1, 256, 512, 768, 1024, 2048, 4096, 16384] {
            for delta: Int64 in -1...1 {
                let length = size * 1024 + delta
                for start in [0, 77, Int64.max - (length - 1)] {
                    let range = try MediaByteRange(start: start, end: start + (length - 1))
                    let pieces = try await downloader.split(range: range)
                    precondition(pieces.first?.start == start && pieces.last?.end == range.end)
                    precondition(pieces.reduce(0) { $0 + $1.length } == length)
                    for (a, b) in zip(pieces, pieces.dropFirst()) {
                        precondition(b.start - a.end == 1 && min(a.length, b.length) >= 256 * 1024)
                    }
                }
            }
        }
    }

    static func checkBinaryData() {
        // 982a84a、f7aca64。完整包必须只消费自身，任意截断不得吞掉待续字节。
        for size in [0, 1, 15, 16, 17, 255, 256, 1024] {
            let data = Data((0..<size).map { UInt8(truncatingIfNeeded: $0) })
            for op in [LiveWSHeader.OperatorType.normal, .heartBeat, .auth, .heartBeatReply, .authReply] {
                let packet = LiveWSHeader.encode(operatorType: op, data: data)
                var remaining = (Data([1]) + packet + data).dropFirst()
                let message = LiveWSHeader.readPacket(from: &remaining)
                precondition(message?.operation == op && message?.payload == data && remaining == data)
                for length in 0..<packet.count {
                    var truncated = packet.prefix(length)
                    precondition(LiveWSHeader.readPacket(from: &truncated) == nil && truncated.count == length)
                }
            }
        }

        // b9b9c22、982a84a。用文件布局的前缀和预测每个字节偏移，包含非对齐输入和盒前填充。
        for count in 1...16 {
            let sizes = (1...count).map { UInt32($0 * 137) }
            var words: [UInt32] = [8, 0x66726565, UInt32(32 + 12 * count), 0x73696478, 0, 1, 1000, 0, 7, UInt32(count)]
            for size in sizes {
                words += [size, 1000, 0]
            }
            var bytes = Data([0])
            for word in words {
                withUnsafeBytes(of: word.bigEndian) { bytes.append(contentsOf: $0) }
            }
            let payload = bytes.dropFirst()
            let index = SidxParseUtil.processIndexData(data: payload)!
            let expected = sizes.enumerated().map { i, size in
                let offset = 123 + payload.count + 7 + Int(sizes.prefix(i).reduce(0, +))
                return "#EXTINF:1.0,\n#EXT-X-BYTERANGE:\(size)@\(offset)\nclip\n"
            }.joined()
            precondition(index.mediaPlaylist(indexStart: 123, url: "clip") == expected)
            for length in 0..<payload.count {
                precondition(SidxParseUtil.processIndexData(data: payload.prefix(length)) == nil)
            }
        }
    }

    static func checkCounts() {
        // c24167e、627e70a、9109ae1。按万展示时截到千位。点赞与投币只修改可直接解析的整数。
        for number in [0, 1, 9999, 10000, 10001, 10999, 11000, 99999, 100000, Int.max] {
            let digits = String(number)
            let text = number.numberString()
            let expected = number > 10000 ? "\(digits.dropLast(4)).\(digits.suffix(4).prefix(1)) 万" : digits
            precondition(text == expected, "\(number) 被显示为 \(text)")
            for step in [1, 2] {
                var title = text
                title += step
                precondition(title == (number > 10000 ? text : String(number + step)))
                title -= step
                precondition(title == text)
            }
        }
    }

    static func checkTiming() {
        // 0ee581d、0285fa7、ed68324。重复时间戳整组处理，蒙版窗口为左闭右开。
        enumerate([0, 1, 2, 3], depth: 4) { values in
            let times = values.sorted()
            for t in 0...4 {
                precondition(times.partitioningIndex { $0 > t } == times.filter { $0 <= t }.count)
                precondition(times.partitioningIndex { $0 >= t } == times.filter { $0 < t }.count)
            }
            guard !times.isEmpty else { return }
            var data = Data(repeating: 0, count: 16)
            data[15] = UInt8(times.count)
            for (i, time) in times.enumerated() {
                for word in [time, 16 + 16 * times.count + i] {
                    withUnsafeBytes(of: UInt64(word).bigEndian) { data.append(contentsOf: $0) }
                }
            }
            data.append(contentsOf: times.map(UInt8.init))
            let mask = MaskData(data)!
            for start in 0...4 {
                for end in start...5 {
                    let indices = mask.segmentIndices(for: UInt64(start)..<UInt64(end))
                    let expected = times.indices.filter { i in
                        let next = times.first { $0 > times[i] } ?? Int.max
                        return start < end && times[i] < end && next > start
                    }
                    precondition(Array(indices) == expected, "\(times) \(start)..<\(end)")
                }
            }
        }

        // 字幕进位后秒数必须小于 60，时间戳至少两位小时，不受本地小数点影响。
        for start in [CGFloat.nan, .infinity, -1, 1, 2, .greatestFiniteMagnitude] {
            let invalid = SubtitleContent(from: start, to: 1, location: 0, content: "无效")
            precondition(BVideoUrlUtils.convertToVTT(subtitle: [invalid]) == "WEBVTT\n\n")
        }
        for minute in [1, 2, 59, 60, 61, 6000] {
            let boundary = CGFloat(minute * 60)
            let cue = SubtitleContent(from: boundary - 0.0001, to: boundary + 1.001, location: 0, content: "字幕")
            let prefix = String(format: "%02d:%02d", minute / 60, minute % 60)
            precondition(BVideoUrlUtils.convertToVTT(subtitle: [cue]) == "WEBVTT\n\n\(prefix):00.000 --> \(prefix):01.001\n字幕\n\n")
        }
    }

    static func checkBudget() async {
        // 80afc76。遍历单站占用和总占用，重复归还同一许可不能腾出第二个名额。
        for local in 0...4 {
            for total in local...12 {
                let budget = MediaDownloadBudget()
                var held = [BudgetPermit]()
                for i in 0..<total {
                    let host = i < local ? "a" : "other-\(i % 3)"
                    let permit = await budget.tryAcquireNow(host: host)
                    held.append(permit!)
                }
                for host in ["a", "new"] {
                    let available = min(12 - total, host == "a" ? 4 - local : 4)
                    var permits = [BudgetPermit]()
                    for i in 0...available {
                        let permit = await budget.tryAcquireNow(host: host)
                        precondition((permit != nil) == (i < available))
                        if let permit { permits.append(permit) }
                    }
                    for permit in permits {
                        await budget.release(permit)
                        await budget.release(permit)
                    }
                }
                for permit in held {
                    await budget.release(permit)
                }
            }
        }
    }

    static func checkDownloads(port: String) async throws {
        // 6a8a2d4、88aebda。端到端经过 HTTP、分块、竞速、校验和管道，禁止用下载器自己的结果作期望值。
        let other = "http://localhost:\(port)/ok"
        for route in ["ok", "invalid", "slow", "different"] {
            let candidates = ["http://127.0.0.1:\(port)/\(route)", other]
            let downloader = MediaRangeDownloader(candidates: candidates, referer: "http://localhost",
                                                  mode: route == "invalid" ? .proxy : .accelerated)
            let range = try MediaByteRange(start: 13, end: 1_048_590)
            // 本例总长小于管道容量，可在生产者结束后同步读出，并检查最终状态。
            let pipe = MediaBytePipe()
            await downloader.stream(range: range, to: pipe)
            let diagnostics = await downloader.diagnostics()
            precondition(diagnostics.activeHosts == 0 && diagnostics.activeSubrequests == 0)
            var result = Data()
            do {
                while let data = try pipe.readSync(maxLength: 10001, timeout: 1) {
                    result.append(data)
                }
                precondition(route != "different" && diagnostics.deliveredBytes == range.length)
                precondition(result == Data((range.start...range.end).map { UInt8($0 % 251) }), route)
                if route == "slow" { precondition(diagnostics.retries > 0) }
                if route == "invalid" { precondition(diagnostics.failures == 1) }
            } catch let MediaBytePipe.PipeError.failed(error) {
                precondition(route == "different" && error as? MediaRangeError == .mismatch && result.isEmpty, "\(route) \(error)")
            }
        }
    }

    @MainActor
    static func checkPagination() async throws {
        let pages = [[1, 2, 2], [], [2, 3], [3], [4, 5]].map { ids in
            ids.map { FeedFlowItem(aid: $0, title: "视频", ownerName: "", coverURL: nil) }
        }
        // 86f1198、48ef3a0、4e8d53d。空页是否终止由数据源决定，耗尽后不得回到第一页。
        for stop in [false, true] {
            for limit in 1...pages.count {
                let pager = FeedFlowPager(0)
                var ids = [Int]()
                for _ in 0...pages.count {
                    let batch = try await pager.load(targetCount: 4, maxSourcePages: limit, stopOnEmptyPage: stop) { i in
                        (pages[i], i + 1 < pages.count ? i + 1 : nil)
                    }
                    ids += batch.map(\.aid)
                }
                precondition(ids == (stop ? [1, 2] : [1, 2, 3, 4, 5]))
                let end = try await pager.load(targetCount: 1, maxSourcePages: 1) { _ in
                    preconditionFailure("已耗尽的列表重新发起请求")
                }
                precondition(end.isEmpty)
            }
        }

        // f47d413、e2c3371。任一页失败或返回时被取消，前面几页的去重键和游标都不能提前提交。
        for failure in pages.indices {
            for cancel in [false, true] {
                let pager = FeedFlowPager(0)
                do {
                    _ = try await Task { @MainActor in
                        try await pager.load(targetCount: 10, maxSourcePages: pages.count) { i in
                            if i == failure {
                                if !cancel { throw URLError(.timedOut) }
                                withUnsafeCurrentTask { $0?.cancel() }
                            }
                            return (pages[i], i + 1)
                        }
                    }.value
                    preconditionFailure("失败的批次不应成功")
                } catch is CancellationError where cancel {
                } catch let error as URLError where !cancel && error.code == .timedOut {}
                let retry = try await pager.load(targetCount: 10, maxSourcePages: pages.count) { i in
                    (pages[i], i + 1 < pages.count ? i + 1 : nil)
                }
                precondition(retry.map(\.aid) == [1, 2, 3, 4, 5])
            }
        }
    }

    @MainActor
    static func checkEpisodes() throws {
        // dbb608e。单集位于正片或任一花絮章节时，解析结果都应保留原始分集身份。
        for section in 0...3 {
            let extra = #"{"id":2,"aid":20,"cid":21,"title":"花絮","cover":"https://example.org/2"}"#
            let sections = (0..<3).map { #"{"episodes":[\#($0 == section ? extra : "")]}"# }.joined(separator: ",")
            let json = """
            {"type":1,"season_id":10,"episodes":[{"id":1,"aid":10,"cid":11,"title":"正片","cover":"https://example.org/1"}],
             "section":[\(sections)]}
            """
            let info = try JSONDecoder().decode(BangumiInfo.self, from: Data(json.utf8))
            let resolved = info.resolve(PlayInfo(aid: 0, epid: 2))
            let id = section == 3 ? 1 : 2
            precondition(resolved.epid == id && resolved.aid == id * 10 && resolved.cid == id * 10 + 1)
            precondition(info.resolve(resolved) == resolved)
        }

        // 351175b、3715bef、f282357。无关的动态计数类型变化不影响分集解析和封面。
        for value in ["null", "false", "{}", "[]", #""溢出""#, "9223372036854775808", "-1", "0", "1", "123", #""123""#] {
            for count in ["null", "1", #""1""#] {
                let json = """
                {"code":0,"data":{"offset":"42","has_more":true,"update_num":\(count),"items":[
                  {"id_str":"6","type":"AV","basic":{"comment_id_str":"2","comment_type":1},"modules":{
                   "module_author":{"name":"UP","face":"https://example.org/avatar","mid":2,"pub_time":""},
                   "module_dynamic":{"major":{"archive":{"aid":"123","duration_text":"1:02","stat":{"play":"7"}}}}}},
                  {"id_str":"7","type":"PGC","basic":{"comment_id_str":"1","comment_type":1},"modules":{
                   "module_author":{"name":"UP","face":"https://example.org/avatar","mid":2,"pub_time":""},
                   "module_dynamic":{"major":{"pgc":{"epid":\(value),"title":"番剧","cover":"https://example.org/cover"}}}}}
                ]}}
                """
                let page = try BiliResponse<DynamicFeedInfo>.decode(Data(json.utf8)).get()
                let expected = Int(value.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
                precondition(page.has_more && page.offset == "42")
                let items = page.items.compactMap(\.feedFlowItem)
                precondition(page.videoFeeds.map(\.watchID) == items.map { WatchID(aid: $0.aid, epid: $0.epid) })
                precondition(items[0].aid == 123 && items[0].durationText == "1:02" && items[0].viewCountText == "7")
                if let expected, expected > 0 {
                    precondition(items.count == 2 && items[1].playInfo.epid == expected)
                    precondition(items[1].coverURL?.absoluteString == "https://example.org/cover", "动态番剧封面丢失")
                } else {
                    precondition(items.count == 1, "无有效 ID 的动态不能进入网格")
                }
            }
        }

        // 故障时播放器可能已归零，重试仍应沿用本次播放位置，用户向后拖动也要生效。
        let recovery = PlaybackRecovery()
        recovery.record(37.8)
        for invalid in [0, -1, Double.nan, .infinity] {
            recovery.record(invalid)
        }
        let video = PlayInfo(aid: 1, cid: 2)
        func restart() -> Int? {
            video.startPosition(cid: 2, duration: 60, preview: 4, continuePlay: false,
                                historyCid: 2, historyTime: 10, recovery: recovery.seconds)
        }
        precondition(restart() == 37)
        recovery.record(12.5)
        precondition(restart() == 12)
        recovery.record(58)
        precondition(restart() == 58)
        precondition(PlaybackRecovery().seconds == nil)
        for playing in [false, true] {
            for background in [false, true] {
                recovery.resignActive(playing: playing, time: 23)
                if background { recovery.enterBackground() }
                precondition(recovery.becomeActive() == (playing && background))
                precondition(!recovery.becomeActive() && recovery.seconds == 23)
            }
        }

        // ef92fa0、aa36629、401fd3c。分集不匹配或关闭续播时，历史位置不能跨集生效。
        for time in [Int.min, -1, 0, 1, 54, 55, 60, Int.max] {
            for cid in [1, 2] {
                for enabled in [false, true] {
                    let item = PlayInfo(aid: 1, cid: cid)
                    for preview in [nil, 12, -1, 55] {
                        let start = item.startPosition(cid: cid, duration: 60, preview: preview, continuePlay: enabled,
                                                       historyCid: 1, historyTime: time)
                        let history = enabled && cid == 1 && (0...54).contains(time) ? time : nil
                        precondition(start == (preview == 12 ? 12 : history))
                    }
                }
            }
        }
        for duration in [Int.min, -1, 0, 1, 5, 6, 60, Int.max] {
            for t in [Int.min, -2, -1, 0, 1, 60, Int.max] {
                let record = WatchProgress(id: .episode(1), position: t, duration: duration)
                precondition((record != nil) == (duration > 0 && (t == -1 || t > 0)))
                if let record { precondition(record.fraction > 0 && record.fraction <= 1) }
            }
        }
    }
}
