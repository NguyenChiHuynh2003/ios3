import SwiftUI

struct ProjectDetailScreen: View {
    let projectId: String
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var store: SessionStore

    @State private var project: Project?
    @State private var items: [ProjectItem] = []
    @State private var workGroups: [ProjectWorkGroup] = []
    @State private var tasks: [HrTask] = []
    @State private var members: [ProjectTeamMember] = []
    @State private var subProjects: [Project] = []
    @State private var materials: [(ProjectMaterial, InventoryItemRef?)] = []
    @State private var assets: [ProjectAssetAllocation] = []
    @State private var employees: [Employee] = []
    @State private var inventoryList: [InventoryItemRef] = []
    @State private var loading = true

    @State private var selectedTab = 0 // 0: Tổng quan, 1: Công việc, 2: Vật tư/CCDC, 3: Thành viên/DA con
    @State private var selectedStageKey = "all"

    // Sheets & Alerts
    @State private var showEditProject = false
    @State private var editName = ""
    @State private var editLocation = ""
    @State private var editDesc = ""
    @State private var editBudget = ""

    @State private var showAddItem = false
    @State private var newItemName = ""
    @State private var newItemDesc = ""
    @State private var newItemStage = "info"
    @State private var newItemSubstage = "info_general"
    @State private var newItemBranch = ProjectPipeline.defaultContractorBranch

    @State private var progressTargetItem: ProjectItem?
    @State private var progressValue = 50
    @State private var progressReason = ""

    @State private var showCreateTask = false
    @State private var showAddMaterial = false
    @State private var selectedInvId: String?
    @State private var matQty = "1"
    @State private var matNotes = ""

    @State private var showAddMember = false
    @State private var memberUserId: String?
    @State private var memberManualName = ""
    @State private var memberRole = "member"

    @State private var showAddSubProject = false
    @State private var subName = ""
    @State private var subDesc = ""

    @State private var showDeleteProjectConfirm = false
    @State private var incompleteItems: [IncompleteWorkItem] = []
    @State private var showIncompleteAlert = false

    private let primaryGreen = Color(red: 0.18, green: 0.49, blue: 0.20)
    private var canEditProjects: Bool { store.session.canEditModules.contains("projects") }

    private var empByUserId: [String: Employee] {
        var map: [String: Employee] = [:]
        for e in employees {
            if let uid = e.user_id, !uid.isEmpty { map[uid] = e }
        }
        return map
    }

    private var overallProgress: Int {
        let parentIds = Set(items.compactMap { $0.parent_id })
        let leaf = items.filter { !parentIds.contains($0.id) }
        let target = leaf.isEmpty ? items : leaf
        if !target.isEmpty {
            let sum = target.reduce(0) { acc, it in
                acc + ProjectPipeline.normalizeProgress(status: it.status, pct: it.completion_percentage).1
            }
            return min(100, max(0, sum / target.count))
        }
        if !tasks.isEmpty {
            let sum = tasks.reduce(0) { $0 + min(100, max(0, $1.progress)) }
            return min(100, max(0, sum / tasks.count))
        }
        return 0
    }

    var body: some View {
        VStack(spacing: 0) {
            if loading && project == nil {
                Spacer()
                ProgressView("Đang tải dự án…")
                Spacer()
            } else if let proj = project {
                Picker("Tab", selection: $selectedTab) {
                    Text("Tổng quan").tag(0)
                    Text("Công việc").tag(1)
                    Text("Vật tư").tag(2)
                    Text("Nhân sự").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch selectedTab {
                        case 0:
                            overviewTab(proj)
                        case 1:
                            workTab(proj)
                        case 2:
                            materialsAndAssetsTab
                        default:
                            membersAndSubProjectsTab(proj)
                        }
                    }
                    .padding(12)
                }
            } else {
                Spacer()
                Text("Không tìm thấy dự án").foregroundColor(.secondary)
                Spacer()
            }
        }
        .navigationTitle(project?.name ?? "Chi tiết dự án")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if canEditProjects, let p = project {
                    Button {
                        editName = p.name
                        editLocation = p.location ?? ""
                        editDesc = p.description ?? ""
                        editBudget = p.budget ?? ""
                        showEditProject = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                }
                Button { Task { await reloadAll() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .sheet(isPresented: $showEditProject) {
            editProjectSheet
        }
        .sheet(isPresented: $showAddItem) {
            addItemSheet
        }
        .sheet(isPresented: Binding(
            get: { progressTargetItem != nil },
            set: { if !$0 { progressTargetItem = nil } }
        )) {
            updateItemProgressSheet
        }
        .sheet(isPresented: $showCreateTask) {
            CreateTaskScreen(initialProjectId: projectId, onSaved: { Task { await reloadAll() } })
        }
        .sheet(isPresented: $showAddMaterial) {
            addMaterialSheet
        }
        .sheet(isPresented: $showAddMember) {
            addMemberSheet
        }
        .sheet(isPresented: $showAddSubProject) {
            addSubProjectSheet
        }
        .alert("Xóa dự án?", isPresented: $showDeleteProjectConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa", role: .destructive) {
                Task {
                    if (try? await SupabaseApi.shared.deleteProject(projectId: projectId)) == true {
                        await MainActor.run { presentationMode.wrappedValue.dismiss() }
                    }
                }
            }
        } message: {
            Text("Toàn bộ dữ liệu liên quan sẽ bị xóa.")
        }
        .alert("Còn công việc chưa hoàn thành", isPresented: $showIncompleteAlert) {
            Button("Hủy", role: .cancel) {}
            Button("Vẫn hoàn thành") {
                Task {
                    let iso = ISO8601DateFormatter().string(from: Date())
                    _ = try? await SupabaseApi.shared.updateProject(
                        projectId: projectId,
                        payload: UpdateProjectPayload(status: "completed", completed_at: iso)
                    )
                    await reloadAll()
                }
            }
        } message: {
            Text("Dự án vẫn còn \(incompleteItems.count) hạng mục/nhiệm vụ/dự án con chưa hoàn thành.")
        }
        .task {
            await reloadAll()
        }
    }

    // MARK: - Tab 0: Tổng quan
    @ViewBuilder
    private func overviewTab(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tiến độ tổng thể").font(.system(size: 14, weight: .bold))
                Spacer()
                Text("\(overallProgress)%").font(.system(size: 18, weight: .bold)).foregroundColor(overallProgress >= 100 ? primaryGreen : .blue)
            }
            ProgressView(value: Double(overallProgress), total: 100)
                .tint(overallProgress >= 100 ? primaryGreen : .blue)

            if canEditProjects {
                HStack {
                    Text("Trạng thái:").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Menu {
                        ForEach([("planning", "Kế hoạch"), ("in_progress", "Đang thực hiện"), ("completed", "Hoàn thành"), ("on_hold", "Tạm dừng")], id: \.0) { code, lbl in
                            Button(lbl) { changeStatus(to: code) }
                        }
                    } label: {
                        Text(statusLabel(p.status ?? "planning"))
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(primaryGreen.opacity(0.14))
                            .foregroundColor(primaryGreen)
                            .cornerRadius(8)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)

        VStack(alignment: .leading, spacing: 8) {
            Text("Thông tin dự án").font(.system(size: 14, weight: .bold))
            infoRow("Địa điểm", (p.location?.isEmpty == false) ? p.location! : "Chưa cập nhật")
            infoRow("Ngày bắt đầu", String((p.start_date ?? "--").prefix(10)))
            infoRow("Ngày kết thúc", String((p.end_date ?? "--").prefix(10)))
            infoRow("Ngân sách", formatBudget(p.budget))
            if let desc = p.description, !desc.isEmpty {
                Divider()
                Text("Mô tả").font(.caption).foregroundColor(.secondary)
                Text(desc).font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)

        if canEditProjects {
            Button(role: .destructive) {
                showDeleteProjectConfirm = true
            } label: {
                Text("Xóa dự án này")
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.red.opacity(0.12))
                    .foregroundColor(.red)
                    .cornerRadius(10)
            }
        }
    }

    // MARK: - Tab 1: Công việc & Pipeline 8 giai đoạn
    @ViewBuilder
    private func workTab(_ p: Project) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                stageChip("all", "Tất cả (\(items.count))")
                ForEach(ProjectPipeline.stages) { st in
                    let stItems = items.filter { $0.stage == st.key }
                    stageChip(st.key, "\(st.stepNumber). \(st.short) (\(stItems.count))")
                }
            }
        }

        if canEditProjects {
            HStack(spacing: 8) {
                Button {
                    newItemStage = selectedStageKey == "all" ? "info" : selectedStageKey
                    newItemSubstage = ProjectPipeline.stages.first(where: { $0.key == newItemStage })?.substages.first?.key ?? ""
                    showAddItem = true
                } label: {
                    Text("+ Thêm hạng mục")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(primaryGreen)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
                Button {
                    showCreateTask = true
                } label: {
                    Text("+ Giao nhiệm vụ")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
            }
        }

        let visibleItems = selectedStageKey == "all" ? items : items.filter { $0.stage == selectedStageKey }
        if visibleItems.isEmpty {
            Text("Chưa có hạng mục nào trong giai đoạn này.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.vertical, 12)
        } else {
            ForEach(visibleItems) { item in
                projectItemCard(item)
            }
        }

        Divider().padding(.vertical, 4)
        Text("Nhiệm vụ liên kết dự án (\(tasks.count))")
            .font(.system(size: 14, weight: .bold))
        if tasks.isEmpty {
            Text("Chưa có nhiệm vụ nào gắn với dự án này.")
                .font(.caption)
                .foregroundColor(.secondary)
        } else {
            ForEach(tasks) { t in
                NavigationLink(destination: TaskDetailScreen(taskId: t.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 14, weight: .semibold)).foregroundColor(.primary)
                            Text("Tiến độ: \(t.progress)%").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundColor(.secondary)
                    }
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func stageChip(_ key: String, _ title: String) -> some View {
        let isSel = selectedStageKey == key
        return Button {
            selectedStageKey = key
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSel ? .bold : .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSel ? primaryGreen : Color(.systemGray5))
                .foregroundColor(isSel ? .white : .primary)
                .cornerRadius(14)
        }
    }

    @ViewBuilder
    private func projectItemCard(_ item: ProjectItem) -> some View {
        let stageObj = ProjectPipeline.stages.first { $0.key == item.stage }
        let subLabel = ProjectPipeline.substageLabel(stageKey: item.stage, rawSubstage: item.substage)
        let branchLabel = ProjectPipeline.branchLabel(stageKey: item.stage, rawSubstage: item.substage, customGroups: workGroups)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(stageObj?.short ?? item.stage) · \(subLabel)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(primaryGreen)
                Spacer()
                Text(branchLabel)
                    .font(.system(size: 10))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.gray.opacity(0.15))
                    .cornerRadius(6)
            }

            Text(item.item_name)
                .font(.system(size: 14, weight: .bold))

            if let desc = item.description, !desc.isEmpty {
                Text(desc).font(.caption).foregroundColor(.secondary)
            }

            HStack {
                ProgressView(value: Double(item.completion_percentage), total: 100)
                    .tint(item.completion_percentage >= 100 ? primaryGreen : .blue)
                Text("\(item.completion_percentage)%")
                    .font(.system(size: 12, weight: .bold))
            }

            if let reason = item.last_update_reason, !reason.isEmpty {
                Text("Lý do: \(reason)").font(.caption2).foregroundColor(.secondary)
            }

            if canEditProjects {
                HStack(spacing: 8) {
                    Button {
                        progressTargetItem = item
                        progressValue = item.completion_percentage
                        progressReason = ""
                    } label: {
                        Text("Cập nhật tiến độ")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.blue.opacity(0.12))
                            .foregroundColor(.blue)
                            .cornerRadius(8)
                    }
                    Spacer()
                    Button {
                        Task {
                            _ = try? await SupabaseApi.shared.deleteProjectItem(itemId: item.id)
                            await reloadAll()
                        }
                    } label: {
                        Image(systemName: "trash").font(.caption).foregroundColor(.red)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    // MARK: - Tab 2: Vật tư & CCDC
    @ViewBuilder
    private var materialsAndAssetsTab: some View {
        HStack {
            Text("Vật tư dự án (\(materials.count))").font(.system(size: 14, weight: .bold))
            Spacer()
            if canEditProjects {
                Button("+ Thêm vật tư") { showAddMaterial = true }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(primaryGreen)
            }
        }

        if materials.isEmpty {
            Text("Chưa có vật tư nào cho dự án.").font(.caption).foregroundColor(.secondary)
        } else {
            ForEach(materials, id: \.0.id) { mat, inv in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(inv?.product_name ?? "Vật tư").font(.system(size: 14, weight: .semibold))
                        Text("Cần: \(Int(mat.quantity_needed)) \(inv?.unit ?? "") · Đã xuất: \(Int(mat.quantity_issued))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if canEditProjects {
                        Button {
                            Task {
                                _ = try? await SupabaseApi.shared.deleteProjectMaterial(materialId: mat.id)
                                await reloadAll()
                            }
                        } label: {
                            Image(systemName: "trash").foregroundColor(.red)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            }
        }

        Divider().padding(.vertical, 6)
        Text("Công cụ dụng cụ phân bổ (\(assets.count))").font(.system(size: 14, weight: .bold))
        if assets.isEmpty {
            Text("Chưa có CCDC nào phân bổ cho dự án.").font(.caption).foregroundColor(.secondary)
        } else {
            ForEach(assets) { a in
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.asset_master_data?.asset_name ?? "CCDC").font(.system(size: 14, weight: .semibold))
                    Text("SL: \(Int(a.quantity ?? 1)) \(a.asset_master_data?.unit ?? "") · Người nhận: \(a.recipient_name ?? a.allocated_to_name ?? "--")")
                        .font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            }
        }
    }

    // MARK: - Tab 3: Thành viên & Dự án con
    @ViewBuilder
    private func membersAndSubProjectsTab(_ p: Project) -> some View {
        HStack {
            Text("Thành viên dự án (\(members.count))").font(.system(size: 14, weight: .bold))
            Spacer()
            if canEditProjects {
                Button("+ Thêm thành viên") { showAddMember = true }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(primaryGreen)
            }
        }

        if members.isEmpty {
            Text("Chưa có thành viên nào.").font(.caption).foregroundColor(.secondary)
        } else {
            ForEach(Array(members.enumerated()), id: \.offset) { _, m in
                let displayName = m.user_id.flatMap { empByUserId[$0]?.full_name }
                    ?? (m.manual_name?.isEmpty == false ? m.manual_name! : "Thành viên")
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName).font(.system(size: 14, weight: .semibold))
                        Text("Vai trò: \(m.role ?? "member")").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if canEditProjects, let mid = m.id {
                        Button {
                            Task {
                                _ = try? await SupabaseApi.shared.removeProjectMember(memberId: mid)
                                await reloadAll()
                            }
                        } label: {
                            Image(systemName: "trash").foregroundColor(.red)
                        }
                    }
                }
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)
            }
        }

        Divider().padding(.vertical, 6)
        HStack {
            Text("Dự án con (\(subProjects.count))").font(.system(size: 14, weight: .bold))
            Spacer()
            if canEditProjects {
                Button("+ Tạo dự án con") { showAddSubProject = true }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(primaryGreen)
            }
        }
        if subProjects.isEmpty {
            Text("Chưa có dự án con.").font(.caption).foregroundColor(.secondary)
        } else {
            ForEach(subProjects) { sub in
                NavigationLink(destination: ProjectDetailScreen(projectId: sub.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sub.name).font(.system(size: 14, weight: .semibold)).foregroundColor(.primary)
                            Text(statusLabel(sub.status ?? "planning")).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundColor(.secondary)
                    }
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Sheets
    private var editProjectSheet: some View {
        NavigationView {
            Form {
                TextField("Tên dự án *", text: $editName)
                TextField("Địa điểm", text: $editLocation)
                TextField("Mô tả", text: $editDesc)
                TextField("Ngân sách", text: $editBudget).keyboardType(.decimalPad)
                Button("Lưu thay đổi") {
                    Task {
                        let b = Double(editBudget.replacingOccurrences(of: ",", with: ""))
                        _ = try? await SupabaseApi.shared.updateProject(
                            projectId: projectId,
                            payload: UpdateProjectPayload(
                                name: editName,
                                description: editDesc.isEmpty ? nil : editDesc,
                                location: editLocation.isEmpty ? nil : editLocation,
                                budget: b
                            )
                        )
                        await MainActor.run { showEditProject = false }
                        await reloadAll()
                    }
                }
                .foregroundColor(primaryGreen)
            }
            .navigationTitle("Chỉnh sửa dự án")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { showEditProject = false } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var addItemSheet: some View {
        NavigationView {
            Form {
                TextField("Tên hạng mục *", text: $newItemName)
                TextField("Mô tả", text: $newItemDesc)
                Picker("Giai đoạn", selection: $newItemStage) {
                    ForEach(ProjectPipeline.stages) { st in
                        Text("\(st.stepNumber). \(st.label)").tag(st.key)
                    }
                }
                .onChange(of: newItemStage) { s in
                    newItemSubstage = ProjectPipeline.stages.first(where: { $0.key == s })?.substages.first?.key ?? ""
                }
                if let stageObj = ProjectPipeline.stages.first(where: { $0.key == newItemStage }) {
                    Picker("Bước con", selection: $newItemSubstage) {
                        ForEach(stageObj.substages) { sub in
                            Text(sub.label).tag(sub.key)
                        }
                    }
                }
                Picker("Nhóm", selection: $newItemBranch) {
                    ForEach(ProjectPipeline.defaultWorkGroups(stageKey: newItemStage)) { g in
                        Text(g.label).tag(g.key)
                    }
                }
                Button("Thêm hạng mục") {
                    let clean = newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    let encodedSub = ProjectPipeline.encodeSubstage(newItemSubstage, branch: newItemBranch)
                    Task {
                        let payload = CreateProjectItemPayload(
                            project_id: projectId,
                            item_name: clean,
                            description: newItemDesc.isEmpty ? nil : newItemDesc,
                            stage: newItemStage,
                            substage: encodedSub,
                            created_by: store.session.userId
                        )
                        _ = try? await SupabaseApi.shared.createProjectItem(payload: payload)
                        await MainActor.run {
                            newItemName = ""; newItemDesc = ""; showAddItem = false
                        }
                        await reloadAll()
                    }
                }
                .foregroundColor(primaryGreen)
            }
            .navigationTitle("Thêm hạng mục dự án")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { showAddItem = false } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var updateItemProgressSheet: some View {
        NavigationView {
            Form {
                if let item = progressTargetItem {
                    Text(item.item_name).font(.headline)
                    Picker("Tiến độ", selection: $progressValue) {
                        Text("0%").tag(0)
                        Text("25%").tag(25)
                        Text("50%").tag(50)
                        Text("75%").tag(75)
                        Text("100%").tag(100)
                    }
                    .pickerStyle(.segmented)
                    TextField("Lý do / ghi chú cập nhật", text: $progressReason)
                    Button("Lưu tiến độ") {
                        Task {
                            let reason = progressReason.trimmingCharacters(in: .whitespacesAndNewlines)
                            _ = try? await SupabaseApi.shared.updateProjectItemProgress(
                                itemId: item.id,
                                progress: progressValue,
                                statusOverride: progressValue >= 100 ? "completed" : (progressValue > 0 ? "in_progress" : "pending"),
                                reason: reason.isEmpty ? "Cập nhật tiến độ trên iOS" : reason
                            )
                            await MainActor.run { progressTargetItem = nil }
                            await reloadAll()
                        }
                    }
                    .foregroundColor(primaryGreen)
                }
            }
            .navigationTitle("Cập nhật tiến độ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { progressTargetItem = nil } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var addMaterialSheet: some View {
        NavigationView {
            Form {
                Picker("Chọn vật tư từ kho *", selection: $selectedInvId) {
                    Text("— Chọn vật tư —").tag(String?.none)
                    ForEach(inventoryList) { inv in
                        Text("\(inv.product_name) (Tồn: \(Int(inv.stock_quantity ?? 0)))").tag(String?.some(inv.id))
                    }
                }
                TextField("Số lượng cần", text: $matQty).keyboardType(.decimalPad)
                TextField("Ghi chú", text: $matNotes)
                Button("Thêm vật tư") {
                    guard let iid = selectedInvId else { return }
                    let qty = Double(matQty) ?? 1
                    Task {
                        let payload = CreateProjectMaterialPayload(
                            project_id: projectId,
                            inventory_item_id: iid,
                            quantity_needed: qty,
                            notes: matNotes.isEmpty ? nil : matNotes,
                            created_by: store.session.userId
                        )
                        _ = try? await SupabaseApi.shared.addProjectMaterial(payload: payload)
                        await MainActor.run { matNotes = ""; showAddMaterial = false }
                        await reloadAll()
                    }
                }
                .foregroundColor(primaryGreen)
            }
            .navigationTitle("Thêm vật tư dự án")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { showAddMaterial = false } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var addMemberSheet: some View {
        NavigationView {
            Form {
                Picker("Chọn nhân viên", selection: $memberUserId) {
                    Text("— Nhập tên thủ công bên dưới —").tag(String?.none)
                    ForEach(employees.filter { !($0.user_id ?? "").isEmpty }) { e in
                        Text(e.full_name).tag(String?.some(e.user_id!))
                    }
                }
                if memberUserId == nil {
                    TextField("Hoặc nhập tên thành viên", text: $memberManualName)
                }
                TextField("Vai trò (vd: Chỉ huy trưởng, Kỹ thuật)", text: $memberRole)
                Button("Thêm thành viên") {
                    Task {
                        let payload = CreateTeamMemberPayload(
                            project_id: projectId,
                            user_id: memberUserId,
                            manual_name: memberUserId == nil ? memberManualName : nil,
                            role: memberRole.isEmpty ? "member" : memberRole
                        )
                        _ = try? await SupabaseApi.shared.addProjectMember(payload: payload)
                        await MainActor.run {
                            memberManualName = ""; showAddMember = false
                        }
                        await reloadAll()
                    }
                }
                .foregroundColor(primaryGreen)
            }
            .navigationTitle("Thêm thành viên")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { showAddMember = false } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var addSubProjectSheet: some View {
        NavigationView {
            Form {
                TextField("Tên dự án con *", text: $subName)
                TextField("Mô tả", text: $subDesc)
                Button("Tạo dự án con") {
                    guard !subName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    Task {
                        _ = try? await SupabaseApi.shared.createSubProject(
                            parentProjectId: projectId,
                            name: subName,
                            description: subDesc,
                            userId: store.session.userId
                        )
                        await MainActor.run { subName = ""; subDesc = ""; showAddSubProject = false }
                        await reloadAll()
                    }
                }
                .foregroundColor(primaryGreen)
            }
            .navigationTitle("Tạo dự án con")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Đóng") { showAddSubProject = false } }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Helpers
    private func changeStatus(to newStatus: String) {
        Task {
            if newStatus == "completed" {
                let inc = await SupabaseApi.shared.fetchIncompleteProjectWork(projectId: projectId)
                if !inc.isEmpty {
                    await MainActor.run {
                        incompleteItems = inc
                        showIncompleteAlert = true
                    }
                    return
                }
            }
            let iso = newStatus == "completed" ? ISO8601DateFormatter().string(from: Date()) : nil
            _ = try? await SupabaseApi.shared.updateProject(
                projectId: projectId,
                payload: UpdateProjectPayload(status: newStatus, completed_at: iso)
            )
            await reloadAll()
        }
    }

    private func reloadAll() async {
        loading = true
        let proj = try? await SupabaseApi.shared.getProjectById(projectId: projectId)
        async let itemsReq = SupabaseApi.shared.getProjectItems(projectId: projectId)
        async let wgReq = SupabaseApi.shared.getWorkGroups(projectId: projectId)
        async let memReq = SupabaseApi.shared.getProjectMembers(projectId: projectId)
        async let subReq = SupabaseApi.shared.getSubProjects(parentProjectId: projectId)
        async let matReq = SupabaseApi.shared.getProjectMaterials(projectId: projectId)
        async let assetReq = SupabaseApi.shared.getProjectAssets(projectId: projectId)
        async let empReq = SupabaseApi.shared.getAllEmployees()
        async let invReq = SupabaseApi.shared.getInventoryItems()
        let tList = (try? await SupabaseApi.shared.getProjectTasks(projectId: projectId, projectName: proj?.name ?? "")) ?? []

        let iList = (try? await itemsReq) ?? []
        let wList = (try? await wgReq) ?? []
        let mList = (try? await memReq) ?? []
        let sList = (try? await subReq) ?? []
        let mtList = (try? await matReq) ?? []
        let aList = (try? await assetReq) ?? []
        let eList = (try? await empReq) ?? []
        let ivList = (try? await invReq) ?? []

        await MainActor.run {
            project = proj
            items = iList
            workGroups = wList
            tasks = tList
            members = mList
            subProjects = sList
            materials = mtList
            assets = aList
            employees = eList
            inventoryList = ivList
            loading = false
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.system(size: 13, weight: .medium))
        }
    }

    private func statusLabel(_ s: String) -> String {
        switch s {
        case "in_progress": return "Đang thực hiện"
        case "completed": return "Hoàn thành"
        case "on_hold": return "Tạm dừng"
        default: return "Kế hoạch"
        }
    }

    private func formatBudget(_ raw: String?) -> String {
        guard let raw = raw, let d = Double(raw), d > 0 else { return "Chưa cập nhật" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        return (f.string(from: NSNumber(value: d)) ?? raw) + " đ"
    }
}
