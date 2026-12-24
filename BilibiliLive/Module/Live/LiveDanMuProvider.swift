//
//  LiveDanMuProvider.swift
//  BilibiliLive
//
//  Created by Etan on 2021/3/28.
//

import Combine
import Foundation
@_spi(WebSocket) import Alamofire
import SwiftyJSON

@MainActor
final class LiveDanMuProvider: DanmuProviderProtocol {
    let observerPlayerTime = false
    let enableDanmuRemoveDup: Bool
    let onSendTextModels = PassthroughSubject<[DanmakuTextCellModel], Never>()

    private var websocket: WebSocketRequest?
    private var heartBeatTimer: Timer?
    private let roomID: Int
    private var token = ""
    private var parser: LiveDanmuParser?
    var historyStore: LiveDanmuHistoryStore?

    init(roomID: Int, removeDup: Bool) {
        self.roomID = roomID
        enableDanmuRemoveDup = removeDup
    }

    isolated deinit {
        stop()
    }

    nonisolated func playerTimeChange(time: TimeInterval) {}

    func start() async throws {
        stop()
        let parser = LiveDanmuParser(removeDup: enableDanmuRemoveDup)
        self.parser = parser
        let info = try await WebRequest.requestDanmuServerInfo(roomID: roomID)
        guard self.parser === parser, !Task.isCancelled else { return }
        guard let server = info.host_list.first else {
            Logger.info("Get room server info Fail")
            return
        }
        Logger.info("Get room server info \(server.host):\(server.wss_port)")
        token = info.token
        var afheaders = HTTPHeaders()
        afheaders.add(.userAgent(Keys.userAgent))
        afheaders.add(HTTPHeader(name: "Referer", value: Keys.referer))

        // 每次连接独立维护解析和去重状态，重连后旧回调不能写入新场次。
        websocket = AF.webSocketRequest(to: "wss://\(server.host):\(server.wss_port)/sub", headers: afheaders).streamMessageEvents(on: .main) { [weak self, weak parser] event in
            MainActor.assumeIsolated {
                guard let self, let parser, self.parser === parser else { return }
                self.handleWebsocketEvent(event: event)
            }
        }
    }

    func stop() {
        parser = nil
        websocket?.close(sending: .normalClosure)
        websocket = nil
        heartBeatTimer?.invalidate()
        if let historyStore {
            DispatchQueue.main.async { historyStore.saveNow() }
        }
    }

    private func setupHeartBeat() {
        heartBeatTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true, block: { [weak self] _ in
            MainActor.assumeIsolated { self?.sendHeartBeat() }
        })
        sendHeartBeat()
    }

    private func getHeartbeatPackage() -> Data {
        let data = "[object Object]".data(using: .utf8)!
        let header = LiveWSHeader.encode(operatorType: .heartBeat, data: data)
        return header
    }

    @objc private func sendHeartBeat() {
        websocket?.send(.data(getHeartbeatPackage()), completionHandler: { _ in })
    }

    private func sendJoinLiveRoom() {
        let mid = ApiRequest.getToken()?.mid ?? 0
        let package = AuthPackage(uid: mid, roomid: roomID, buvid: CookieHandler.shared.buvid3(), key: token)
        let data = LiveWSHeader.encode(operatorType: .auth, data: package.encode())
        websocket?.send(.data(data), completionHandler: { _ in })
    }
}

// MARK: Data parse

// 仅在同一串行队列消费，保证压缩包、普通包和历史记录保持服务端顺序。
private final class LiveDanmuParser: @unchecked Sendable {
    let queue = DispatchQueue(label: "live.danmu.parse", qos: .userInitiated)
    private let brotli = BrotliDecompressor()
    private let removeDup: Bool
    private var seen = Set<String>()
    private var lastReset = ProcessInfo.processInfo.systemUptime

    init(removeDup: Bool) {
        self.removeDup = removeDup
    }

    func parse(_ data: Data, visible: Bool) -> (history: [LiveDanmuHistoryItem], models: [DanmakuTextCellModel]) {
        dispatchPrecondition(condition: .onQueue(queue))
        var history = [LiveDanmuHistoryItem]()
        var models = [DanmakuTextCellModel]()
        let now = ProcessInfo.processInfo.systemUptime
        if removeDup, now - lastReset >= 60 {
            seen.removeAll(keepingCapacity: true)
            lastReset = now
        }

        let style = DanmuStyle.current
        func emit(_ text: String, pinned: Bool = false) {
            guard visible, !removeDup || seen.insert(text).inserted else { return }
            let model = DanmakuTextCellModel(str: text, style: style)
            if pinned {
                model.type = .top
                model.displayTime = 60
            }
            models.append(model)
        }

        func consume(_ json: JSON) {
            // 历史独立于上屏开关和文字去重，同文不同用户也要保留。
            switch json["cmd"].stringValue {
            case "DANMU_MSG":
                guard let item = LiveDanmuHistoryItem(danmuMsgInfo: json["info"]) else { return }
                history.append(item)
                emit(item.text)
            case "DM_INTERACTION":
                guard visible, let data = json["data"]["data"].string else { return }
                for combo in JSON(parseJSON: data)["combo"].arrayValue {
                    if let text = combo["content"].string { emit(text) }
                }
            case "SUPER_CHAT_MESSAGE":
                guard let item = LiveDanmuHistoryItem(superChat: json["data"]) else { return }
                history.append(item)
                emit(item.text, pinned: true)
            default:
                break
            }
        }

        func read(_ data: Data, allowCompression: Bool) {
            var bytes = data
            while let packet = LiveWSHeader.readPacket(from: &bytes) {
                guard packet.operation == .normal else { continue }
                switch packet.version {
                case 0, 1:
                    guard let text = String(data: packet.payload, encoding: .utf8) else { continue }
                    for part in text.components(separatedBy: .controlCharacters) where !part.isEmpty {
                        consume(JSON(parseJSON: part))
                    }
                case 3 where allowCompression:
                    // 只允许一层 Brotli，避免异常嵌套。
                    if let decoded = brotli.decompressed(compressed: packet.payload) {
                        read(decoded, allowCompression: false)
                    }
                default:
                    continue
                }
            }
        }

        read(data, allowCompression: true)
        return (history, models)
    }
}

// MARK: WebSocketDelegate

extension LiveDanMuProvider {
    func handleWebsocketEvent(event: WebSocketRequest.Event<URLSessionWebSocketTask.Message, Never>) {
        switch event.kind {
        case .connected:
            Logger.info("websocket connected")
            sendJoinLiveRoom()
            setupHeartBeat()
        case .disconnected:
            Logger.info("websocket disconnected")
        case let .receivedMessage(message):
            guard case let .data(data) = message, let parser else { return }
            let visible = Defaults.shared.showDanmu
            parser.queue.async { [weak self, weak parser] in
                guard let parser else { return }
                let batch = parser.parse(data, visible: visible)
                guard !batch.history.isEmpty || !batch.models.isEmpty else { return }
                DispatchQueue.main.async { [weak self, weak parser] in
                    guard let self, let parser, self.parser === parser else { return }
                    self.historyStore?.append(batch.history)
                    if Defaults.shared.showDanmu, !batch.models.isEmpty {
                        self.onSendTextModels.send(batch.models)
                    }
                }
            }
        default:
            Logger.warn(event)
        }
    }
}

private struct AuthPackage: Encodable {
    let uid: Int
    let roomid: Int
    let protover = 3
    let buvid: String
    let platform = "web"
    let type = 2
    let key: String

    func encode() -> Data {
        try! JSONEncoder().encode(self)
    }
}

extension WebRequest.EndPoint {
    static let getDanmuInfo = "https://api.live.bilibili.com/xlive/web-room/v1/index/getDanmuInfo"
}

extension WebRequest {
    struct DanmuServerInfo: Codable {
        struct Host: Codable {
            let host: String
            let port: Int
            let wss_port: Int
            let ws_port: Int
        }

        let token: String
        let host_list: [Host]
    }

    static func requestDanmuServerInfo(roomID: Int) async throws -> DanmuServerInfo {
        let resp: DanmuServerInfo = try await request(url: EndPoint.getDanmuInfo, parameters: ["id": roomID])
        return resp
    }
}
