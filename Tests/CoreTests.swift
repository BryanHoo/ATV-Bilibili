import Foundation

// 仅替换系统钥匙串边界，使用真实的账号编码、迁移逻辑和独立的偏好域。
private final class TestVault: AccountVault {
    var data: Data?
    var readFails = false
    var writeFails = false
    var ignoreWrite = false

    func read() throws -> Data? {
        if readFails { throw CocoaError(.fileReadNoPermission) }
        return data
    }

    func write(_ value: Data?) throws {
        if writeFails { throw CocoaError(.fileWriteNoPermission) }
        if !ignoreWrite { data = value }
    }
}

@main
enum CoreTests {
    static func main() async throws {
        try await testMediaBytePipe()
        try await testDownloadBudget()
        await checkBudget()
        await testVideoSequence()
        testWatchProgress()
        testFeaturedContentFilter()
        testQRLogin()
        try testAccounts()
        precondition([3, 1, 3, 2].uniqued() == [3, 1, 2])
        precondition([3, 2, 4, 3, 5].uniqued(excluding: [1, 2]) == [3, 4, 5])
        precondition([1, 1].uniqued(excluding: [1]).isEmpty)
        testStreamSelection()
        testLiveLines()
        testRequestErrors()
        try testBiliResponse()
        testVideoThumbnails()
        testDurationFormatting()
        try testUpSpaceAuthors()
        try testIndexRangeResponse()
        testSIDX()
        testLivePackets()
        testMaskData()
        await checkSequences()
        try await checkPagination()
        checkCounts()
        try checkEpisodes()
        checkStreams()
        try await checkRanges()
        try await checkDownloads(port: CommandLine.arguments[1])
        checkBinaryData()
        checkTiming()
        print("媒体传输、账号迁移、登出恢复、列表去重、推荐筛选、播放序列、观看进度、选流、直播切线、请求错误、SIDX、直播消息和蒙版解析测试通过")
    }

    static func testQRLogin() {
        var flow = QRLoginFlow()
        let old = flow.begin()!
        let current = flow.begin()!
        precondition(flow.receive("new", for: current))
        precondition(!flow.receive("old", for: old))
        precondition(flow.poll(for: current) == "new")
        precondition(flow.poll(for: current) == nil)

        // 换码后旧验证可能先于本轮验证返回，不能写入旧账号或重启轮询。
        let next = flow.begin()!
        precondition(flow.receive("next", for: next))
        precondition(flow.poll(for: next) == "next")
        precondition(!flow.finishPoll(for: current, authenticated: true))
        precondition(!flow.finishPoll(for: current, authenticated: false))
        precondition(flow.finishPoll(for: next, authenticated: true))
        precondition(!flow.finishPoll(for: next, authenticated: true))
        precondition(flow.begin() == nil)
        flow.stop()

        let retry = flow.begin()!
        precondition(flow.receive("retry", for: retry))
        for _ in 1...201 {
            precondition(flow.poll(for: retry) == "retry")
            precondition(flow.finishPoll(for: retry, authenticated: false))
        }
        precondition(flow.exhausted && flow.poll(for: retry) == nil)
        let fresh = flow.begin()!
        precondition(flow.receive("fresh", for: fresh))
        precondition(flow.poll(for: fresh) == "fresh")
        flow.stop()
        precondition(!flow.finishPoll(for: fresh, authenticated: true))
        let cancelled = flow.begin()!
        flow.stop()
        precondition(!flow.receive("late", for: cancelled))
    }

    static func testFeaturedContentFilter() {
        precondition(FeaturedContentSafetyFilter.allows([nil, "", "写", "真"]))
        precondition(!FeaturedContentSafetyFilter.allows(["旅行<em>写</em> · 真集"]))
        precondition(!FeaturedContentSafetyFilter.allows(["普通标题", "纯音乐与纯欲风格"]))
        precondition(FeaturedContentSafetyFilter.allows(["试穿", "ＪＫ"]))
        precondition(FeaturedContentSafetyFilter.allows(["细高跟"]))
        precondition(!FeaturedContentSafetyFilter.allows(["试穿", nil, "细高跟"]))
        precondition(!FeaturedContentSafetyFilter.allows(["微透", "ＪＫ"]))
    }

    @MainActor
    static func testWatchProgress() {
        let id = WatchID.video(42)
        for position in [nil, 0, -2] {
            precondition(WatchProgress(id: id, position: position, duration: 120) == nil)
        }
        precondition(WatchProgress(id: id, position: 12, duration: 0) == nil)
        precondition(WatchProgress(id: WatchID(aid: 0), position: 30, duration: 120) == nil)
        precondition(WatchProgress(id: id, position: 121, duration: 120)?.fraction == 1)

        let store = WatchProgressStore()
        let finished = WatchProgress(id: id, position: -1, duration: 120, viewedAt: 10)!
        let replay = WatchProgress(id: id, position: 30, duration: 120, viewedAt: 20)!
        store.merge([finished])
        precondition(store[id]?.fraction == 1)
        store.merge([replay])
        // 历史响应晚到，不能覆盖重看位置。同号番剧单集也不能复用普通视频的进度。
        store.merge([finished])
        precondition(store[id]?.fraction == 0.25)
        precondition(WatchID(aid: 0, epid: 42) == .episode(42) && store[.episode(42)] == nil)
        precondition(WatchProgressStore()[id] == nil)
    }

    static func testMediaBytePipe() async throws {
        // 写入大于通道容量的非零起始切片，读取步长故意不对齐，覆盖分块和尾块。
        let pipe = MediaBytePipe(capacityBytes: 64 * 1024)
        let payload = Data((0..<262_171).map { UInt8($0 % 251) }).dropFirst(13)
        let producer = Task.detached {
            try await pipe.write(payload)
            pipe.close()
        }
        defer { producer.cancel() }
        var result = Data()
        while let chunk = try pipe.readSync(maxLength: 10_001, timeout: 2) {
            precondition(!chunk.isEmpty && chunk.count <= 10_001)
            result.append(chunk)
        }
        try await producer.value
        precondition(result == payload)

        // 缓冲满时取消写入，已确认的字节仍须先于失败信号交付。
        let full = MediaBytePipe(capacityBytes: 64 * 1024)
        let first = Data(repeating: 42, count: 64 * 1024)
        try await full.write(first)
        let blocked = Task { try await full.write(Data([1])) }
        await Task.yield()
        blocked.cancel()
        do {
            try await blocked.value
            preconditionFailure("已取消的写入不应成功")
        } catch is CancellationError {}
        full.fail(MediaRangeError.truncated)
        let drained = try full.readSync(maxLength: first.count)
        precondition(drained == first)
        do {
            _ = try full.readSync(maxLength: 1)
            preconditionFailure("排空后应传递下载失败")
        } catch let MediaBytePipe.PipeError.failed(error) {
            precondition(error as? MediaRangeError == .truncated)
        }
    }

    static func testDownloadBudget() async throws {
        let budget = MediaDownloadBudget()
        var permits = [BudgetPermit]()
        for host in ["a", "b", "c"] {
            for _ in 0..<4 {
                try permits.append(await budget.acquire(host: host))
            }
            let extra = await budget.tryAcquireNow(host: host)
            precondition(extra == nil)
        }
        let extra = await budget.tryAcquireNow(host: "d")
        precondition(extra == nil)

        // a 仍满载时，b 释放的名额应交给 d；重复释放不能再腾出名额。
        let blocked = Task { try await budget.acquire(host: "a") }
        let eligible = Task { try await budget.acquire(host: "d") }
        await budget.release(permits[4])
        let granted = try await eligible.value
        await budget.release(permits[4])
        let duplicate = await budget.tryAcquireNow(host: "d")
        precondition(duplicate == nil)
        blocked.cancel()
        do {
            _ = try await blocked.value
            preconditionFailure("取消的下载不能获得许可")
        } catch is CancellationError {}
        await budget.release(granted)
        for permit in permits {
            await budget.release(permit)
        }
        for _ in 0..<4 {
            let permit = await budget.tryAcquireNow(host: "a")
            precondition(permit != nil)
        }
    }

    @MainActor
    static func testVideoSequence() async {
        let items = [PlayInfo(aid: 1), PlayInfo(aid: 2)]
        let provider = VideoSequenceProvider(seq: items)
        let paged = VideoSequenceProvider(seq: [PlayInfo(aid: 1, cid: nil)])
        let part = PlayInfo(aid: 1, cid: 2)
        paged.append([PlayInfo(aid: 1, cid: 0, title: "重复"), part, part])
        paged.append([part, items[1]])
        precondition(paged.playSeq.map(\.aid) == [1, 1, 2] && paged.peekNext() == part)
        var requests = 0
        provider.onNeedMore = { requests += 1 }
        let second = await provider.moveNext()
        precondition(second == items[1] && requests == 0, "已有下一条时不应等待分页")
        provider.onNeedMore = { [weak provider] in
            provider?.append([items[1], PlayInfo(aid: 3)])
        }
        let third = await provider.moveNext()
        precondition(third?.aid == 3)
        provider.onNeedMore = nil
        let end = await provider.moveNext()
        precondition(end == nil && provider.currentIndex == 2)
        provider.onNeedMore = { [weak provider] in
            provider?.setCurrentIndex(0)
            provider?.append([PlayInfo(aid: 4)])
        }
        let stale = await provider.moveNext()
        precondition(stale == nil && provider.current() == items.first, "分页返回时不能覆盖用户的新选择")
        provider.setCurrentIndex(3)
        provider.onNeedMore = { [weak provider] in
            withUnsafeCurrentTask { $0?.cancel() }
            provider?.append([PlayInfo(aid: 5)])
        }
        let cancelled = await Task { await provider.moveNext() }.value
        precondition(cancelled == nil && provider.currentIndex == 3)
        precondition(provider.restart() == items.first && provider.currentIndex == 0)
    }

    static func testAccounts() throws {
        let suite = "AccountTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "app.multiple.accounts"
        let legacy = Data("""
        [
          {"token":{"mid":1,"accessToken":"a","refreshToken":"r","expiresIn":60},
           "profile":{"mid":1,"username":"one","avatar":""},"lastActiveAt":1,
           "cookies":[{"name":"test","value":"v","domain":"example.org","path":"/","isSecure":true,"isHTTPOnly":true}]},
          {"token":{"mid":2,"accessToken":"b","refreshToken":"s","expiresIn":90},
           "profile":{"mid":2,"username":"two","avatar":""},"lastActiveAt":2,"cookies":[]}
        ]
        """.utf8)
        let vault = TestVault()
        let store = AccountStore(defaults: defaults, vault: vault)
        defaults.set(legacy, forKey: key)
        vault.writeFails = true
        let accounts = try store.load()
        precondition(accounts.count == 2 && accounts[0].cookies.first?.value == "v")
        precondition(defaults.data(forKey: key) == legacy)
        vault.writeFails = false
        vault.ignoreWrite = true
        _ = try store.load()
        precondition(defaults.data(forKey: key) == legacy)
        vault.ignoreWrite = false
        _ = try store.load()
        precondition(defaults.data(forKey: key) == nil)
        let restored = try store.load()
        precondition(restored == accounts)

        // 6c596c5。枚举账号子集与持久化故障，重启后已登出的账号不能复活，其他账号和顺序不变。
        for removed in [[1], [2], [1, 2], [2, 1, 2]] {
            let survivors = accounts.filter { !removed.contains($0.profile.mid) }
            for failure in [false, true] {
                try store.save(accounts)
                vault.writeFails = failure
                do {
                    try store.remove(removed, keeping: survivors)
                    precondition(!failure)
                } catch CocoaError.fileWriteNoPermission where failure {}
                for _ in 0..<2 {
                    let reloaded = try AccountStore(defaults: defaults, vault: vault).load()
                    precondition(reloaded == survivors)
                    vault.writeFails = false
                }
            }
        }

        // 写入成功后、旧数据清理前中断，重启必须以钥匙串为准。
        try store.save([accounts[1]])
        defaults.set(legacy, forKey: key)
        let latest = try store.load()
        precondition(latest == [accounts[1]] && defaults.data(forKey: key) == nil)
        vault.readFails = true
        do {
            _ = try store.load()
            preconditionFailure("读取错误被当作空账号")
        } catch CocoaError.fileReadNoPermission {}
        vault.readFails = false
        try store.save(accounts)
        vault.writeFails = true
        do {
            try store.remove([1], keeping: [accounts[1]])
            preconditionFailure("删除错误未上报")
        } catch CocoaError.fileWriteNoPermission {}
        let remaining = try store.load()
        precondition(remaining == [accounts[1]])
        vault.writeFails = false
        _ = try store.load()
        try store.remove([2], keeping: [])
        precondition(vault.data == nil)

        let damaged = Data("invalid".utf8)
        defaults.set(damaged, forKey: key)
        do {
            _ = try store.load()
            preconditionFailure("损坏的旧数据未被识别")
        } catch is DecodingError {}
        precondition(defaults.data(forKey: key) == damaged && vault.data == nil)
    }

    static func testStreamSelection() {
        func selected(_ codecs: [String], preferAvc: Bool) -> String? {
            let streams = codecs.enumerated().map { index, codec in
                VODStreamCandidate(id: 80, width: nil, height: nil, frameRate: nil, codecs: codec,
                                   bandwidth: 1000, fallbackDescription: nil, streamIndex: index)
            }
            let sorted = StreamMenuFormatting.sortVODStreams(streams, preferAvc: preferAvc)
            return StreamMenuFormatting.initialVODStreamIndex(sortedStreams: sorted, qualityLimit: 116).map { codecs[$0] }
        }
        precondition(selected(["av01", "hev1"], preferAvc: true) == "hev1", "缺少 AVC 时应优先 HEVC")
        precondition(selected(["av01", "hev1", "avc1"], preferAvc: true) == "avc1")
        precondition(selected(["avc1", "hev1"], preferAvc: false) == "hev1")
        precondition(selected(["av01"], preferAvc: true) == "av01")
    }

    static func testLiveLines() {
        let candidates = ["a", "b", "c", "c"].map {
            LivePlayUrlInfo(formate: "fmp4", url: $0, current_qn: 80, codec_name: "hevc")
        }
        var lines = LiveLineQueue(candidates)
        lines.select("c")
        precondition(lines.current?.url == "c")
        lines.failCurrent()
        precondition(lines.current?.url == "a")
        lines.failCurrent()
        precondition(lines.current?.url == "b")
        lines.select("c")
        lines.failCurrent()
        precondition(lines.current?.url == "b", "手动重试不能恢复其他已失败的线路")
        lines.failCurrent()
        precondition(lines.current == nil && lines.candidates == candidates)
    }

    private static func testUpSpaceAuthors() throws {
        // 一条投稿缺少作者不能导致整页失败，也不能丢失翻页所需的 aid。
        let json = """
        [
            {"title":"甲","param":"1","author":"UP","play":1,"danmaku":0,"duration":60,"ctime":1},
            {"title":"乙","param":"2","author":null,"play":1,"danmaku":0,"duration":60,"ctime":1},
            {"title":"丙","param":"3","play":1,"danmaku":0,"duration":60,"ctime":1}
        ]
        """
        let videos = try JSONDecoder().decode([UpSpaceListData].self, from: Data(json.utf8))
        precondition(videos.map(\.ownerName) == ["UP", "", ""])
        precondition(videos.map(\.aid) == [1, 2, 3])
    }

    static func testRequestErrors() {
        precondition(RequestError.verificationRequired.localizedDescription.contains("验证"))
        precondition(RequestError.statusFail(code: -352, message: "").localizedDescription.contains("验证"))
        precondition(RequestError.statusFail(code: -101, message: "").localizedDescription.contains("重新扫码"))
        precondition(RequestError.statusFail(code: -10403, message: "").localizedDescription.contains("权限"))
        precondition(RequestError.statusFail(code: -404, message: "视频不存在").localizedDescription.contains("视频不存在"))
        precondition(RequestError.timeout.localizedDescription.contains("超时"))
        precondition(!RequestError.decodeFail(message: "internal").localizedDescription.contains("internal"))
    }

    static func testDurationFormatting() {
        let reference = DateComponentsFormatter()
        reference.unitsStyle = .positional
        reference.zeroFormattingBehavior = .pad
        for seconds: TimeInterval in [0, 9, 60, 61.5, 3599, 3600, 3601, 86399, 86400, 360001] {
            reference.allowedUnits = seconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
            precondition(seconds.timeString() == reference.string(from: seconds))
        }
    }

    static func testVideoThumbnails() {
        let original = "https://i0.hdslb.com/bfs/archive/cover.jpg"
        let thumbnail = original + "@360w.jpg"
        precondition(URL(string: original)?.videoThumbnailURL?.absoluteString == thumbnail)
        precondition(URL(string: "//i0.hdslb.com/bfs/archive/cover.jpg")?.videoCoverURL?.absoluteString == original)
        precondition(URL(string: "http://i0.hdslb.com/bfs/archive/cover.jpg")?.videoThumbnailURL?.absoluteString == thumbnail)
        for url in [thumbnail, original + "?sign=123", original + ".gif",
                    "https://fakehdslb.com/bfs/a.jpg", "https://i0.hdslb.com/images/a.jpg"]
        {
            precondition(URL(string: url)!.videoThumbnailURL == nil)
        }
    }

    static func testBiliResponse() throws {
        struct Login: Decodable { let authCode: String }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let login = Data(#"{"code":"0","data":{"auth_code":"abc"}}"#.utf8)
        let value = try BiliResponse<Login>.decode(login, decoder: decoder).get()
        precondition(value.authCode == "abc")
        let lists = Data(#"{"code":0,"data":[1],"result":[2,3]}"#.utf8)
        let episodes = try BiliResponse<[Int]>.decode(lists, dataObj: "result").get()
        precondition(episodes == [2, 3])
        for code in [-101, -352, -10403, 86039] {
            let error = Data("{\"code\":\(code),\"message\":\"失败\"}".utf8)
            guard case let .failure(.statusFail(received, message)) = BiliResponse<Login>.decode(error) else {
                preconditionFailure("业务错误必须优先于数据解码")
            }
            precondition(received == code && message == "失败")
        }
        let challenge = Data(#"{"code":0,"result":{"v_voucher":"challenge"}}"#.utf8)
        guard case .failure(.verificationRequired) = BiliResponse<Login>.decode(challenge, dataObj: "result", checkVoucher: true),
              case .failure(.decodeFail) = BiliResponse<Login>.decode(challenge, dataObj: "result"),
              case .failure(.decodeFail) = BiliResponse<Login>.decode(Data("{}".utf8)),
              case .failure(.decodeFail) = BiliResponse<Login>.decode(Data("invalid".utf8))
        else { preconditionFailure("验证挑战和格式错误必须区分") }
    }

    static func testIndexRangeResponse() throws {
        let range = try MediaByteRange(start: 8, end: 51)
        func accepts(_ status: Int, _ contentRange: String?, length: String? = nil) -> Bool {
            var headers = [String: String]()
            headers["Content-Range"] = contentRange
            headers["Content-Length"] = length
            let response = HTTPURLResponse(url: URL(string: "https://example.com/index")!,
                                           statusCode: status, httpVersion: nil, headerFields: headers)!
            return range.matchesPartialResponse(response)
        }

        precondition(accepts(206, "bytes 8-51/4096", length: "44"))
        precondition(accepts(206, "bytes 8-51/*"))
        precondition(!accepts(200, nil, length: "2097152"))
        precondition(!accepts(200, "bytes 8-51/4096"))
        precondition(!accepts(206, nil))
        precondition(!accepts(206, "bytes 9-52/4096"))
        precondition(!accepts(206, "bytes 8-51/51"))
        precondition(!accepts(206, "bytes 8-51/4096", length: "43"))
    }

    static func testSIDX() {
        // 一个 44 字节的版本 0 索引，时间单位为毫秒。
        let words: [UInt32] = [44, 0x73696478, 0, 1, 1000, 200, 16, 1, 4096, 1500, 0x90000000]
        var data = Data()
        for word in words {
            withUnsafeBytes(of: word.bigEndian) { data.append(contentsOf: $0) }
        }
        let index = SidxParseUtil.processIndexData(data: data)
        precondition(index?.timescale == 1000 && index?.firstOffset == 16)
        precondition(index?.segments.count == 1 && index?.segments.first?.size == 4096)
        precondition(index?.segments.first?.duration == 1500 && index?.maxSegmentDuration() == 2)
        precondition(index?.mediaPlaylist(indexStart: 1000, url: "clip") == "#EXTINF:1.5,\n#EXT-X-BYTERANGE:4096@1060\nclip\n")
        precondition(index?.mediaPlaylist(indexStart: Int.max, url: "clip") == nil)

        // 在非对齐的切片中读取连续分片，检查最长时长、SAP 位域和累加后的字节偏移。
        var pair = data
        pair[3] = 56
        pair[31] = 2
        for word: UInt32 in [2048, 2000, 0xA0000007] {
            withUnsafeBytes(of: word.bigEndian) { pair.append(contentsOf: $0) }
        }
        let unaligned = (Data([0]) + pair).dropFirst()
        let parsed = SidxParseUtil.processIndexData(data: unaligned)
        precondition(parsed?.maxSegmentDuration() == 3)
        precondition(parsed?.segments.last?.sap_type == 2 && parsed?.segments.last?.sap_delta == 7)
        precondition(parsed?.mediaPlaylist(indexStart: 1000, url: "clip") ==
            "#EXTINF:1.5,\n#EXT-X-BYTERANGE:4096@1072\nclip\n#EXTINF:2.0,\n#EXT-X-BYTERANGE:2048@5168\nclip\n")
        pair[44] = 0x80
        precondition(SidxParseUtil.processIndexData(data: pair) == nil, "后续分片也必须拒绝嵌套索引")

        // 版本 1，前置 free 盒 + 64 位盒长，索引尾部之后还有额外字节。
        let extended: [UInt32] = [8, 0x66726565, 1, 0x73696478, 0, 60, 0x01000000, 1, 1000,
                                  1, 200, 0, 16, 1, 4096, 1500, 0x90000000, 0]
        var large = Data()
        for word in extended {
            withUnsafeBytes(of: word.bigEndian) { large.append(contentsOf: $0) }
        }
        let v1 = SidxParseUtil.processIndexData(data: large)
        precondition(v1?.earliestPresentationTime == 4_294_967_496)
        precondition(v1?.mediaPlaylist(indexStart: 1000, url: "clip")?.contains("4096@1084") == true)
        var invalid = data
        invalid[31] = 2
        precondition(SidxParseUtil.processIndexData(data: invalid) == nil)
        invalid = data
        invalid[16..<20] = Data(repeating: 0, count: 4)
        precondition(SidxParseUtil.processIndexData(data: invalid) == nil, "无效时间基准必须拒绝")
        precondition(SidxParseUtil.processIndexData(data: data.dropLast()) == nil)
        precondition(SidxParseUtil.processIndexData(data: Data()) == nil)
    }

    static func testLivePackets() {
        let payload = Data("弹幕".utf8)
        let packet = LiveWSHeader.encode(operatorType: .normal, data: payload)
        var bytes = packet + packet
        for _ in 0..<2 {
            let message = LiveWSHeader.readPacket(from: &bytes)
            precondition(message?.operation == .normal && message?.version == 1 && message?.payload == payload)
        }
        precondition(bytes.isEmpty)
        for length in 0..<packet.count {
            var partial = packet.prefix(length)
            precondition(LiveWSHeader.readPacket(from: &partial) == nil)
        }
        bytes = packet
        bytes[5] = 15
        precondition(LiveWSHeader.readPacket(from: &bytes) == nil)
        bytes[5] = 255
        precondition(LiveWSHeader.readPacket(from: &bytes) == nil)
    }

    static func testMaskData() {
        var file = Data(repeating: 0, count: 52)
        file[15] = 2
        file[31] = 48
        file[47] = 50
        precondition(MaskData(file)?.ranges == [48..<50, 50..<52])
        precondition(MaskData(file)?.segmentIndices(for: 50..<100) == 0..<2)
        file[39] = 100
        let index = MaskData(file)!
        precondition(index.segmentIndices(for: 0..<100) == 0..<1)
        precondition(index.segmentIndices(for: 99..<101) == 0..<2)
        precondition(index.segmentIndices(for: 100..<110) == 1..<2)
        precondition(index.segmentIndices(for: 150..<200) == 1..<2)
        precondition(index.segmentIndices(for: 80..<80).isEmpty)
        file[23] = 101
        precondition(MaskData(file) == nil)
        file[23] = 0
        file[47] = 48
        precondition(MaskData(file) == nil)
        precondition(MaskData(file.prefix(16)) == nil)
        var frame = Data(repeating: 0, count: 13)
        frame[3] = 1
        frame[11] = 99
        frame[12] = 42
        var truncated = frame.dropLast()
        precondition(MaskData.readFrame(from: &truncated) == nil)
        let parsed = MaskData.readFrame(from: &frame)
        precondition(parsed?.time == 99 && parsed?.payload == Data([42]) && frame.isEmpty)
    }
}
