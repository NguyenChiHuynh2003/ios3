import SwiftUI

struct NotificationsScreen: View {
    @EnvironmentObject var store: SessionStore
    @State private var notifications: [AppNotification] = []
    @State private var loading = true
    @State private var selectedTab = 0 // 0: Chưa đọc, 1: Đã đọc
    @State private var activeDest: NotificationDestination?
    @State private var isNavigating = false

    private var unreadList: [AppNotification] {
        notifications.filter { !$0.isRead }
    }

    private var readList: [AppNotification] {
        notifications.filter { $0.isRead }
    }

    private var displayList: [AppNotification] {
        selectedTab == 0 ? unreadList : readList
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Trạng thái", selection: $selectedTab) {
                Text("Chưa đọc (\(unreadList.count))").tag(0)
                Text("Đã đọc (\(readList.count))").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if loading && notifications.isEmpty {
                Spacer()
                ProgressView("Đang tải thông báo...")
                Spacer()
            } else if displayList.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text(selectedTab == 0 ? "Không có thông báo chưa đọc" : "Chưa có thông báo đã đọc")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(displayList) { notif in
                            let card = formatCard(notif)
                            Button {
                                handleTap(notif)
                            } label: {
                                notificationCardView(notif: notif, card: card)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }

            // Hidden NavigationLink for iOS 15+ deep navigation
            NavigationLink(
                destination: destinationView,
                isActive: $isNavigating
            ) {
                EmptyView()
            }
            .hidden()
        }
        .navigationTitle("Thông báo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Task { await reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                Menu {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        Label("Đánh dấu tất cả đã đọc", systemImage: "checkmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task {
            await reload()
        }
    }

    @ViewBuilder
    private var destinationView: some View {
        switch activeDest {
        case .taskDetail(let id):
            TaskDetailScreen(taskId: id)
        case .taskList:
            TaskListScreen()
        case .projectDetail(let id):
            ProjectDetailScreen(projectId: id)
        case .projectList:
            ProjectListScreen()
        case .chatList:
            ChatListScreen()
        case .leave:
            LeaveScreen()
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func notificationCardView(notif: AppNotification, card: NotificationCardFormat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Hàng 1: Pill dự án + thời gian
            HStack {
                if let proj = card.projectName, !proj.isEmpty {
                    Text(proj)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(red: 0.01, green: 0.47, blue: 0.74))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(red: 0.01, green: 0.53, blue: 0.82).opacity(0.14))
                        .cornerRadius(10)
                }
                Spacer()
                if !card.timeLabel.isEmpty {
                    Text(card.timeLabel)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }

            // Hàng 2: Icon + Tiêu đề + Badge "Mới"
            HStack(alignment: .top, spacing: 6) {
                Text(card.iconEmoji)
                    .font(.system(size: 14))
                Text(card.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                Spacer()
                if !notif.isRead {
                    Text("Mới")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 0.18, green: 0.49, blue: 0.20))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.18, green: 0.49, blue: 0.20).opacity(0.14))
                        .cornerRadius(10)
                }
            }

            // Hàng 3: Nội dung
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }

            // Hàng 4: Xem chi tiết ->
            if card.hasLink {
                Divider()
                HStack {
                    Spacer()
                    Text("Xem chi tiết")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(red: 0.18, green: 0.49, blue: 0.20))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(red: 0.18, green: 0.49, blue: 0.20))
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func reload() async {
        guard let uid = store.session.userId, !uid.isEmpty else {
            loading = false
            return
        }
        loading = true
        let list = (try? await SupabaseApi.shared.getNotifications(userId: uid)) ?? []
        await MainActor.run {
            notifications = list
            loading = false
        }
    }

    private func markAllRead() async {
        guard let uid = store.session.userId, !uid.isEmpty else { return }
        _ = try? await SupabaseApi.shared.markAllNotificationsAsRead(userId: uid)
        await reload()
    }

    private func handleTap(_ notif: AppNotification) {
        Task {
            if !notif.isRead {
                _ = try? await SupabaseApi.shared.markNotificationAsRead(id: notif.id)
            }
            if let dest = await SupabaseApi.shared.resolveNotificationDestination(notif) {
                await MainActor.run {
                    activeDest = dest
                    isNavigating = true
                }
            } else {
                await reload()
            }
        }
    }

    private func formatCard(_ notif: AppNotification) -> NotificationCardFormat {
        let rawMsg = notif.safeMessage
        let linesRaw = rawMsg.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var projectName: String? = nil
        for line in linesRaw {
            if let m = firstCapture(in: line, pattern: "^(?:📁\\s*)?Dự án:\\s*(.+)$", options: [.caseInsensitive]) {
                projectName = m.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        if projectName == nil {
            if let m2 = firstCapture(in: rawMsg, pattern: "(?:trong|của|thuộc)\\s+dự án\\s+([^\\n.(]+)", options: [.caseInsensitive]) {
                projectName = m2.trimmingCharacters(in: CharacterSet(charactersIn: " .\"”"))
            }
        }

        let cleanLines = Array(linesRaw.filter { l in
            let lower = l.lowercased()
            if lower.hasPrefix("http") || lower.contains("/projects/") { return false }
            if lower.hasPrefix("vui lòng vào chuông thông báo") { return false }
            if matches(l, pattern: "^(?:📁\\s*)?Dự án:", options: [.caseInsensitive]) { return false }
            if matches(l, pattern: "^Thời điểm(?:\\s+cập nhật)?:", options: [.caseInsensitive]) { return false }
            if matches(l, pattern: "^Xem công việc:", options: [.caseInsensitive]) { return false }
            return true
        }.prefix(3))

        let timeLabel = formatTime(notif.created_at)
        let t = notif.safeType
        let emoji: String
        if t.hasPrefix("project_progress") { emoji = "🔄" }
        else if t.hasPrefix("project_item") { emoji = "📋" }
        else if t.hasPrefix("project_material") { emoji = "📦" }
        else if t.hasPrefix("project_asset") { emoji = "🛠️" }
        else if t.hasPrefix("task_") { emoji = "✅" }
        else if t.hasPrefix("chat_") { emoji = "💬" }
        else if t.hasPrefix("leave_") { emoji = "🏖️" }
        else { emoji = "🔔" }

        let hasLink = t.hasPrefix("project_") || t.hasPrefix("task_") || t == "hr_task" || t.hasPrefix("chat_") || t.hasPrefix("leave_")

        return NotificationCardFormat(
            projectName: projectName,
            title: notif.safeTitle,
            lines: cleanLines.isEmpty ? [String(rawMsg.prefix(160))] : cleanLines,
            timeLabel: timeLabel,
            iconEmoji: emoji,
            hasLink: hasLink
        )
    }

    private func formatTime(_ iso: String?) -> String {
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
        outFmt.dateFormat = "dd/MM/yyyy · HH:mm"
        return outFmt.string(from: d)
    }

    private func firstCapture(in text: String, pattern: String, options: NSRegularExpression.Options = []) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let m = regex.firstMatch(in: text, options: [], range: range),
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private func matches(_ text: String, pattern: String, options: NSRegularExpression.Options = []) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
