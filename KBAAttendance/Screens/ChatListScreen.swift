import SwiftUI

struct ChatListScreen: View {
    @EnvironmentObject var store: SessionStore
    @State private var conversations: [ChatConversation] = []
    @State private var loading = true
    @State private var searchQuery = ""
    @State private var isPolling = true
    @State private var previousTotalUnread = 0
    @State private var isFirstLoad = true

    private let brandGreen = Color(red: 0.07, green: 0.45, blue: 0.20)

    private var filteredConversations: [ChatConversation] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myUserId = store.session.userId ?? ""
        if q.isEmpty { return conversations }
        return conversations.filter { c in
            c.resolvedTitle(myUserId: myUserId).lowercased().contains(q)
                || messagePreview(c.last_message).lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !conversations.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    TextField("Tìm kiếm cuộc trò chuyện…", text: $searchQuery)
                        .font(.subheadline)
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }

            if loading && conversations.isEmpty {
                Spacer()
                ProgressView("Đang tải tin nhắn…")
                Spacer()
            } else if filteredConversations.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(brandGreen.opacity(0.1))
                            .frame(width: 84, height: 84)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 36))
                            .foregroundColor(brandGreen)
                    }
                    Text(searchQuery.isEmpty ? "Chưa có cuộc trò chuyện nào" : "Không tìm thấy cuộc trò chuyện")
                        .font(.headline)
                    if searchQuery.isEmpty {
                        Text("Nhấn nút + để nhắn tin hoặc tạo nhóm mới với đồng nghiệp.")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 24)
                        NavigationLink(destination: NewChatScreen()) {
                            Label("Bắt đầu trò chuyện", systemImage: "square.and.pencil")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 11)
                                .background(brandGreen)
                                .cornerRadius(22)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding()
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredConversations) { c in
                            let myUserId = store.session.userId ?? ""
                            let title = c.resolvedTitle(myUserId: myUserId)
                            let preview = messagePreview(c.last_message)
                            let unread = c.unread_count ?? 0
                            let isGroup = c.is_group == true
                            let timeLabel = formatListTime(c.last_message?.created_at ?? c.last_message_at)

                            NavigationLink(destination: ChatRoomScreen(conversationId: c.id, title: title)) {
                                HStack(spacing: 12) {
                                    ZStack(alignment: .bottomTrailing) {
                                        Circle()
                                            .fill(avatarColor(for: title).opacity(0.16))
                                            .frame(width: 52, height: 52)
                                            .overlay(
                                                Text(initials(for: title))
                                                    .font(.system(size: 18, weight: .bold))
                                                    .foregroundColor(avatarColor(for: title))
                                            )
                                        if isGroup {
                                            Image(systemName: "person.2.fill")
                                                .font(.system(size: 9))
                                                .foregroundColor(.white)
                                                .padding(4)
                                                .background(brandGreen)
                                                .clipShape(Circle())
                                                .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                                        }
                                    }

                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(alignment: .center) {
                                            Text(title)
                                                .font(.system(size: 16, weight: unread > 0 ? .bold : .semibold))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            Spacer()
                                            if !timeLabel.isEmpty {
                                                Text(timeLabel)
                                                    .font(.system(size: 12, weight: unread > 0 ? .semibold : .regular))
                                                    .foregroundColor(unread > 0 ? brandGreen : .secondary)
                                            }
                                        }

                                        HStack(alignment: .center, spacing: 8) {
                                            Text(preview.isEmpty ? "Chưa có tin nhắn" : preview)
                                                .font(.system(size: 14, weight: unread > 0 ? .medium : .regular))
                                                .foregroundColor(unread > 0 ? .primary : .secondary)
                                                .lineLimit(1)
                                            Spacer()
                                            if unread > 0 {
                                                Text(unread > 99 ? "99+" : "\(unread)")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(brandGreen)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 14)
                                        .fill(unread > 0 ? brandGreen.opacity(0.06) : Color(.secondarySystemBackground).opacity(0.7))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle("Chat nội bộ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(destination: NewChatScreen()) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 16, weight: .semibold))
                }
            }
        }
        .task {
            await pollConversations()
        }
        .onDisappear {
            isPolling = false
        }
    }

    private func initials(for name: String) -> String {
        let parts = name.split(separator: " ").filter { !$0.isEmpty }
        if parts.count >= 2, let f = parts.first?.first, let l = parts.last?.first {
            return "\(f)\(l)".uppercased()
        }
        return String(name.prefix(1)).uppercased()
    }

    private func avatarColor(for name: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.07, green: 0.45, blue: 0.20),
            Color(red: 0.08, green: 0.42, blue: 0.72),
            Color(red: 0.56, green: 0.27, blue: 0.68),
            Color(red: 0.80, green: 0.36, blue: 0.12),
            Color(red: 0.05, green: 0.52, blue: 0.48)
        ]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[abs(sum) % palette.count]
    }

    private func messagePreview(_ lm: ChatLastMessage?) -> String {
        guard let m = lm else { return "" }
        if let c = m.content, !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return c.replacingOccurrences(of: "\n", with: " ")
        }
        if let a = m.attachment_name, !a.isEmpty {
            let lower = a.lowercased()
            if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".webp") {
                return "📷 Hình ảnh"
            }
            return "📎 \(a)"
        }
        return ""
    }

    private func formatListTime(_ iso: String?) -> String {
        guard let iso = iso, !iso.isEmpty else { return "" }
        let clean = iso.components(separatedBy: ".").first?.components(separatedBy: "+").first?.replacingOccurrences(of: "Z", with: "") ?? ""
        let inFmt = DateFormatter()
        inFmt.locale = Locale(identifier: "en_US_POSIX")
        inFmt.timeZone = TimeZone(identifier: "UTC")
        inFmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let date = inFmt.date(from: clean) else { return "" }

        var cal = Calendar.current
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "vi_VN")
        outFmt.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")

        if cal.isDateInToday(date) {
            outFmt.dateFormat = "HH:mm"
            return outFmt.string(from: date)
        } else if cal.isDateInYesterday(date) {
            return "Hôm qua"
        } else {
            outFmt.dateFormat = "dd/MM"
            return outFmt.string(from: date)
        }
    }

    private func pollConversations() async {
        isPolling = true
        while isPolling {
            do {
                let fresh = try await SupabaseApi.shared.getConversations()
                await MainActor.run {
                    handleFreshConversations(fresh)
                }
            } catch {
                // Ignore network glitch
            }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        }
    }

    private func handleFreshConversations(_ fresh: [ChatConversation]) {
        let totalUnread = fresh.reduce(0) { $0 + ($1.unread_count ?? 0) }
        if !isFirstLoad && totalUnread > previousTotalUnread {
            SoundManager.shared.playMessageSound()
        }
        previousTotalUnread = totalUnread
        conversations = fresh
        loading = false
        isFirstLoad = false
    }
}
