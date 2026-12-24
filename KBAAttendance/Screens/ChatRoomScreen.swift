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

    private let brandGreen = Color(red: 0.07, green: 0.45, blue: 0.20)

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(messages.enumerated()), id: \.element.id) { idx, msg in
                            let prevMsg: ChatMessage? = idx > 0 ? messages[idx - 1] : nil
                            let isMine = msg.sender_id == (store.session.userId ?? "")
                            let showDateHeader = shouldShowDateHeader(current: msg.created_at, previous: prevMsg?.created_at)
                            let isFirstInGroup = showDateHeader || prevMsg == nil || prevMsg?.sender_id != msg.sender_id

                            if showDateHeader {
                                dateSeparator(for: msg.created_at)
                                    .padding(.vertical, 8)
                            }

                            MessageBubble(
                                message: msg,
                                isMine: isMine,
                                showSenderHeader: !isMine && isFirstInGroup,
                                senderName: senderNames[msg.sender_id],
                                onOpenImage: { url in previewImageUrl = url },
                                onOpenFile: { url in
                                    if let u = URL(string: url) {
                                        UIApplication.shared.open(u)
                                    }
                                }
                            )
                            .padding(.top, isFirstInGroup && !showDateHeader ? 8 : 1)
                            .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                }
                .background(Color(.systemGroupedBackground))
                .onChange(of: messages.count) { _ in
                    if let last = messages.last {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()

            HStack(alignment: .center, spacing: 10) {
                TextField("Nhập tin nhắn…", text: $input)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(22)

                let canSend = !isSending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button(action: sendMessage) {
                    ZStack {
                        Circle()
                            .fill(canSend ? brandGreen : Color(.systemGray4))
                            .frame(width: 38, height: 38)
                        if isSending {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .offset(x: -1, y: 1)
                        }
                    }
                }
                .disabled(!canSend)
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
                                VStack(spacing: 8) {
                                    Image(systemName: "photo").font(.largeTitle).foregroundColor(.gray)
                                    Text("Không tải được ảnh").foregroundColor(.white)
                                }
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

    @ViewBuilder
    private func dateSeparator(for iso: String?) -> some View {
        let label = formatDateSection(iso)
        if !label.isEmpty {
            HStack {
                Spacer()
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Capsule())
                Spacer()
            }
        }
    }

    private func shouldShowDateHeader(current: String?, previous: String?) -> Bool {
        guard let cDate = parseIsoDate(current) else { return false }
        guard let pDate = parseIsoDate(previous) else { return true }
        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return !cal.isDate(cDate, inSameDayAs: pDate)
    }

    private func formatDateSection(_ iso: String?) -> String {
        guard let date = parseIsoDate(iso) else { return "" }
        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        if cal.isDateInToday(date) { return "Hôm nay" }
        if cal.isDateInYesterday(date) { return "Hôm qua" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "dd/MM/yyyy"
        return f.string(from: date)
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
            let hasNewIncoming = fresh.contains { !knownMessageIds.contains($0.id) && $0.sender_id != myId }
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
                await MainActor.run { input = "" }
                let fresh = try await SupabaseApi.shared.getMessages(conversationId: conversationId)
                await MainActor.run {
                    handleFreshMessages(fresh)
                    isSending = false
                }
            } catch {
                await MainActor.run { isSending = false }
            }
        }
    }
}

private func parseIsoDate(_ iso: String?) -> Date? {
    guard let iso = iso, !iso.isEmpty else { return nil }
    let clean = iso.components(separatedBy: ".").first?.components(separatedBy: "+").first?.replacingOccurrences(of: "Z", with: "") ?? ""
    let inFmt = DateFormatter()
    inFmt.locale = Locale(identifier: "en_US_POSIX")
    inFmt.timeZone = TimeZone(identifier: "UTC")
    inFmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return inFmt.date(from: clean)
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
    guard let d = parseIsoDate(iso) else { return "" }
    let outFmt = DateFormatter()
    outFmt.locale = Locale(identifier: "vi_VN")
    outFmt.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
    outFmt.dateFormat = "HH:mm"
    return outFmt.string(from: d)
}

private struct MessageBubble: View {
    let message: ChatMessage
    let isMine: Bool
    let showSenderHeader: Bool
    let senderName: String?
    let onOpenImage: (String) -> Void
    let onOpenFile: (String) -> Void

    private let brandGreen = Color(red: 0.07, green: 0.45, blue: 0.20)

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isMine {
                Spacer(minLength: 52)
            } else {
                if showSenderHeader {
                    let initial = String((senderName ?? "T").prefix(1)).uppercased()
                    Circle()
                        .fill(brandGreen.opacity(0.15))
                        .frame(width: 28, height: 28)
                        .overlay(
                            Text(initial)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(brandGreen)
                        )
                } else {
                    Spacer().frame(width: 28)
                }
            }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                if showSenderHeader && !isMine {
                    Text((senderName?.isEmpty == false ? senderName! : "Thành viên"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.leading, 4)
                }

                VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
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
                                                .frame(maxWidth: 235, minHeight: 130, maxHeight: 220)
                                                .clipped()
                                                .cornerRadius(12)
                                        case .failure:
                                            HStack(spacing: 6) {
                                                Image(systemName: "photo")
                                                Text(message.attachment_name ?? "Không tải được ảnh")
                                            }
                                            .font(.caption)
                                            .foregroundColor(isMine ? .white : .primary)
                                        default:
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(Color.gray.opacity(0.18))
                                                .frame(width: 180, height: 130)
                                                .overlay(ProgressView())
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    onOpenFile(resolvedUrl)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.fill")
                                            .font(.system(size: 15))
                                            .foregroundColor(isMine ? .white : brandGreen)
                                            .padding(7)
                                            .background((isMine ? Color.white : brandGreen).opacity(0.16))
                                            .cornerRadius(8)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(message.attachment_name ?? "Tệp đính kèm")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(isMine ? .white : .primary)
                                                .lineLimit(1)
                                            Text("Chạm để mở")
                                                .font(.system(size: 10))
                                                .foregroundColor(isMine ? Color.white.opacity(0.75) : .secondary)
                                        }
                                    }
                                    .padding(8)
                                    .background((isMine ? Color.white : Color.primary).opacity(0.08))
                                    .cornerRadius(10)
                                }
                                .buttonStyle(.plain)
                            }
                        } else if let att = message.attachment_name, !att.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "paperclip")
                                Text(att)
                            }
                            .font(.subheadline)
                            .foregroundColor(isMine ? .white : .primary)
                        }

                        if let content = message.content, !content.isEmpty {
                            Text(content)
                                .font(.system(size: 15))
                                .foregroundColor(isMine ? .white : .primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(spacing: 4) {
                        if message.edited_at != nil && message.deleted_at == nil {
                            Text("đã sửa ·")
                                .font(.system(size: 10))
                                .foregroundColor(isMine ? Color.white.opacity(0.7) : .secondary)
                        }
                        let timeText = formatMessageTime(message.created_at)
                        if !timeText.isEmpty {
                            Text(timeText)
                                .font(.system(size: 10))
                                .foregroundColor(isMine ? Color.white.opacity(0.75) : .secondary)
                        }
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 17)
                        .fill(isMine ? brandGreen : Color(.systemBackground))
                        .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)
                )
            }

            if !isMine { Spacer(minLength: 48) }
        }
    }
}
