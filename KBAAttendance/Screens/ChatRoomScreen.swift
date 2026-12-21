import SwiftUI

struct ChatRoomScreen: View {
    let conversationId: String
    let title: String
    @EnvironmentObject var store: SessionStore

    @State private var messages: [ChatMessage] = []
    @State private var senderNames: [String: String] = [:]
    @State private var input = ""
    @State private var isSending = false
    @State private var knownMessageIds = Set<String>()
    @State private var isFirstLoad = true
    @State private var isPolling = true
    @State private var previewImageUrl: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(messages) { msg in
                            let isMine = msg.sender_id == (store.session.userId ?? "")
                            MessageBubble(
                                message: msg,
                                isMine: isMine,
                                senderName: senderNames[msg.sender_id],
                                onOpenImage: { url in previewImageUrl = url },
                                onOpenFile: { url in
                                    if let u = URL(string: url) {
                                        UIApplication.shared.open(u)
                                    }
                                }
                            )
                            .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField("Nhập tin nhắn…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 36)

                Button(action: sendMessage) {
                    if isSending {
                        ProgressView()
                            .tint(Color(red: 0.07, green: 0.45, blue: 0.20))
                            .frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 18))
                            .foregroundColor(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .gray : Color(red: 0.07, green: 0.45, blue: 0.20))
                            .frame(width: 32, height: 32)
                    }
                }
                .disabled(isSending || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.systemBackground))
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(
            get: { previewImageUrl != nil },
            set: { if !$0 { previewImageUrl = nil } }
        )) {
            if let raw = previewImageUrl, let url = URL(string: raw) {
                NavigationView {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let img):
                                img.resizable().scaledToFit()
                            case .failure:
                                Text("Không tải được ảnh").foregroundColor(.white)
                            default:
                                ProgressView().tint(.white)
                            }
                        }
                    }
                    .navigationTitle("Xem hình ảnh")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Đóng") { previewImageUrl = nil }
                        }
                    }
                }
                .navigationViewStyle(.stack)
            }
        }
        .task {
            await pollMessages()
        }
        .onAppear {
            ChatSyncService.shared.currentActiveRoomId = conversationId
        }
        .onDisappear {
            isPolling = false
            ChatSyncService.shared.currentActiveRoomId = nil
        }
    }

    private func pollMessages() async {
        isPolling = true
        while isPolling {
            do {
                let fresh = try await SupabaseApi.shared.getMessages(conversationId: conversationId)
                let currentNames = senderNames
                let missingIds = fresh.map { $0.sender_id }.filter { currentNames[$0] == nil }
                if !missingIds.isEmpty {
                    let fetched = await SupabaseApi.shared.getSenderNames(userIds: missingIds)
                    var updatedNames = currentNames
                    for (k, v) in fetched { updatedNames[k] = v }
                    await MainActor.run {
                        senderNames = updatedNames
                    }
                }
                await MainActor.run {
                    handleFreshMessages(fresh)
                }
                try? await SupabaseApi.shared.markAsRead(conversationId: conversationId)
            } catch {
                // Ignore network glitch
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    private func handleFreshMessages(_ fresh: [ChatMessage]) {
        let myId = store.session.userId ?? ""

        if !isFirstLoad {
            var hasNewIncoming = false
            for m in fresh {
                if !knownMessageIds.contains(m.id) && m.sender_id != myId {
                    hasNewIncoming = true
                    break
                }
            }
            if hasNewIncoming {
                SoundManager.shared.playMessageSound()
            }
        }

        messages = fresh
        knownMessageIds = Set(fresh.map { $0.id })
        isFirstLoad = false
    }

    private func sendMessage() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let myId = store.session.userId else { return }

        isSending = true
        let payload = ChatSendPayload(
            conversation_id: conversationId,
            sender_id: myId,
            content: text
        )

        Task {
            do {
                _ = try await SupabaseApi.shared.sendMessage(payload: payload)
                await MainActor.run {
                    input = ""
                }
                let fresh = try await SupabaseApi.shared.getMessages(conversationId: conversationId)
                await MainActor.run {
                    handleFreshMessages(fresh)
                    isSending = false
                }
            } catch {
                await MainActor.run {
                    isSending = false
                }
            }
        }
    }
}

private func normalizeChatAttachmentUrl(_ rawUrl: String?) -> String? {
    guard let raw = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
    if let regex = try? NSRegularExpression(pattern: "drive\\.google\\.com/file/d/([^/]+)", options: []),
       let match = regex.firstMatch(in: raw, options: [], range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
       match.numberOfRanges > 1,
       let r = Range(match.range(at: 1), in: raw) {
        return "https://drive.google.com/uc?export=view&id=\(raw[r])"
    }
    if let regex = try? NSRegularExpression(pattern: "drive\\.google\\.com/open\\?id=([^&]+)", options: []),
       let match = regex.firstMatch(in: raw, options: [], range: NSRange(raw.startIndex..<raw.endIndex, in: raw)),
       match.numberOfRanges > 1,
       let r = Range(match.range(at: 1), in: raw) {
        return "https://drive.google.com/uc?export=view&id=\(raw[r])"
    }
    return raw
}

private func isImageAttachment(url: String?, name: String?, type: String?) -> Bool {
    if let t = type?.lowercased(), t.hasPrefix("image/") { return true }
    let target = (name ?? url ?? "").lowercased()
    return target.hasSuffix(".png") || target.hasSuffix(".jpg") || target.hasSuffix(".jpeg")
        || target.hasSuffix(".webp") || target.hasSuffix(".gif")
        || target.contains(".png?") || target.contains(".jpg?") || target.contains(".jpeg?")
}

private func formatMessageTime(_ iso: String?) -> String {
    guard let iso = iso, !iso.isEmpty else { return "" }
    let clean = iso.components(separatedBy: ".").first?.components(separatedBy: "+").first?.replacingOccurrences(of: "Z", with: "") ?? ""
    let inFmt = DateFormatter()
    inFmt.locale = Locale(identifier: "en_US_POSIX")
    inFmt.timeZone = TimeZone(identifier: "UTC")
    inFmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    guard let d = inFmt.date(from: clean) else { return "" }
    let outFmt = DateFormatter()
    outFmt.locale = Locale(identifier: "vi_VN")
    outFmt.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
    outFmt.dateFormat = "HH:mm"
    return outFmt.string(from: d)
}

private struct MessageBubble: View {
    let message: ChatMessage
    let isMine: Bool
    let senderName: String?
    let onOpenImage: (String) -> Void
    let onOpenFile: (String) -> Void

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 40) }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                if !isMine {
                    Text((senderName?.isEmpty == false ? senderName! : "Thành viên"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(red: 0.07, green: 0.45, blue: 0.20))
                }

                if message.deleted_at != nil {
                    Text("Tin nhắn đã được thu hồi")
                        .font(.subheadline)
                        .italic()
                        .foregroundColor(isMine ? Color.white.opacity(0.8) : Color.secondary)
                } else {
                    if let resolvedUrl = normalizeChatAttachmentUrl(message.attachment_url) {
                        if isImageAttachment(url: resolvedUrl, name: message.attachment_name, type: message.attachment_type),
                           let imgUrl = URL(string: resolvedUrl) {
                            Button {
                                onOpenImage(resolvedUrl)
                            } label: {
                                AsyncImage(url: imgUrl) { phase in
                                    switch phase {
                                    case .success(let image):
                                        image
                                            .resizable()
                                            .scaledToFill()
                                            .frame(maxWidth: 240, minHeight: 120, maxHeight: 220)
                                            .clipped()
                                            .cornerRadius(10)
                                    case .failure:
                                        HStack(spacing: 4) {
                                            Image(systemName: "photo")
                                            Text(message.attachment_name ?? "Không tải được ảnh")
                                        }
                                        .font(.caption)
                                        .foregroundColor(isMine ? .white : .primary)
                                    default:
                                        ProgressView()
                                            .frame(width: 160, height: 120)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                onOpenFile(resolvedUrl)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "paperclip")
                                    Text(message.attachment_name ?? "Tệp đính kèm")
                                        .lineLimit(1)
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(isMine ? .white : .primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background((isMine ? Color.white : Color.primary).opacity(0.12))
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    } else if let att = message.attachment_name, !att.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "paperclip")
                            Text("[Tệp] \(att)")
                        }
                        .font(.subheadline)
                        .foregroundColor(isMine ? .white : .primary)
                    }

                    if let content = message.content, !content.isEmpty {
                        Text(content)
                            .font(.body)
                            .foregroundColor(isMine ? .white : .primary)
                    }
                }

                if message.edited_at != nil && message.deleted_at == nil {
                    Text("(đã chỉnh sửa)")
                        .font(.caption2)
                        .foregroundColor(isMine ? Color.white.opacity(0.7) : Color.secondary)
                }

                let timeText = formatMessageTime(message.created_at)
                if !timeText.isEmpty {
                    Text(timeText)
                        .font(.system(size: 10))
                        .foregroundColor(isMine ? Color.white.opacity(0.7) : Color.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isMine ? Color(red: 0.07, green: 0.45, blue: 0.20) : Color(.secondarySystemBackground))
            .cornerRadius(14)

            if !isMine { Spacer(minLength: 40) }
        }
    }
}
