import SwiftUI

struct ProjectListScreen: View {
    @EnvironmentObject var store: SessionStore

    @State private var projects: [Project] = []
    @State private var summaries: [String: ProjectSummaryStats] = [:]
    @State private var loading = true
    @State private var searchQuery = ""
    @State private var selectedKind = "management" // management, household
    @State private var selectedStatusFilter = "all"

    @State private var showCreateProject = false
    @State private var newName = ""
    @State private var newLocation = ""
    @State private var newDesc = ""
    @State private var newBudget = ""
    @State private var newPriority = "medium"
    @State private var newKind = "management"
    @State private var creating = false

    @State private var incompleteWarningProject: Project?
    @State private var incompleteItems: [IncompleteWorkItem] = []

    private let primaryGreen = Color(red: 0.18, green: 0.49, blue: 0.20)

    private var canEditProjects: Bool {
        store.session.canEditModules.contains("projects")
    }

    private var rootProjects: [Project] {
        projects.filter { ($0.parent_id ?? "").isEmpty }
    }

    private var filteredProjects: [Project] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rootProjects.filter { p in
            let kind = p.project_kind ?? "management"
            if kind != selectedKind { return false }
            if selectedStatusFilter != "all" && (p.status ?? "planning") != selectedStatusFilter { return false }
            if q.isEmpty { return true }
            return p.name.lowercased().contains(q)
                || (p.location ?? "").lowercased().contains(q)
                || (p.description ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                Picker("Loại dự án", selection: $selectedKind) {
                    Text("Quản lý dự án").tag("management")
                    Text("Dự án hộ gia đình").tag("household")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))

                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("Tìm kiếm dự án, địa điểm…", text: $searchQuery)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(9)
                    .background(Color(.systemGray6))
                    .cornerRadius(10)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            statusPill("all", "Tất cả")
                            statusPill("planning", "Kế hoạch")
                            statusPill("in_progress", "Đang thực hiện")
                            statusPill("completed", "Hoàn thành")
                            statusPill("on_hold", "Tạm dừng")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .background(Color(.secondarySystemBackground))

                if loading && projects.isEmpty {
                    Spacer()
                    ProgressView("Đang tải dự án…")
                    Spacer()
                } else if filteredProjects.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "folder.badge.questionmark").font(.system(size: 48)).foregroundColor(.secondary)
                        Text("Không có dự án nào").foregroundColor(.secondary)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredProjects) { p in
                                projectCard(p)
                            }
                        }
                        .padding(12)
                        .padding(.bottom, 76)
                    }
                }
            }

            if canEditProjects {
                Button {
                    newKind = selectedKind
                    showCreateProject = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("Tạo dự án").font(.system(size: 14, weight: .bold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(primaryGreen)
                    .foregroundColor(.white)
                    .cornerRadius(24)
                    .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)
                }
                .padding(16)
            }
        }
        .navigationTitle("Quản lý dự án")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .sheet(isPresented: $showCreateProject) {
            NavigationView {
                Form {
                    Section(header: Text("Thông tin dự án")) {
                        TextField("Tên dự án *", text: $newName)
                        TextField("Địa điểm / Chủ đầu tư", text: $newLocation)
                        TextField("Mô tả", text: $newDesc)
                        TextField("Ngân sách (VNĐ)", text: $newBudget).keyboardType(.decimalPad)
                    }
                    Section(header: Text("Phân loại & Ưu tiên")) {
                        Picker("Loại dự án", selection: $newKind) {
                            Text("Quản lý dự án").tag("management")
                            Text("Hộ gia đình").tag("household")
                        }
                        Picker("Mức độ ưu tiên", selection: $newPriority) {
                            Text("Thấp").tag("low")
                            Text("Trung bình").tag("medium")
                            Text("Cao").tag("high")
                            Text("Khẩn cấp").tag("urgent")
                        }
                    }
                    Section {
                        Button(action: createProject) {
                            HStack {
                                Spacer()
                                if creating { ProgressView().tint(.white) }
                                Text("Tạo dự án").bold()
                                Spacer()
                            }
                        }
                        .disabled(creating || newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .listRowBackground(
                            (newName.trimmingCharacters(in: .whitespaces).isEmpty || creating) ? Color.gray : primaryGreen
                        )
                        .foregroundColor(.white)
                    }
                }
                .navigationTitle("Tạo dự án mới")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { showCreateProject = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .alert("Còn công việc chưa hoàn thành", isPresented: Binding(
            get: { incompleteWarningProject != nil },
            set: { if !$0 { incompleteWarningProject = nil } }
        )) {
            Button("Hủy", role: .cancel) { incompleteWarningProject = nil }
            Button("Vẫn hoàn thành") {
                if let p = incompleteWarningProject {
                    incompleteWarningProject = nil
                    Task {
                        let iso = ISO8601DateFormatter().string(from: Date())
                        _ = try? await SupabaseApi.shared.updateProject(
                            projectId: p.id,
                            payload: UpdateProjectPayload(status: "completed", completed_at: iso)
                        )
                        await reload()
                    }
                }
            }
        } message: {
            Text("Dự án vẫn còn \(incompleteItems.count) hạng mục/nhiệm vụ/dự án con chưa xong. Bạn có chắc muốn đánh dấu Hoàn thành?")
        }
        .task {
            await reload()
        }
    }

    private func statusPill(_ code: String, _ label: String) -> some View {
        let isSel = selectedStatusFilter == code
        return Button {
            selectedStatusFilter = code
        } label: {
            Text(label)
                .font(.system(size: 12, weight: isSel ? .bold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSel ? primaryGreen : Color(.systemGray5))
                .foregroundColor(isSel ? .white : .primary)
                .cornerRadius(16)
        }
    }

    @ViewBuilder
    private func projectCard(_ p: Project) -> some View {
        let stats = summaries[p.id] ?? ProjectSummaryStats()
        let st = p.status ?? "planning"

        NavigationLink(destination: ProjectDetailScreen(projectId: p.id)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(p.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer()
                    projectStatusBadge(st)
                }

                if let loc = p.location, !loc.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse").font(.caption).foregroundColor(.secondary)
                        Text(loc).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }

                HStack {
                    Text("Tiến độ tổng thể").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text("\(stats.progress)%")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(stats.progress >= 100 ? primaryGreen : .blue)
                }
                ProgressView(value: Double(stats.progress), total: 100)
                    .tint(stats.progress >= 100 ? primaryGreen : .blue)

                HStack(spacing: 12) {
                    Label("\(stats.totalTasks) việc", systemImage: "checklist")
                    Label("\(stats.memberCount) TV", systemImage: "person.2")
                    if stats.subProjectCount > 0 {
                        Label("\(stats.subProjectCount) DA con", systemImage: "folder")
                    }
                    Spacer()
                    if canEditProjects {
                        Menu {
                            ForEach([("planning", "Kế hoạch"), ("in_progress", "Đang thực hiện"), ("completed", "Hoàn thành"), ("on_hold", "Tạm dừng")], id: \.0) { code, lbl in
                                Button(lbl) {
                                    changeProjectStatus(p, to: code)
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func projectStatusBadge(_ status: String) -> some View {
        let info: (String, Color) = {
            switch status {
            case "in_progress": return ("Đang thực hiện", .orange)
            case "completed": return ("Hoàn thành", primaryGreen)
            case "on_hold": return ("Tạm dừng", .red)
            default: return ("Kế hoạch", .blue)
            }
        }()
        return Text(info.0)
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(info.1.opacity(0.14))
            .foregroundColor(info.1)
            .cornerRadius(8)
    }

    private func changeProjectStatus(_ p: Project, to newStatus: String) {
        Task {
            if newStatus == "completed" {
                let inc = await SupabaseApi.shared.fetchIncompleteProjectWork(projectId: p.id)
                if !inc.isEmpty {
                    await MainActor.run {
                        incompleteItems = inc
                        incompleteWarningProject = p
                    }
                    return
                }
            }
            let iso = newStatus == "completed" ? ISO8601DateFormatter().string(from: Date()) : nil
            _ = try? await SupabaseApi.shared.updateProject(
                projectId: p.id,
                payload: UpdateProjectPayload(status: newStatus, completed_at: iso)
            )
            await reload()
        }
    }

    private func createProject() {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        creating = true
        let budgetVal = Double(newBudget.replacingOccurrences(of: ",", with: ""))
        let payload = CreateProjectPayload(
            name: cleanName,
            description: newDesc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : newDesc.trimmingCharacters(in: .whitespacesAndNewlines),
            location: newLocation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : newLocation.trimmingCharacters(in: .whitespacesAndNewlines),
            status: "planning",
            priority: newPriority,
            budget: budgetVal,
            created_by: store.session.userId,
            project_kind: newKind
        )
        Task {
            let ok = (try? await SupabaseApi.shared.createProject(payload: payload)) ?? false
            await MainActor.run {
                creating = false
                if ok {
                    newName = ""; newLocation = ""; newDesc = ""; newBudget = ""
                    showCreateProject = false
                }
            }
            if ok { await reload() }
        }
    }

    private func reload() async {
        loading = true
        let list = (try? await SupabaseApi.shared.getAllProjects()) ?? []
        let roots = list.filter { ($0.parent_id ?? "").isEmpty }.map { $0.id }
        let sums = await SupabaseApi.shared.getProjectSummaries(projectIds: roots)
        await MainActor.run {
            projects = list
            summaries = sums
            loading = false
        }
    }
}
