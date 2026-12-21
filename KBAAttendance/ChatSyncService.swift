import Foundation
import SwiftUI
import UIKit

@MainActor
final class ChatSyncService: ObservableObject {
    static let shared = ChatSyncService()

    @Published var totalUnread: Int = 0
    @Published var conversations: [ChatConversation] = []
    @Published var currentActiveRoomId: String? = nil

    private var syncTask: Task<Void, Never>? = nil
    private var heartbeatTask: Task<Void, Never>? = nil
    private var wsTask: URLSessionWebSocketTask? = nil
    private var wsSession: URLSession = URLSession(configuration: .default)
    private var activeUserId: String? = nil
    private var refCounter = 1

    private var isFirstSync = true
    private var lastMessageTimestamps: [String: String] = [:]
    private var alertedNotifIds = Set<String>()
    private var alertedMsgIds = Set<String>()
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid

    init() {
        setupLifecycleObservers()
    }

    private func setupLifecycleObservers() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in Task { @MainActor [weak self] in self?.handleDidEnterBackground() } }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in Task { @MainActor [weak self] in self?.handleWillEnterForeground() } }
    }

    func start(userId: String) {
        stop()
        activeUserId = userId
        isFirstSync = true
        connectWebSocket(userId: userId)
        syncTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.performSync(userId: userId)
                try? await Task.sleep(nanoseconds: 15_000_000_000) // 15s lightweight sync
            }
        }
    }

    func stop() {
        syncTask?.cancel()
        syncTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        activeUserId = nil
    }

    private func connectWebSocket(userId: String) {
        wsTask?.cancel(with: .goingAway, reason: nil)
        heartbeatTask?.cancel()

        Task {
            guard let token = await SupabaseApi.shared.currentToken, !token.isEmpty else { return }
            let host = URL(string: Config.supabaseURL)?.host ?? ""
            guard !host.isEmpty,
                  let wsUrl = URL(string: "wss://\(host)/realtime/v1/websocket?apikey=\(Config.supabaseAnonKey)&vsn=1.0.0") else {
                return
            }

            let task = wsSession.webSocketTask(with: wsUrl)
            self.wsTask = task
            task.resume()

            // Join chat_messages & notifications channels
            sendPhxJoin(task: task, topic: "realtime:public:chat_messages", table: "chat_messages", token: token)
            sendPhxJoin(task: task, topic: "realtime:public:notifications", table: "notifications", token: token)

            heartbeatTask = Task { [weak self, weak task] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 25_000_000_000)
                    guard let self = self, let task = task else { break }
                    self.refCounter += 1
                    let hb: [String: Any] = ["topic": "phoenix", "event": "heartbeat", "payload": [:], "ref": "\(self.refCounter)"]
                    if let d = try? JSONSerialization.data(withJSONObject: hb),
                       let s = String(data: d, encoding: .utf8) {
                        try? await task.send(.string(s))
                    }
                }
            }

            listenWebSocket(task: task, userId: userId)
        }
    }

    private func sendPhxJoin(task: URLSessionWebSocketTask, topic: String, table: String, token: String) {
        refCounter += 1
        let join: [String: Any] = [
            "topic": topic,
            "event": "phx_join",
            "payload": [
                "config": [
                    "postgres_changes": [
                        ["event": "INSERT", "schema": "public", "table": table]
                    ]
                ],
                "access_token": token
            ],
            "ref": "\(refCounter)"
        ]
        if let d = try? JSONSerialization.data(withJSONObject: join),
           let s = String(data: d, encoding: .utf8) {
            task.send(.string(s)) { _ in }
        }
    }

    private func listenWebSocket(task: URLSessionWebSocketTask, userId: String) {
        task.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message {
                        self.handleWsText(text, userId: userId)
                    }
                    self.listenWebSocket(task: task, userId: userId)
                case .failure:
                    // Reconnect after 5s if still active
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    if let uid = self.activeUserId {
                        self.connectWebSocket(userId: uid)
                    }
                }
            }
        }
    }

    private func handleWsText(_ raw: String, userId: String) {
        guard let data = raw.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = root["event"] as? String, event == "postgres_changes",
              let payload = root["payload"] as? [String: Any],
              let inner = payload["data"] as? [String: Any],
              let type = inner["type"] as? String, type == "INSERT",
              let table = inner["table"] as? String,
              let record = inner["record"] as? [String: Any] else {
            return
        }

        if table == "chat_messages" {
            let msgId = (record["id"] as? String) ?? ""
            let senderId = (record["sender_id"] as? String) ?? ""
            let convId = (record["conversation_id"] as? String) ?? ""
            let content = (record["content"] as? String) ?? "Có tin nhắn mới"
            guard !msgId.isEmpty, !convId.isEmpty, senderId != userId else { return }
            guard !alertedMsgIds.contains(msgId) else { return }
            alertedMsgIds.insert(msgId)

            NotificationCenter.default.post(name: .kbaPushReceived, object: nil)
            if currentActiveRoomId != convId {
                Task {
                    let names = await SupabaseApi.shared.getSenderNames(userIds: [senderId])
                    let title = names[senderId] ?? "Tin nhắn mới"
                    NotificationManager.shared.triggerMessageNotification(
                        title: title,
                        body: content,
                        conversationId: convId
                    )
                    await self.performSync(userId: userId)
                }
            }
        } else if table == "notifications" {
            let targetUid = (record["user_id"] as? String) ?? ""
            let notifId = (record["id"] as? String) ?? ""
            guard targetUid == userId, !notifId.isEmpty else { return }
            guard !alertedNotifIds.contains(notifId) else { return }
            alertedNotifIds.insert(notifId)

            let title = (record["title"] as? String) ?? "Thông báo mới"
            let body = (record["message"] as? String) ?? ""
            NotificationManager.shared.triggerSystemNotification(id: notifId, title: title, body: body)
            NotificationCenter.default.post(name: .kbaPushReceived, object: nil)
        }
    }

    func performSync(userId: String) async {
        do {
            async let convReq = SupabaseApi.shared.getConversations()
            async let notifReq = SupabaseApi.shared.getNotifications(userId: userId, limit: 20)
            let fresh = try await convReq
            let notifs = (try? await notifReq) ?? []
            await MainActor.run {
                self.processFreshConversations(fresh, userId: userId)
                self.processFreshNotifications(notifs)
            }
        } catch {
            // Ignore network drop
        }
    }

    private func processFreshNotifications(_ notifs: [AppNotification]) {
        if isFirstSync {
            for n in notifs { alertedNotifIds.insert(n.id) }
            return
        }
        for n in notifs where !n.isRead && !alertedNotifIds.contains(n.id) {
            alertedNotifIds.insert(n.id)
            NotificationManager.shared.triggerSystemNotification(id: n.id, title: n.safeTitle, body: n.safeMessage)
            NotificationCenter.default.post(name: .kbaPushReceived, object: nil)
        }
    }

    private func processFreshConversations(_ fresh: [ChatConversation], userId: String) {
        let unreadSum = fresh.reduce(0) { $0 + ($1.unread_count ?? 0) }
        self.totalUnread = unreadSum
        self.conversations = fresh

        UIApplication.shared.applicationIconBadgeNumber = unreadSum

        for c in fresh {
            let lastCreatedAt = c.last_message?.created_at ?? ""
            let prevCreatedAt = lastMessageTimestamps[c.id]

            if !isFirstSync && !lastCreatedAt.isEmpty && lastCreatedAt != prevCreatedAt {
                let senderId = c.last_message?.sender_id ?? ""
                if senderId != userId {
                    let title = c.resolvedTitle(myUserId: userId)
                    let preview: String
                    if let content = c.last_message?.content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        preview = content
                    } else if let att = c.last_message?.attachment_name, !att.isEmpty {
                        preview = "[Tệp] \(att)"
                    } else {
                        preview = "Đã gửi một tin nhắn mới"
                    }

                    if currentActiveRoomId != c.id {
                        NotificationManager.shared.triggerMessageNotification(
                            title: title,
                            body: preview,
                            conversationId: c.id
                        )
                    }
                    NotificationCenter.default.post(name: .kbaPushReceived, object: nil)
                }
            }

            if !lastCreatedAt.isEmpty {
                lastMessageTimestamps[c.id] = lastCreatedAt
            }
        }

        isFirstSync = false
    }

    private func handleDidEnterBackground() {
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "ChatSyncTask") { [weak self] in
            if let bgId = self?.backgroundTaskId, bgId != .invalid {
                UIApplication.shared.endBackgroundTask(bgId)
                self?.backgroundTaskId = .invalid
            }
        }
    }

    private func handleWillEnterForeground() {
        if backgroundTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskId)
            backgroundTaskId = .invalid
        }
        SoundManager.shared.prepareAudio()
        if let uid = activeUserId {
            connectWebSocket(userId: uid)
            Task { await performSync(userId: uid) }
        }
    }
}
