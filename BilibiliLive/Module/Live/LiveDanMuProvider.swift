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
    let onSendTextModel = PassthroughSubject<DanmakuTextCellModel, Never>()

    private var websocket: WebSocketRequest?
    private var heartBeatTimer: Timer?
    private let roomID: Int
    private var token = ""
    private var danmuSet = Set<String>()
    private var danmuSetClearTimer: Timer?
    private let brotliDcompressor = BrotliDecompressor()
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
        let info = try await WebRequest.requestDanmuServerInfo(roomID: roomID)
        guard let server = info.host_list.first else {
            Logger.info("Get room server info Fail")
            return
        }
        Logger.info("Get room server info \(server.host):\(server.wss_port)")
        token = info.token
        var afheaders = HTTPHeaders()
        afheaders.add(.userAgent(Keys.userAgent))
        afheaders.add(HTTPHeader(name: "Referer", value: Keys.referer))

        // WebSocket 回调指定主队列，两个定时器也在主运行循环注册，串行维护去重集合和心跳。
        websocket = AF.webSocketRequest(to: "wss://\(server.host):\(server.wss_port)/sub", headers: afheaders).streamMessageEvents(on: .main) { [weak self] event in
            MainActor.assumeIsolated { self?.handleWebsocketEvent(event: event) }
        }

        if enableDanmuRemoveDup {
            danmuSetClearTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.danmuSet.removeAll(keepingCapacity: true) }
            }
        }
    }

    func stop() {
        websocket?.close(sending: .normalClosure)
        heartBeatTimer?.invalidate()
        danmuSet.removeAll()
        danmuSetClearTimer?.invalidate()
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

extension LiveDanMuProvider {
    private func parseData(data: Data, allowCompression: Bool = true) {
        // 粘包按声明长度逐个消费。Brotli 解压结果只接受普通包，避免异常嵌套。
        var bytes = data
        while let packet = LiveWSHeader.readPacket(from: &bytes) {
            guard packet.operation == .normal else { continue }
            switch packet.version {
            case 0, 1:
                parseNormalData(data: packet.payload)
            case 3 where allowCompression:
                if let decoded = brotliDcompressor.decompressed(compressed: packet.payload) {
                    parseData(data: decoded, allowCompression: false)
                }
            default:
                continue
            }
        }
    }

    private func parseNormalData(data: Data) {
        guard let dataStr = String(data: data, encoding: .utf8) else {
            print("decode fail")
            return
        }
        dataStr.components(separatedBy: CharacterSet.controlCharacters)
            .map { JSON(parseJSON: $0) }
            .forEach { json in
                let cmd = json["cmd"].stringValue
                switch cmd {
                case "DANMU_MSG":
                    recordHistory(LiveDanmuHistoryItem(danmuMsgInfo: json["info"]))
                    // 隐藏时仍记录直播历史，跳过展示模型创建和文字测量。
                    if Defaults.shared.showDanmu, let str = json["info"][1].string {
                        let model = DanmakuTextCellModel(str: str)
                        sentDanmuModel(model)
                    }
                case "DM_INTERACTION":
                    guard Defaults.shared.showDanmu, let data = json["data"]["data"].string else { return }
                    let comboArr = JSON(parseJSON: data)["combo"]
                    for combo in comboArr.arrayValue {
                        if let str = combo["content"].string {
                            let model = DanmakuTextCellModel(str: str)
                            sentDanmuModel(model)
                        }
                    }
                case "SUPER_CHAT_MESSAGE":
                    recordHistory(LiveDanmuHistoryItem(superChat: json["data"]))
                    if Defaults.shared.showDanmu, let str = json["data"]["message"].string {
                        let model = DanmakuTextCellModel(str: str)
                        model.type = .top
                        model.displayTime = 60
                        sentDanmuModel(model)
                    }
                default:
                    break
                }
            }
    }

    private func recordHistory(_ item: LiveDanmuHistoryItem?) {
        guard let item, let historyStore else { return }
        historyStore.append(item)
    }

    private func sentDanmuModel(_ model: DanmakuTextCellModel) {
        if enableDanmuRemoveDup {
            if danmuSet.contains(model.text) {
                return
            }
            danmuSet.insert(model.text)
        }
        onSendTextModel.send(model)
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
            if case let .data(data) = message {
                parseData(data: data)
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
