import SwiftUI

struct NewChatScreen: View {
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var store: SessionStore

    @State private var users: [ProfileLite] = []
    @State private var loading = true
    @State private var query = ""
    @State private var isGroupMode = false
    @State private var groupName = ""
    @State private var selectedUserIds = Set<String>()
    @State private var isBusy = false
    @State private var errorMessage: String?

    @State private var activeConversationId: String?
    @State private var activeConversationTitle: String = ""
    @State private var navigateToRoom = false

    private let brandGreen = Color(red: 0.07, green: 0.45, blue: 0.20)

    var filteredUsers: [ProfileLite] {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return users
        }
        return users.filter { ($0.full_name ?? "").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("Chế độ", selection: $isGroupMode) {
                Text("Nhắn 1-1").tag(false)
                Text("Tạo nhóm").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .onChange(of: isGroupMode) { _ in
                selectedUserIds.removeAll()
            }

            if isGroupMode {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Nhập tên nhóm chat…", text: $groupName)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(10)

                    HStack {
                        Text("Đã chọn \(selectedUserIds.count) thành viên (tối thiểu 2)")
                            .font(.caption)
                            .foregroundColor(selectedUserIds.count >= 2 ? brandGreen : .secondary)
                        Spacer()
                    }
                }
                .padding(.horizontal, 14)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Tìm nhân viên…", text: $query)
                if !query.isEmpty {
                    Button(action: { query = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
            .padding(.horizontal, 14)

            if let err = errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 14)
            }

            if loading {
                Spacer()
                ProgressView("Đang tải danh sách nhân viên…")
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredUsers) { u in
                            let name = u.full_name ?? "Nhân viên"
                            let isSelected = selectedUserIds.contains(u.id)
                            Button {
                                handleUserTap(u)
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(brandGreen.opacity(0.14))
                                        .frame(width: 42, height: 42)
                                        .overlay(
                                            Text(String(name.prefix(1)).uppercased())
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundColor(brandGreen)
                                        )

                                    Text(name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.primary)

                                    Spacer()

                                    if isGroupMode {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundColor(isSelected ? brandGreen : .secondary)
                                            .font(.title3)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(isSelected ? brandGreen.opacity(0.08) : Color(.secondarySystemBackground).opacity(0.65))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
            }

            NavigationLink(
                destination: ChatRoomScreen(
                    conversationId: activeConversationId ?? "",
                    title: activeConversationTitle
                ),
                isActive: $navigateToRoom
            ) {
                EmptyView()
            }
        }
        .navigationTitle(isGroupMode ? "Tạo nhóm chat" : "Cuộc trò chuyện mới")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if isGroupMode {
                    Button(action: createGroup) {
                        if isBusy {
                            ProgressView()
                        } else {
                            Text("Tạo")
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .disabled(isBusy || selectedUserIds.count < 2 || groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task {
            await fetchUsers()
        }
    }

    private func fetchUsers() async {
        let myId = store.session.userId
        do {
            let list = try await SupabaseApi.shared.getActiveUsers(excludeUserId: myId)
            await MainActor.run {
                self.users = list
                self.loading = false
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.loading = false
            }
        }
    }

    private func handleUserTap(_ user: ProfileLite) {
        guard !isBusy else { return }

        if isGroupMode {
            if selectedUserIds.contains(user.id) {
                selectedUserIds.remove(user.id)
            } else {
                selectedUserIds.insert(user.id)
            }
        } else {
            isBusy = true
            errorMessage = nil
            Task {
                do {
                    if let cid = try await SupabaseApi.shared.createDirect(otherUserId: user.id) {
                        await MainActor.run {
                            activeConversationId = cid
                            activeConversationTitle = user.full_name ?? "Chat"
                            isBusy = false
                            navigateToRoom = true
                        }
                    } else {
                        await MainActor.run {
                            errorMessage = "Không tạo được hội thoại"
                            isBusy = false
                        }
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        isBusy = false
                    }
                }
            }
        }
    }

    private func createGroup() {
        let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count > 0, selectedUserIds.count >= 2 else { return }

        isBusy = true
        errorMessage = nil
        Task {
            do {
                if let cid = try await SupabaseApi.shared.createGroup(name: name, members: Array(selectedUserIds)) {
                    await MainActor.run {
                        activeConversationId = cid
                        activeConversationTitle = name
                        isBusy = false
                        navigateToRoom = true
                    }
                } else {
                    await MainActor.run {
                        errorMessage = "Không tạo được nhóm"
                        isBusy = false
                    }
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isBusy = false
                }
            }
        }
    }
}
