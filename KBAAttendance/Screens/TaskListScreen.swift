import SwiftUI

struct TaskListScreen: View {
    @EnvironmentObject var store: SessionStore

    @State private var tasks: [HrTask] = []
    @State private var assignees: [HrTaskAssignee] = []
    @State private var employees: [Employee] = []
    @State private var projects: [Project] = []
    @State private var categories: [TaskCategory] = []
    @State private var loading = true

    // 4 chế độ xem: 0 = Theo dõi, 1 = Theo dự án, 2 = Lịch, 3 = Danh sách
    @State private var selectedViewMode = 0

    // Bộ lọc
    @State private var searchQuery = ""
    @State private var selectedStatusFilter = "all"
    @State private var selectedProjectFilter = "all"
    @State private var showProjectFilter = false

    // Tab 0 (Theo dõi theo nhân sự): 0 = Chờ nhận, 1 = Triển khai, 2 = Đánh giá / Hoàn thành
    @State private var selectedPhase = 0
    @State private var expandedPersonKeys: Set<String> = []

    // Tab 2 (Lịch)
    @State private var selectedCalDate = Date()
    @State private var showCreateTask = false

    private let primaryGreen = Color(red: 0.18, green: 0.49, blue: 0.20)

    private var myEmployeeId: String? { store.session.employeeId }

    private var empMap: [String: Employee] {
        var map: [String: Employee] = [:]
        for e in employees {
            map[e.id] = e
            if let uid = e.user_id, !uid.isEmpty {
                map[uid] = e
            }
        }
        return map
    }

    private var catMap: [String: TaskCategory] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    private var assigneesByTask: [String: [HrTaskAssignee]] {
        Dictionary(grouping: assignees, by: { $0.task_id })
    }

    private var todayIso: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func isOverdue(_ t: HrTask) -> Bool {
        if t.status == "completed" || t.status == "declined" { return false }
        guard let due = t.due_date?.prefix(10), !due.isEmpty else { return false }
        return String(due) < todayIso
    }

    private var filteredTasks: [HrTask] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return tasks.filter { t in
            let overdue = isOverdue(t)
            let matchesStatus: Bool
            switch selectedStatusFilter {
            case "in_progress": matchesStatus = t.status == "in_progress" && !overdue
            case "pending": matchesStatus = t.status == "pending"
            case "awaiting_acceptance": matchesStatus = t.status == "awaiting_acceptance"
            case "pending_review": matchesStatus = t.status == "pending_review"
            case "completed": matchesStatus = t.status == "completed"
            case "overdue": matchesStatus = overdue
            default: matchesStatus = true
            }
            if !matchesStatus { return false }

            let matchesProject: Bool
            switch selectedProjectFilter {
            case "all": matchesProject = true
            case "other": matchesProject = (t.project_id ?? "").isEmpty
            default: matchesProject = t.project_id == selectedProjectFilter
            }
            if !matchesProject { return false }

            if q.isEmpty { return true }
            let assigneeMatch = (assigneesByTask[t.id] ?? []).contains { a in
                let name = (a.employee_id.flatMap { empMap[$0]?.full_name } ?? a.user_id.flatMap { empMap[$0]?.full_name } ?? "").lowercased()
                return name.contains(q)
            }
            let assignedName = t.assigned_to.flatMap { empMap[$0]?.full_name.lowercased() } ?? ""
            return t.title.lowercased().contains(q)
                || (t.description ?? "").lowercased().contains(q)
                || (t.project_name ?? "").lowercased().contains(q)
                || assignedName.contains(q)
                || assigneeMatch
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                // 4 chế độ xem
                Picker("Chế độ xem", selection: $selectedViewMode) {
                    Text("Theo dõi").tag(0)
                    Text("Theo dự án").tag(1)
                    Text("Lịch").tag(2)
                    Text("Danh sách").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground))

                // Tìm kiếm + lọc trạng thái
                VStack(spacing: 6) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("Tìm kiếm nhiệm vụ, nhân sự…", text: $searchQuery)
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
                            statusPill("in_progress", "Đang làm")
                            statusPill("pending", "Chờ xử lý")
                            statusPill("awaiting_acceptance", "Chờ xác nhận")
                            statusPill("pending_review", "Chờ nghiệm thu")
                            statusPill("overdue", "Quá hạn")
                            statusPill("completed", "Hoàn thành")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .background(Color(.secondarySystemBackground))

                if loading && tasks.isEmpty {
                    Spacer()
                    ProgressView("Đang tải nhiệm vụ…")
                    Spacer()
                } else {
                    switch selectedViewMode {
                    case 0:
                        kanbanByPersonView
                    case 1:
                        tasksByProjectView
                    case 2:
                        calendarView
                    default:
                        tasksListView
                    }
                }
            }

            Button {
                showCreateTask = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("Tạo nhiệm vụ").font(.system(size: 14, weight: .bold))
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
        .navigationTitle("Quản lý nhiệm vụ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { showProjectFilter = true } label: {
                    Image(systemName: selectedProjectFilter == "all" ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                Button { Task { await reloadData() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .sheet(isPresented: $showCreateTask) {
            CreateTaskScreen(onSaved: {
                Task { await reloadData() }
            })
        }
        .sheet(isPresented: $showProjectFilter) {
            NavigationView {
                List {
                    Button("Tất cả dự án") {
                        selectedProjectFilter = "all"
                        showProjectFilter = false
                    }
                    Button("Không thuộc dự án / Khác") {
                        selectedProjectFilter = "other"
                        showProjectFilter = false
                    }
                    ForEach(projects) { p in
                        Button(p.name) {
                            selectedProjectFilter = p.id
                            showProjectFilter = false
                        }
                    }
                }
                .navigationTitle("Lọc theo dự án")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Đóng") { showProjectFilter = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .task {
            await reloadData()
        }
    }

    private func statusPill(_ code: String, _ label: String) -> some View {
        let isSel = selectedStatusFilter == code
        let activeBg: Color = code == "overdue" ? Color.red.opacity(0.15) : (code == "completed" ? primaryGreen.opacity(0.15) : primaryGreen)
        let activeFg: Color = (code == "overdue" || code == "completed") ? (code == "overdue" ? .red : primaryGreen) : .white
        return Button {
            selectedStatusFilter = code
        } label: {
            Text(label)
                .font(.system(size: 12, weight: isSel ? .bold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSel ? activeBg : Color(.systemGray5))
                .foregroundColor(isSel ? activeFg : .primary)
                .cornerRadius(16)
        }
    }

    // MARK: - Tab 0: Kanban theo nhân sự
    private var kanbanByPersonView: some View {
        let phase0 = filteredTasks.filter { $0.status == "awaiting_acceptance" || $0.status == "pending" }
        let phase1 = filteredTasks.filter { $0.status == "in_progress" }
        let phase2 = filteredTasks.filter { $0.status == "pending_review" || $0.status == "completed" || $0.status == "declined" }
        let phaseTasks = selectedPhase == 0 ? phase0 : (selectedPhase == 1 ? phase1 : phase2)

        // Nhóm theo nhân sự phụ trách chính
        let grouped = Dictionary(grouping: phaseTasks) { task -> String in
            let owner = (assigneesByTask[task.id] ?? []).first(where: { $0.role == "owner" })
            return owner?.employee_id ?? owner?.user_id ?? task.assigned_to ?? "__unassigned__"
        }
        let sortedKeys = grouped.keys.sorted { a, b in
            if a == "__unassigned__" { return false }
            if b == "__unassigned__" { return true }
            let na = empMap[a]?.full_name ?? "Nhân sự"
            let nb = empMap[b]?.full_name ?? "Nhân sự"
            return na < nb
        }

        return VStack(spacing: 0) {
            Picker("Giai đoạn", selection: $selectedPhase) {
                Text("1. Chờ nhận (\(phase0.count))").tag(0)
                Text("2. Triển khai (\(phase1.count))").tag(1)
                Text("3. Đánh giá (\(phase2.count))").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if phaseTasks.isEmpty {
                Spacer()
                Text("Không có nhiệm vụ nào trong giai đoạn này")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(sortedKeys, id: \.self) { key in
                            let personTasks = grouped[key] ?? []
                            let displayName: String = {
                                if key == "__unassigned__" { return "Chưa giao nhân sự" }
                                if let e = empMap[key] { return e.full_name }
                                return "Nhân sự khác"
                            }()
                            let isExpanded = expandedPersonKeys.contains(key) || sortedKeys.count <= 3

                            VStack(spacing: 0) {
                                Button {
                                    if expandedPersonKeys.contains(key) {
                                        expandedPersonKeys.remove(key)
                                    } else {
                                        expandedPersonKeys.insert(key)
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        Text(displayName)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(.primary)
                                        Spacer()
                                        Text("\(personTasks.count)")
                                            .font(.system(size: 12, weight: .bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(primaryGreen.opacity(0.14))
                                            .foregroundColor(primaryGreen)
                                            .cornerRadius(10)
                                    }
                                    .padding(12)
                                    .background(Color(.secondarySystemBackground))
                                }
                                .buttonStyle(.plain)

                                if isExpanded {
                                    VStack(spacing: 8) {
                                        ForEach(personTasks) { t in
                                            taskCardRow(t)
                                        }
                                    }
                                    .padding(10)
                                }
                            }
                            .background(Color(.systemBackground))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.2)))
                            .cornerRadius(12)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 80)
                }
            }
        }
    }

    // MARK: - Tab 1: Theo dự án
    private var tasksByProjectView: some View {
        let grouped = Dictionary(grouping: filteredTasks) { ($0.project_id?.isEmpty == false) ? $0.project_id! : "__other__" }
        let projMap = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        let keys = grouped.keys.sorted { a, b in
            if a == "__other__" { return false }
            if b == "__other__" { return true }
            return (projMap[a]?.name ?? "") < (projMap[b]?.name ?? "")
        }

        return ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(keys, id: \.self) { pid in
                    let list = grouped[pid] ?? []
                    let pName = pid == "__other__" ? "Công việc ngoài dự án" : (projMap[pid]?.name ?? list.first?.project_name ?? "Dự án")
                    let doneCount = list.filter { $0.status == "completed" }.count

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(pName)
                                .font(.system(size: 14, weight: .bold))
                                .lineLimit(2)
                            Spacer()
                            Text("\(doneCount)/\(list.count) xong")
                                .font(.caption)
                                .foregroundColor(primaryGreen)
                        }
                        ForEach(list) { t in
                            taskCardRow(t)
                        }
                    }
                    .padding(12)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)
                }
            }
            .padding(12)
            .padding(.bottom, 70)
        }
    }

    // MARK: - Tab 2: Lịch
    private var calendarView: some View {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "yyyy-MM-dd"
        let selStr = f.string(from: selectedCalDate)
        let dayTasks = filteredTasks.filter { ($0.due_date?.prefix(10)).map(String.init) == selStr }

        return ScrollView {
            VStack(spacing: 12) {
                DatePicker("Chọn ngày hạn hoàn thành", selection: $selectedCalDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "vi_VN"))
                    .padding(8)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                HStack {
                    Text("Nhiệm vụ đến hạn ngày \(selStr)")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("\(dayTasks.count) việc").font(.caption).foregroundColor(.secondary)
                }

                if dayTasks.isEmpty {
                    Text("Không có nhiệm vụ nào đến hạn trong ngày này.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 20)
                } else {
                    ForEach(dayTasks) { t in
                        taskCardRow(t)
                    }
                }
            }
            .padding(12)
            .padding(.bottom, 70)
        }
    }

    // MARK: - Tab 3: Danh sách chi tiết
    private var tasksListView: some View {
        Group {
            if filteredTasks.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass").font(.system(size: 46)).foregroundColor(.secondary)
                    Text("Không có nhiệm vụ nào").foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredTasks) { t in
                            taskCardRow(t)
                        }
                    }
                    .padding(12)
                    .padding(.bottom, 70)
                }
            }
        }
    }

    @ViewBuilder
    private func taskCardRow(_ task: HrTask) -> some View {
        let taskAssignees = assigneesByTask[task.id] ?? []
        let owners = taskAssignees.filter { $0.role == "owner" }
        let ownerName = owners.compactMap { $0.employee_id.flatMap { empMap[$0]?.full_name } ?? $0.user_id.flatMap { empMap[$0]?.full_name } }.first
            ?? task.assigned_to.flatMap { empMap[$0]?.full_name }
            ?? "Chưa chỉ định"
        let catName = task.category_id.flatMap { catMap[$0]?.name } ?? task.category

        NavigationLink(destination: TaskDetailScreen(taskId: task.id)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    taskStatusBadge(task.status, isOverdue: isOverdue(task))
                    taskPriorityBadge(task.priority)
                    if let c = catName, !c.isEmpty {
                        Text(c)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.gray.opacity(0.15))
                            .cornerRadius(6)
                    }
                    Spacer()
                    if let due = task.due_date?.prefix(10), !due.isEmpty {
                        Text(String(due))
                            .font(.caption2)
                            .foregroundColor(isOverdue(task) ? .red : .secondary)
                    }
                }

                Text(task.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let p = task.project_name, !p.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "folder").font(.caption2).foregroundColor(primaryGreen)
                        Text(p).font(.caption).foregroundColor(primaryGreen).lineLimit(1)
                    }
                }

                HStack {
                    Image(systemName: "person.fill").font(.caption2).foregroundColor(.secondary)
                    Text(ownerName).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text("\(task.progress)%")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(task.progress >= 100 ? primaryGreen : .primary)
                }

                ProgressView(value: Double(task.progress), total: 100)
                    .tint(task.progress >= 100 ? primaryGreen : .blue)

                if (task.status == "awaiting_acceptance" || task.acceptance_status == "pending"),
                   taskAssignees.contains(where: { $0.employee_id == myEmployeeId }) || task.assigned_to == myEmployeeId {
                    Button {
                        Task {
                            _ = try? await SupabaseApi.shared.respondAcceptance(taskId: task.id, employeeId: myEmployeeId, accepted: true)
                            await reloadData()
                        }
                    } label: {
                        Text("✓ Xác nhận tiếp nhận")
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(primaryGreen)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func reloadData() async {
        loading = true
        async let tReq = SupabaseApi.shared.getTasks()
        async let eReq = SupabaseApi.shared.getAllEmployees()
        async let pReq = SupabaseApi.shared.getAllProjects()
        async let cReq = SupabaseApi.shared.getTaskCategories()

        let loadedTasks = (try? await tReq) ?? []
        let loadedEmps = (try? await eReq) ?? []
        let loadedProjs = (try? await pReq) ?? []
        let loadedCats = (try? await cReq) ?? []
        let taskIds = loadedTasks.map { $0.id }
        let loadedAssignees = (try? await SupabaseApi.shared.getAssignees(taskIds: taskIds)) ?? []

        await MainActor.run {
            tasks = loadedTasks
            employees = loadedEmps
            projects = loadedProjs
            categories = loadedCats
            assignees = loadedAssignees
            loading = false
        }
    }
}

private func taskStatusBadge(_ status: String, isOverdue: Bool) -> some View {
    let info: (String, Color) = {
        if isOverdue { return ("Quá hạn", .red) }
        switch status {
        case "completed": return ("Hoàn thành", Color(red: 0.18, green: 0.49, blue: 0.20))
        case "in_progress": return ("Đang làm", .blue)
        case "pending_review": return ("Chờ nghiệm thu", Color(red: 0.90, green: 0.32, blue: 0.0))
        case "awaiting_acceptance": return ("Chờ xác nhận", .orange)
        case "declined": return ("Đã từ chối", .red)
        default: return ("Chờ xử lý", .gray)
        }
    }()
    return Text(info.0)
        .font(.system(size: 10, weight: .bold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(info.1.opacity(0.14))
        .foregroundColor(info.1)
        .cornerRadius(8)
}

private func taskPriorityBadge(_ priority: String) -> some View {
    let info: (String, Color) = {
        switch priority {
        case "urgent": return ("Khẩn cấp", .red)
        case "high": return ("Cao", .orange)
        case "low": return ("Thấp", .gray)
        default: return ("Trung bình", Color(red: 0.22, green: 0.56, blue: 0.24))
        }
    }()
    return Text(info.0)
        .font(.system(size: 10, weight: .semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(info.1.opacity(0.12))
        .foregroundColor(info.1)
        .cornerRadius(8)
}
