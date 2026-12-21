import SwiftUI

struct CreateTaskScreen: View {
    var taskId: String? = nil
    var initialProjectId: String? = nil
    var onSaved: (() -> Void)? = nil

    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var store: SessionStore

    @State private var title = ""
    @State private var description = ""
    @State private var notes = ""
    @State private var priority = "medium"
    @State private var status = "awaiting_acceptance"
    @State private var hasStartDate = false
    @State private var startDate = Date()
    @State private var hasDueDate = true
    @State private var dueDate = Date().addingTimeInterval(86400 * 3)

    // Danh mục
    @State private var categories: [TaskCategory] = []
    @State private var selectedCategoryId: String? = nil

    // Dự án & Hạng mục
    @State private var isOtherProject = false
    @State private var customProjectName = ""
    @State private var selectedProjectId: String? = nil
    @State private var projects: [Project] = []
    @State private var projectItems: [ProjectItem] = []
    @State private var selectedProjectItemId: String? = nil

    // Nhân sự
    @State private var selectedOwnerIds: [String] = []
    @State private var selectedCollaboratorIds = Set<String>()
    @State private var employees: [Employee] = []

    // Lặp lại
    @State private var isRecurring = false
    @State private var recurringCycle = "weekly"

    @State private var submitting = false
    @State private var loadingInitial = true
    @State private var errorMsg: String?

    private var isEditMode: Bool { !(taskId ?? "").isEmpty }

    private let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        NavigationView {
            Form {
                if loadingInitial {
                    HStack {
                        Spacer()
                        ProgressView("Đang tải dữ liệu…")
                        Spacer()
                    }
                } else {
                    Section(header: Text("Thông tin cơ bản")) {
                        TextField("Tiêu đề nhiệm vụ *", text: $title)
                        TextField("Mô tả chi tiết", text: $description)
                        if !categories.isEmpty {
                            Picker("Danh mục công việc", selection: $selectedCategoryId) {
                                Text("— Không chọn —").tag(String?.none)
                                ForEach(categories) { c in
                                    Text(c.name).tag(String?.some(c.id))
                                }
                            }
                        }
                    }

                    Section(header: Text("Dự án & Hạng mục")) {
                        Toggle("Không thuộc dự án cụ thể / Khác", isOn: $isOtherProject)
                        if isOtherProject {
                            TextField("Nhập tên dự án hoặc địa điểm", text: $customProjectName)
                        } else {
                            Picker("Chọn dự án", selection: $selectedProjectId) {
                                Text("— Chưa chọn dự án —").tag(String?.none)
                                ForEach(projects) { p in
                                    Text(p.name).tag(String?.some(p.id))
                                }
                            }
                            .onChange(of: selectedProjectId) { newPid in
                                selectedProjectItemId = nil
                                if let pid = newPid, !pid.isEmpty {
                                    Task {
                                        let items = (try? await SupabaseApi.shared.getProjectItems(projectId: pid)) ?? []
                                        await MainActor.run { projectItems = items }
                                    }
                                } else {
                                    projectItems = []
                                }
                            }

                            if !projectItems.isEmpty {
                                Picker("Hạng mục dự án", selection: $selectedProjectItemId) {
                                    Text("— Không chọn hạng mục —").tag(String?.none)
                                    ForEach(projectItems) { item in
                                        Text(item.name).tag(String?.some(item.id))
                                    }
                                }
                            }
                        }
                    }

                    Section(header: Text("Mức độ ưu tiên")) {
                        Picker("Mức độ", selection: $priority) {
                            Text("Thấp").tag("low")
                            Text("Trung bình").tag("medium")
                            Text("Cao").tag("high")
                            Text("Khẩn cấp").tag("urgent")
                        }
                        .pickerStyle(.segmented)
                    }

                    Section(header: Text("Thời hạn")) {
                        Toggle("Có ngày bắt đầu", isOn: $hasStartDate)
                        if hasStartDate {
                            DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                                .environment(\.locale, Locale(identifier: "vi_VN"))
                        }
                        Toggle("Có hạn hoàn thành", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("Hạn hoàn thành", selection: $dueDate, displayedComponents: .date)
                                .environment(\.locale, Locale(identifier: "vi_VN"))
                        }
                    }

                    Section(header: Text("Phân công nhân sự")) {
                        NavigationLink(destination: OwnersSelectionView(employees: employees, selectedIds: $selectedOwnerIds)) {
                            HStack {
                                Text("Phụ trách chính * (tối đa 2)")
                                Spacer()
                                Text(selectedOwnerIds.isEmpty ? "Chưa chọn" : "\(selectedOwnerIds.count) người")
                                    .foregroundColor(.secondary)
                            }
                        }

                        NavigationLink(destination: CollaboratorsSelectionView(
                            employees: employees,
                            ownerIds: selectedOwnerIds,
                            selectedIds: $selectedCollaboratorIds
                        )) {
                            HStack {
                                Text("Người phối hợp")
                                Spacer()
                                Text(selectedCollaboratorIds.isEmpty ? "Chưa chọn" : "\(selectedCollaboratorIds.count) người")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    if !isEditMode {
                        Section(header: Text("Lặp lại định kỳ")) {
                            Toggle("Lặp lại định kỳ", isOn: $isRecurring)
                            if isRecurring {
                                Picker("Chu kỳ", selection: $recurringCycle) {
                                    Text("Hàng ngày").tag("daily")
                                    Text("Hàng tuần").tag("weekly")
                                    Text("Hàng tháng").tag("monthly")
                                }
                            }
                        }
                    }

                    Section(header: Text("Ghi chú thêm")) {
                        TextField("Ghi chú (tuỳ chọn)", text: $notes)
                    }

                    if let err = errorMsg {
                        Section { Text(err).foregroundColor(.red).font(.footnote) }
                    }

                    Section {
                        Button(action: submitTask) {
                            HStack {
                                Spacer()
                                if submitting { ProgressView().tint(.white) }
                                Text(isEditMode ? "Lưu thay đổi" : "Tạo nhiệm vụ").bold()
                                Spacer()
                            }
                        }
                        .disabled(submitting || title.trimmingCharacters(in: .whitespaces).isEmpty || selectedOwnerIds.isEmpty)
                        .listRowBackground(
                            (title.trimmingCharacters(in: .whitespaces).isEmpty || selectedOwnerIds.isEmpty || submitting)
                                ? Color.gray
                                : Color(red: 0.07, green: 0.45, blue: 0.20)
                        )
                        .foregroundColor(.white)
                    }
                }
            }
            .navigationTitle(isEditMode ? "Chỉnh sửa nhiệm vụ" : "Tạo nhiệm vụ mới")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .task {
                await loadInitialData()
            }
        }
        .navigationViewStyle(.stack)
    }

    private func loadInitialData() async {
        loadingInitial = true
        async let empReq = SupabaseApi.shared.getActiveEmployees()
        async let projReq = SupabaseApi.shared.getAllProjects()
        async let catReq = SupabaseApi.shared.getTaskCategories()

        let emps = (try? await empReq) ?? []
        let projs = (try? await projReq) ?? []
        let cats = (try? await catReq) ?? []

        await MainActor.run {
            employees = emps
            projects = projs
            categories = cats
            if let initPid = initialProjectId, !initPid.isEmpty {
                selectedProjectId = initPid
            }
        }

        if let pid = initialProjectId, !pid.isEmpty {
            let items = (try? await SupabaseApi.shared.getProjectItems(projectId: pid)) ?? []
            await MainActor.run { projectItems = items }
        }

        if let tid = taskId, !tid.isEmpty {
            let all = (try? await SupabaseApi.shared.getTasks()) ?? []
            let existing = all.first { $0.id == tid }
            let ass = (try? await SupabaseApi.shared.getAssignees(taskIds: [tid])) ?? []
            if let ex = existing {
                var loadedItems: [ProjectItem] = []
                if let pid = ex.project_id, !pid.isEmpty {
                    loadedItems = (try? await SupabaseApi.shared.getProjectItems(projectId: pid)) ?? []
                }
                await MainActor.run {
                    title = ex.title
                    description = ex.description ?? ""
                    notes = ex.notes ?? ""
                    priority = ex.priority
                    status = ex.status
                    selectedCategoryId = ex.category_id
                    if let sd = ex.start_date?.prefix(10), let d = dateFmt.date(from: String(sd)) {
                        hasStartDate = true
                        startDate = d
                    }
                    if let dd = ex.due_date?.prefix(10), let d = dateFmt.date(from: String(dd)) {
                        hasDueDate = true
                        dueDate = d
                    } else {
                        hasDueDate = false
                    }
                    if let pid = ex.project_id, !pid.isEmpty {
                        isOtherProject = false
                        selectedProjectId = pid
                        projectItems = loadedItems
                        selectedProjectItemId = ex.project_item_id
                    } else if let pn = ex.project_name, !pn.isEmpty {
                        isOtherProject = true
                        customProjectName = pn
                    }
                    let oIds = ass.filter { $0.role == "owner" }.compactMap { $0.employee_id }
                    if !oIds.isEmpty {
                        selectedOwnerIds = Array(oIds.prefix(2))
                    } else if let a = ex.assigned_to, !a.isEmpty {
                        selectedOwnerIds = [a]
                    }
                    selectedCollaboratorIds = Set(ass.filter { $0.role == "collaborator" }.compactMap { $0.employee_id })
                }
            }
        }
        await MainActor.run { loadingInitial = false }
    }

    private func submitTask() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !selectedOwnerIds.isEmpty, let myUserId = store.session.userId else { return }

        submitting = true
        errorMsg = nil

        let selectedProj = projects.first { $0.id == selectedProjectId }
        let finalProjId = isOtherProject ? nil : selectedProj?.id
        let finalProjName: String? = isOtherProject
            ? (customProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customProjectName.trimmingCharacters(in: .whitespacesAndNewlines))
            : selectedProj?.name
        let finalItemId = isOtherProject ? nil : selectedProjectItemId
        let startStr = hasStartDate ? dateFmt.string(from: startDate) : nil
        let dueStr = hasDueDate ? dateFmt.string(from: dueDate) : nil
        let descVal = description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : description.trimmingCharacters(in: .whitespacesAndNewlines)
        let notesVal = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            do {
                let ok: Bool
                if let tid = taskId, !tid.isEmpty {
                    let payload = UpdateTaskPayload(
                        title: cleanTitle,
                        description: descVal,
                        project_id: finalProjId,
                        project_name: finalProjName,
                        project_item_id: finalItemId,
                        category_id: selectedCategoryId,
                        priority: priority,
                        start_date: startStr,
                        due_date: dueStr,
                        notes: notesVal
                    )
                    ok = try await SupabaseApi.shared.updateTask(
                        taskId: tid,
                        payload: payload,
                        ownerEmployeeIds: selectedOwnerIds,
                        collaboratorEmployeeIds: Array(selectedCollaboratorIds),
                        employees: employees
                    )
                } else {
                    let payload = CreateTaskPayload(
                        title: cleanTitle,
                        description: descVal,
                        project_id: finalProjId,
                        project_name: finalProjName,
                        project_item_id: finalItemId,
                        category_id: selectedCategoryId,
                        priority: priority,
                        start_date: startStr,
                        due_date: dueStr,
                        assigned_to: selectedOwnerIds.first,
                        created_by: myUserId,
                        status: "awaiting_acceptance",
                        progress: 0,
                        created_date: dateFmt.string(from: Date()),
                        recurrence: isRecurring ? TaskRecurrence(freq: recurringCycle, weekday: 1) : nil,
                        notes: notesVal
                    )
                    ok = try await SupabaseApi.shared.createTask(
                        payload: payload,
                        ownerEmployeeIds: selectedOwnerIds,
                        collaboratorEmployeeIds: Array(selectedCollaboratorIds),
                        employees: employees
                    )
                }

                await MainActor.run {
                    submitting = false
                    if ok {
                        onSaved?()
                        presentationMode.wrappedValue.dismiss()
                    } else {
                        errorMsg = "Không thể lưu nhiệm vụ. Vui lòng thử lại."
                    }
                }
            } catch {
                await MainActor.run {
                    submitting = false
                    errorMsg = "Lỗi: \(error.localizedDescription)"
                }
            }
        }
    }
}

private struct OwnersSelectionView: View {
    let employees: [Employee]
    @Binding var selectedIds: [String]

    var body: some View {
        List(employees) { emp in
            Button {
                if let idx = selectedIds.firstIndex(of: emp.id) {
                    selectedIds.remove(at: idx)
                } else if selectedIds.count < 2 {
                    selectedIds.append(emp.id)
                }
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(emp.full_name).font(.body).foregroundColor(.primary)
                        if let dep = emp.department, !dep.isEmpty {
                            Text(dep).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if selectedIds.contains(emp.id) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(red: 0.07, green: 0.45, blue: 0.20))
                    }
                }
            }
        }
        .navigationTitle("Chọn phụ trách (tối đa 2)")
    }
}

private struct CollaboratorsSelectionView: View {
    let employees: [Employee]
    let ownerIds: [String]
    @Binding var selectedIds: Set<String>

    var body: some View {
        List(employees.filter { !ownerIds.contains($0.id) }) { emp in
            Button {
                if selectedIds.contains(emp.id) {
                    selectedIds.remove(emp.id)
                } else {
                    selectedIds.insert(emp.id)
                }
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(emp.full_name).font(.body).foregroundColor(.primary)
                        if let dep = emp.department, !dep.isEmpty {
                            Text(dep).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if selectedIds.contains(emp.id) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(red: 0.07, green: 0.45, blue: 0.20))
                    }
                }
            }
        }
        .navigationTitle("Chọn người phối hợp")
    }
}
