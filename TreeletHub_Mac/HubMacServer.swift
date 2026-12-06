import Combine
import Foundation
import Network

@MainActor
final class HubMacServer: ObservableObject {
    private var listener: NWListener?
    private var cancellables = Set<AnyCancellable>()
    private var nextClientKey: UInt64 = 0

    private struct Client {
        var connection: NWConnection
        var buffer = Data()
        var paired = false
        var deviceName: String = "iPhone / iPad"
        var deviceId: String?
        var helloNonce: String?
        var peerKey: String = ""
    }

    private struct PairAttemptState {
        var failures = 0
        var lockedUntil: Date?
    }

    struct ConnectedDevice: Identifiable, Equatable {
        let id: UInt64
        let name: String
    }

    private var clients: [UInt64: Client] = [:]
    private var pairAttempts: [String: PairAttemptState] = [:]
    private var serverCertSHA256 = ""

    let gridStore: HubGridStore
    let pairingStore: HubPairingStore
    #if !APP_STORE
    let codexMicro: HubCodexMicroBridge?
    #endif
    /// 当前 Mac 订阅是否有效（由 HubSubscriptionManager 提供）。
    private let isSubscriptionActive: () -> Bool

    @Published private(set) var isListening = false
    @Published private(set) var lastError: String?
    @Published private(set) var connectedDevices: [ConnectedDevice] = []

    #if APP_STORE
    init(
        gridStore: HubGridStore,
        pairingStore: HubPairingStore,
        isSubscriptionActive: @escaping () -> Bool = { false }
    ) {
        self.gridStore = gridStore
        self.pairingStore = pairingStore
        self.isSubscriptionActive = isSubscriptionActive
        bindSharedObservers()
    }
    #else
    init(
        gridStore: HubGridStore,
        pairingStore: HubPairingStore,
        isSubscriptionActive: @escaping () -> Bool = { false },
        codexMicro: HubCodexMicroBridge? = nil
    ) {
        self.gridStore = gridStore
        self.pairingStore = pairingStore
        self.isSubscriptionActive = isSubscriptionActive
        self.codexMicro = codexMicro
        bindSharedObservers()
        self.codexMicro?.onStateChange { [weak self] in
            self?.broadcastCodexMicroState()
        }
    }
    #endif

    private func bindSharedObservers() {
        pairingStore.$pin
            .dropFirst()
            .sink { [weak self] _ in
                self?.disconnectAllClients()
            }
            .store(in: &cancellables)

        gridStore.$pages
            .sink { [weak self] _ in
                self?.broadcastLayout()
            }
            .store(in: &cancellables)
    }

    func start() {
        stop()
        lastError = nil
        let parameters: NWParameters
        do {
            let secured = try HubTLSChannel.serverParameters()
            parameters = secured.0
            serverCertSHA256 = secured.certSHA256
        } catch {
            lastError = error.localizedDescription
            return
        }
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            lastError = error.localizedDescription
            return
        }
        let name = Host.current().localizedName ?? "TreeletHub"
        listener.service = NWListener.Service(name: name, type: HubService.bonjourType)
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isListening = true
                case .failed(let err):
                    self.isListening = false
                    self.lastError = err.localizedDescription
                default:
                    break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in
                self?.accept(connection)
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for id in clients.keys {
            clients[id]?.connection.cancel()
        }
        clients.removeAll()
        connectedDevices = []
        isListening = false
    }

    private func accept(_ connection: NWConnection) {
        let id = nextClientKey
        nextClientKey += 1
        let peer = Self.peerKey(connection.endpoint)
        clients[id] = Client(connection: connection, peerKey: peer)
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.sendHello(to: id)
                case .failed, .cancelled:
                    self.removeClient(id)
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
        receiveNext(for: id)
    }

    private func sendHello(to clientId: UInt64) {
        let nonce = HubSecurePairing.makeNonce()
        clients[clientId]?.helloNonce = nonce
        send(
            .init(
                op: HubWireEnvelope.opHello,
                proto: HubSecurePairing.protocolVersion,
                nonce: nonce,
                certSHA256: serverCertSHA256
            ),
            to: clientId
        )
    }

    private func removeClient(_ id: UInt64) {
        clients[id]?.connection.cancel()
        clients[id] = nil
        refreshConnectedDevices()
    }

    func disconnectDevice(_ id: UInt64) {
        send(.init(op: HubWireEnvelope.opDisconnect, message: "Mac与你断开连接"), to: id)
        removeClient(id)
    }

    private func disconnectAllClients() {
        for (id, _) in clients {
            removeClient(id)
        }
    }

    private func refreshConnectedDevices() {
        let pairedClients = clients
            .filter { $0.value.paired }
            .sorted { $0.key < $1.key }
        var counts: [String: Int] = [:]
        for (_, client) in pairedClients {
            counts[client.deviceName, default: 0] += 1
        }
        connectedDevices = pairedClients.map { id, client in
            let needsDisambiguation = (counts[client.deviceName] ?? 0) > 1
            let name: String
            if needsDisambiguation, let deviceId = client.deviceId, !deviceId.isEmpty {
                name = "\(client.deviceName) · \(String(deviceId.suffix(4)))"
            } else {
                name = client.deviceName
            }
            return ConnectedDevice(id: id, name: name)
        }
    }

    private func receiveNext(for id: UInt64) {
        guard clients[id] != nil else { return }
        clients[id]?.connection.receive(minimumIncompleteLength: 1, maximumLength: 1024 * 1024) { [weak self] data, _, isComplete, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.deliverReceive(clientId: id, data: data, isComplete: isComplete, error: error)
            }
        }
    }

    private func deliverReceive(clientId: UInt64, data: Data?, isComplete: Bool, error: NWError?) {
        if let error {
            // 与 `HubIOSClient` 一致：对端关 socket、切后台、Wi‑Fi 抖动等常见为 POSIX reset/abort，不应当成服务器故障刷屏。
            if !isTransientPeerDisconnect(error) {
                lastError = error.localizedDescription
            }
            removeClient(clientId)
            return
        }
        if let data, !data.isEmpty {
            clients[clientId]?.buffer.append(data)
            flushBuffer(for: clientId)
        }
        if isComplete {
            removeClient(clientId)
            return
        }
        receiveNext(for: clientId)
    }

    private func flushBuffer(for id: UInt64) {
        while var buf = clients[id]?.buffer, let nl = buf.firstIndex(of: 10) {
            let line = buf[..<nl]
            buf.removeSubrange(buf.startIndex...nl)
            clients[id]?.buffer = buf
            if !line.isEmpty {
                handleLine(Data(line), clientId: id)
            }
        }
    }

    private func handleLine(_ data: Data, clientId: UInt64) {
        let env: HubWireEnvelope
        do {
            env = try HubWireCodec.decodeLine(data)
        } catch {
            send(.init(op: HubWireEnvelope.opError, message: "无效的消息格式"), to: clientId)
            return
        }

        switch env.op {
        case HubWireEnvelope.opPair:
            if isPairingLocked(clientId) {
                send(.init(op: HubWireEnvelope.opPairResult, ok: false, message: HubMacL10n.string("mac.pair.locked")), to: clientId)
                return
            }
            let ok = verifyPairProof(env, clientId: clientId)
            if !ok {
                recordPairFailure(clientId)
            } else {
                pairAttempts[clients[clientId]?.peerKey ?? ""] = PairAttemptState()
            }
            clients[clientId]?.paired = ok
            if ok {
                let fallback = Self.endpointLabel(clients[clientId]?.connection.endpoint)
                let incoming = env.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let incomingDeviceId = env.deviceId?.trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedDeviceId = (incomingDeviceId?.isEmpty == false ? incomingDeviceId : nil)
                clients[clientId]?.deviceId = normalizedDeviceId
                clients[clientId]?.deviceName = Self.makeDisplayDeviceName(
                    rawName: incoming,
                    fallback: fallback,
                    deviceId: normalizedDeviceId
                )
                removeDuplicatePairedClients(for: clientId)
            }
            refreshConnectedDevices()
            send(.init(op: HubWireEnvelope.opPairResult, ok: ok), to: clientId)
            if ok {
                sendLayout(to: clientId)
                #if !APP_STORE
                sendCodexMicroState(to: clientId)
                #endif
            }
        case HubWireEnvelope.opTap:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            guard let page = env.page,
                  let pageData = gridStore.pages.first(where: { $0.id == page })
            else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的页面"), to: clientId)
                return
            }
            guard let slot = env.slot, (0..<9).contains(slot) else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的格子"), to: clientId)
                return
            }
            let config = pageData.slots[slot]
            Task {
                do {
                    if config.kind == .shortcut {
                        guard let shortcut = config.shortcutKind else {
                            throw NSError(domain: "TreeletHub", code: 2001, userInfo: [NSLocalizedDescriptionKey: "该快捷操作配置无效"])
                        }
                        try await MacAppActivator.performShortcut(shortcut, payload: config.shortcutPayload, value: nil)
                    } else {
                        guard let bid = config.bundleIdentifier, !bid.isEmpty else {
                            throw NSError(domain: "TreeletHub", code: 2000, userInfo: [NSLocalizedDescriptionKey: "该格未配置应用"])
                        }
                        let bookmark = gridStore.bindingURL(for: bid)
                        try await MacAppActivator.activate(bundleIdentifier: bid, bookmarkURL: bookmark)
                    }
                } catch {
                    await MainActor.run {
                        self.send(.init(op: HubWireEnvelope.opError, message: error.localizedDescription), to: clientId)
                    }
                }
            }
        case HubWireEnvelope.opControl:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            guard let page = env.page,
                  let pageData = gridStore.pages.first(where: { $0.id == page }),
                  let slot = env.slot,
                  (0..<9).contains(slot)
            else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的控制目标"), to: clientId)
                return
            }
            let config = pageData.slots[slot]
            guard config.kind == .shortcut, let shortcut = config.shortcutKind else {
                send(.init(op: HubWireEnvelope.opError, message: "该格不是快捷操作"), to: clientId)
                return
            }
            Task {
                do {
                    try await MacAppActivator.performShortcut(shortcut, payload: env.command ?? config.shortcutPayload, value: env.value)
                } catch {
                    await MainActor.run {
                        self.send(.init(op: HubWireEnvelope.opError, message: error.localizedDescription), to: clientId)
                    }
                }
            }
        case HubWireEnvelope.opReorder:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            guard let page = env.page,
                  gridStore.pages.contains(where: { $0.id == page })
            else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的页面"), to: clientId)
                return
            }
            let pageTo = env.pageTo ?? page
            guard gridStore.pages.contains(where: { $0.id == pageTo }) else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的目标页面"), to: clientId)
                return
            }
            guard let from = env.from, let to = env.to,
                  (0..<9).contains(from), (0..<9).contains(to)
            else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的交换参数"), to: clientId)
                return
            }
            if page == pageTo, from == to {
                send(.init(op: HubWireEnvelope.opError, message: "无效的交换参数"), to: clientId)
                return
            }
            gridStore.swapSlots(page: page, at: from, withPage: pageTo, at: to)
        case HubWireEnvelope.opRequestLayout:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            sendLayout(to: clientId)
        case HubWireEnvelope.opGesture:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            let command = env.command ?? ""
            let gesture: HubGestureCommand?
            if let parsed = HubGestureCommand(rawValue: command) {
                gesture = parsed
            } else if command == "minimizeFront" {
                // 兼容旧版 iOS：原双指命令统一为显示桌面。
                gesture = .showDesktop
            } else {
                gesture = nil
            }
            guard let gesture else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的手势命令"), to: clientId)
                return
            }
            Task {
                do {
                    try await MacAppActivator.performGesture(gesture)
                } catch {
                    await MainActor.run {
                        self.send(.init(op: HubWireEnvelope.opError, message: error.localizedDescription), to: clientId)
                    }
                }
            }
        case HubWireEnvelope.opInput:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            #if APP_STORE
            send(
                .init(
                    op: HubWireEnvelope.opError,
                    message: HubMacL10n.string("mac.input.app_store_unavailable")
                ),
                to: clientId
            )
            #else
            guard isSubscriptionActive() else {
                send(
                    .init(
                        op: HubWireEnvelope.opError,
                        message: HubMacL10n.string("mac.input.subscription_required")
                    ),
                    to: clientId
                )
                return
            }
            do {
                try MacRemoteInputInjector.handle(env)
            } catch {
                if MacRemoteInputInjector.shouldSurfaceError() {
                    send(.init(op: HubWireEnvelope.opError, message: error.localizedDescription), to: clientId)
                }
            }
            #endif
        case HubWireEnvelope.opCodexMicro:
            guard clients[clientId]?.paired == true else {
                send(.init(op: HubWireEnvelope.opError, message: "未配对"), to: clientId)
                return
            }
            #if APP_STORE
            send(.init(op: HubWireEnvelope.opError, message: "Codex Micro 不可用"), to: clientId)
            return
            #else
            guard let bridge = codexMicro else {
                send(.init(op: HubWireEnvelope.opError, message: "Codex Micro 不可用"), to: clientId)
                return
            }
            #endif
            guard let command = HubCodexMicroWire.decodeCommand(env.message) else {
                send(.init(op: HubWireEnvelope.opError, message: "无效的 Codex Micro 指令"), to: clientId)
                return
            }
            #if !APP_STORE
            Task {
                do {
                    try await bridge.handle(command)
                    await MainActor.run {
                        self.sendCodexMicroState(to: clientId)
                    }
                } catch {
                    await MainActor.run {
                        self.send(.init(op: HubWireEnvelope.opError, message: error.localizedDescription), to: clientId)
                    }
                }
            }
            #endif
        default:
            send(.init(op: HubWireEnvelope.opError, message: "unsupportedOp:\(env.op)"), to: clientId)
        }
    }

    private func verifyPairProof(_ env: HubWireEnvelope, clientId: UInt64) -> Bool {
        guard env.proto == HubSecurePairing.protocolVersion else { return false }
        guard let proof = env.proof, let clientNonce = env.clientNonce, !proof.isEmpty, !clientNonce.isEmpty else {
            return false
        }
        guard let serverNonce = clients[clientId]?.helloNonce, !serverNonce.isEmpty else { return false }
        if let claimed = env.certSHA256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !claimed.isEmpty,
           claimed != serverCertSHA256.lowercased()
        {
            return false
        }
        guard pairingStore.verifyProof(
            serverNonce: serverNonce,
            clientNonce: clientNonce,
            certSHA256: serverCertSHA256,
            proof: proof
        ) else {
            return false
        }
        return true
    }

    private func isPairingLocked(_ clientId: UInt64) -> Bool {
        let key = clients[clientId]?.peerKey ?? ""
        guard let until = pairAttempts[key]?.lockedUntil else { return false }
        return until > Date()
    }

    private func recordPairFailure(_ clientId: UInt64) {
        let key = clients[clientId]?.peerKey ?? ""
        var state = pairAttempts[key] ?? PairAttemptState()
        state.failures += 1
        if state.failures >= 5 {
            let shift = min(state.failures - 5, 5)
            state.lockedUntil = Date().addingTimeInterval(TimeInterval(15 * (1 << shift)))
        }
        pairAttempts[key] = state
    }

    private static func peerKey(_ endpoint: NWEndpoint) -> String {
        "\(endpoint)"
    }

    private func send(_ envelope: HubWireEnvelope, to clientId: UInt64) {
        guard let data = try? HubWireCodec.encodeLine(envelope) else { return }
        guard let conn = clients[clientId]?.connection else { return }
        conn.send(content: data, isComplete: false, completion: .contentProcessed { _ in })
    }

    private func sendLayout(to clientId: UInt64) {
        let env = HubWireEnvelope(
            op: HubWireEnvelope.opLayout,
            pages: gridStore.pagesForWire(),
            subscriptionActive: isSubscriptionActive(),
            remoteInputAvailable: HubDistribution.includesRemoteInput && isSubscriptionActive()
        )
        send(env, to: clientId)
    }

    private func sendCodexMicroState(to clientId: UInt64) {
        #if !APP_STORE
        guard let bridge = codexMicro else { return }
        send(bridge.snapshotEnvelope(), to: clientId)
        #else
        _ = clientId
        #endif
    }

    private func broadcastCodexMicroState() {
        #if !APP_STORE
        guard let bridge = codexMicro else { return }
        guard let data = try? HubWireCodec.encodeLine(bridge.snapshotEnvelope()) else { return }
        for id in clients.keys {
            guard clients[id]?.paired == true else { continue }
            clients[id]?.connection.send(content: data, isComplete: false, completion: .contentProcessed { _ in })
        }
        #endif
    }

    private func broadcastLayout() {
        guard let data = try? HubWireCodec.encodeLine(
            HubWireEnvelope(
                op: HubWireEnvelope.opLayout,
                pages: gridStore.pagesForWire(),
                subscriptionActive: isSubscriptionActive(),
                remoteInputAvailable: HubDistribution.includesRemoteInput && isSubscriptionActive()
            )
        ) else { return }
        for id in clients.keys {
            guard clients[id]?.paired == true else { continue }
            clients[id]?.connection.send(content: data, isComplete: false, completion: .contentProcessed { _ in })
        }
    }

    /// 订阅状态等变更时向已配对客户端重发 layout（刷新 `subscriptionActive`）。
    func publishLayoutToPairedClients() {
        broadcastLayout()
    }

    /// 客户端正常或异常断线时，`receive` 常回报 `ECONNRESET`(54) 等；与布局广播等活动同时出现时易被误判为「添加 App 出错」。
    private func isTransientPeerDisconnect(_ error: NWError) -> Bool {
        if case .posix(let code) = error {
            switch code {
            case .ECONNABORTED, .ECONNRESET, .ENOTCONN, .ECONNREFUSED, .EPIPE, .ETIMEDOUT:
                return true
            default:
                break
            }
        }
        if case .tls = error { return true }
        return false
    }

    private static func endpointLabel(_ endpoint: NWEndpoint?) -> String {
        guard let endpoint else { return "iPhone / iPad" }
        switch endpoint {
        case .service(let name, _, _, _):
            return name
        case .hostPort(let host, _):
            return "\(host)"
        default:
            return "iPhone / iPad"
        }
    }

    private static func makeDisplayDeviceName(rawName: String?, fallback: String, deviceId: String?) -> String {
        let trimmed = rawName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (trimmed?.isEmpty == false ? trimmed! : fallback)
        let lower = base.lowercased()
        let isGeneric = lower == "iphone" || lower == "ipad" || lower == "iphone / ipad"
        guard isGeneric else { return base }
        guard let deviceId, !deviceId.isEmpty else { return base }
        let suffix = String(deviceId.suffix(4))
        return "\(base) · \(suffix)"
    }

    /// 同一设备重连时，保留最新连接，移除旧连接，避免设备列表出现重复条目。
    private func removeDuplicatePairedClients(for currentClientId: UInt64) {
        guard let currentDeviceId = clients[currentClientId]?.deviceId, !currentDeviceId.isEmpty else { return }
        let duplicates: [UInt64] = clients
            .filter { id, client in
                id != currentClientId && client.paired && client.deviceId == currentDeviceId
            }
            .map(\.key)
        for id in duplicates {
            clients[id]?.connection.cancel()
            clients[id] = nil
        }
    }
}
