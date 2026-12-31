import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct PendingReportFile: Identifiable {
    let id = UUID()
    let name: String
    let mimeType: String
    let data: Data
}

struct TaskDetailScreen: View {
    let taskId: String
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var store: SessionStore

    @State private var task: HrTask?
    @State private var assignees: [HrTaskAssignee] = []
    @State private var reports: [HrTaskReport] = []
    @State private var employees: [Employee] = []
    @State private var categories: [TaskCategory] = []
    @State private var loading = true

    @State private var commentText = ""
    @State private var sendingComment = false
    @State private var pendingFiles: [PendingReportFile] = []
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var uploadErrorMsg: String?

    @State private var showDeclineSheet = false
    @State private var declineReason = ""

    @State private var showSubmitReviewSheet = false
    @State private var submitReviewNote = ""

    @State private var showReviewActionSheet = false
    @State private var reviewIsApprove = true
    @State private var reviewRating = "pass"
    @State private var reviewScore = 100
    @State private var reviewNote = ""

    @State private var showDeleteConfirm = false
    @State private var showReopenConfirm = false
    @State private var showEditSheet = false

    private let primaryGreen = Color(red: 0.18, green: 0.49, blue: 0.20)

    private var myUserId: String? { store.session.userId }
    private var myEmployeeId: String? { store.session.employeeId }
    private var myName: String { store.session.employeeName ?? "Nhân sự" }
    private var hasHrPermission: Bool {
        store.session.canEditModules.contains("hr-tasks")
            || store.session.canEditModules.contains("hr_tasks")
            || store.session.canEditModules.contains("tasks")
    }

    private var empMap: [String: Employee] {
        var map: [String: Employee] = [:]
        for e in employees {
            map[e.id] = e
            if let uid = e.user_id, !uid.isEmpty { map[uid] = e }
        }
        return map
    }

    private var catMap: [String: TaskCategory] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    private var owners: [HrTaskAssignee] {
        let o = assignees.filter { $0.role == "owner" }
        if !o.isEmpty { return o }
        if let aid = task?.assigned_to, !aid.isEmpty {
            return [HrTaskAssignee(id: nil, task_id: taskId, employee_id: aid, user_id: nil, role: "owner")]
        }
        return []
    }

    private var collaborators: [HrTaskAssignee] {
        assignees.filter { $0.role == "collaborator" }
    }

    private var isAssignedToMe: Bool {
        task?.assigned_to == myEmployeeId
            || assignees.contains { $0.employee_id == myEmployeeId || $0.user_id == myUserId }
    }

    private var isCreator: Bool { task?.created_by == myUserId }
    private var canManageTask: Bool { hasHrPermission || isCreator }

    var body: some View {
        VStack(spacing: 0) {
            if loading && task == nil {
                Spacer()
                ProgressView("Đang tải chi tiết…")
                Spacer()
            } else if let current = task {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerSection(current)
                        progressSection(current)
                        infoGridSection(current)
                        assigneesSection(current)
                        if let desc = current.description, !desc.isEmpty {
                            textCard(title: "Mô tả chi tiết", content: desc)
                        }
                        if let notes = current.notes, !notes.isEmpty {
                            textCard(title: "Ghi chú", content: notes)
                        }
                        reviewInfoSection(current)
                        reportsSection
                    }
                    .padding(14)
                }

                Divider()
                if let err = uploadErrorMsg {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                }
                if !pendingFiles.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pendingFiles) { pf in
                                HStack(spacing: 4) {
                                    Image(systemName: "paperclip").font(.caption2)
                                    Text(pf.name).font(.caption).lineLimit(1)
                                    Button {
                                        pendingFiles.removeAll { $0.id == pf.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").font(.caption)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(primaryGreen.opacity(0.12))
                                .foregroundColor(primaryGreen)
                                .cornerRadius(12)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                }
                HStack(spacing: 8) {
                    Menu {
                        Button {
                            showPhotoPicker = true
                        } label: {
                            Label("Chọn ảnh từ thư viện", systemImage: "photo")
                        }
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Chọn tệp (PDF, Word, Excel...)", systemImage: "doc")
                        }
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 18))
                            .foregroundColor(primaryGreen)
                            .frame(width: 30, height: 30)
                    }
                    .disabled(sendingComment)

                    TextField("Viết báo cáo hoặc đính kèm tệp…", text: $commentText)
                        .textFieldStyle(.roundedBorder)
                    let canSend = !sendingComment && (!commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingFiles.isEmpty)
                    Button(action: sendComment) {
                        if sendingComment {
                            ProgressView().frame(width: 30, height: 30)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .foregroundColor(canSend ? primaryGreen : .gray)
                                .frame(width: 30, height: 30)
                        }
                    }
                    .disabled(!canSend)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))
            } else {
                Spacer()
                Text("Không tìm thấy nhiệm vụ").foregroundColor(.secondary)
                Spacer()
            }
        }
        .navigationTitle("Chi tiết nhiệm vụ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if canManageTask {
                    Button { showEditSheet = true } label: { Image(systemName: "pencil") }
                    Button { showDeleteConfirm = true } label: { Image(systemName: "trash").foregroundColor(.red) }
                }
                Button { Task { await reload() } } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .alert("Xóa nhiệm vụ?", isPresented: $showDeleteConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa", role: .destructive) {
                Task {
                    if (try? await SupabaseApi.shared.deleteTask(taskId: taskId)) == true {
                        await MainActor.run { presentationMode.wrappedValue.dismiss() }
                    }
                }
            }
        } message: {
            Text("Hành động này không thể hoàn tác.")
        }
        .alert("Mở lại nhiệm vụ?", isPresented: $showReopenConfirm) {
            Button("Hủy", role: .cancel) {}
            Button("Mở lại") {
                Task {
                    _ = try? await SupabaseApi.shared.reopenTask(taskId: taskId)
                    await reload()
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            CreateTaskScreen(taskId: taskId, onSaved: { Task { await reload() } })
        }
        .sheet(isPresented: $showPhotoPicker) {
            ReportPhotoPicker { imgData, fileName in
                if let imgData = imgData {
                    pendingFiles.append(PendingReportFile(name: fileName, mimeType: "image/jpeg", data: imgData))
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let d = try? Data(contentsOf: url) {
                        let name = url.lastPathComponent
                        let mime = mimeTypeForExtension(url.pathExtension)
                        pendingFiles.append(PendingReportFile(name: name, mimeType: mime, data: d))
                    }
                }
            }
        }
        .sheet(isPresented: $showDeclineSheet) {
            NavigationView {
                Form {
                    Section(header: Text("Lý do từ chối")) {
                        TextField("Nhập lý do từ chối…", text: $declineReason)
                    }
                    Button("Xác nhận từ chối") {
                        Task {
                            _ = try? await SupabaseApi.shared.respondAcceptance(
                                taskId: taskId,
                                employeeId: myEmployeeId,
                                accepted: false,
                                note: declineReason.isEmpty ? nil : declineReason
                            )
                            await MainActor.run { showDeclineSheet = false }
                            await reload()
                        }
                    }
                    .foregroundColor(.red)
                }
                .navigationTitle("Từ chối nhiệm vụ")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { showDeclineSheet = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showSubmitReviewSheet) {
            NavigationView {
                Form {
                    Section(header: Text("Ghi chú báo hoàn thành")) {
                        TextField("Kết quả thực hiện (tuỳ chọn)", text: $submitReviewNote)
                    }
                    Button("Gửi báo hoàn thành (Chờ nghiệm thu)") {
                        guard let uid = myUserId else { return }
                        Task {
                            _ = try? await SupabaseApi.shared.submitTaskForReview(
                                taskId: taskId,
                                note: submitReviewNote,
                                actorId: uid,
                                actorName: myName
                            )
                            await MainActor.run {
                                submitReviewNote = ""
                                showSubmitReviewSheet = false
                            }
                            await reload()
                        }
                    }
                    .foregroundColor(primaryGreen)
                }
                .navigationTitle("Báo hoàn thành")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { showSubmitReviewSheet = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .sheet(isPresented: $showReviewActionSheet) {
            NavigationView {
                Form {
                    Picker("Kết quả", selection: $reviewIsApprove) {
                        Text("Duyệt ĐẠT").tag(true)
                        Text("Yêu cầu làm lại").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if reviewIsApprove {
                        Stepper("Điểm đánh giá: \(reviewScore)%", value: $reviewScore, in: 0...100, step: 5)
                        Picker("Xếp loại", selection: $reviewRating) {
                            Text("Xuất sắc").tag("excellent")
                            Text("Đạt").tag("pass")
                            Text("Cần cải thiện").tag("improve")
                            Text("Không đạt").tag("fail")
                        }
                    }
                    TextField("Nhận xét nghiệm thu", text: $reviewNote)

                    Button(reviewIsApprove ? "Xác nhận DUYỆT" : "Gửi yêu cầu LÀM LẠI") {
                        Task {
                            _ = try? await SupabaseApi.shared.reviewTask(
                                taskId: taskId,
                                approve: reviewIsApprove,
                                score: reviewIsApprove ? reviewScore : nil,
                                rating: reviewIsApprove ? reviewRating : nil,
                                note: reviewNote,
                                reviewerId: myUserId,
                                reviewerName: myName
                            )
                            await MainActor.run {
                                reviewNote = ""
                                showReviewActionSheet = false
                            }
                            await reload()
                        }
                    }
                    .foregroundColor(reviewIsApprove ? primaryGreen : .orange)
                }
                .navigationTitle("Nghiệm thu nhiệm vụ")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Đóng") { showReviewActionSheet = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
        .task {
            await reload()
        }
    }

    @ViewBuilder
    private func headerSection(_ t: HrTask) -> some View {
        let catName = t.category_id.flatMap { catMap[$0]?.name } ?? t.category
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    detailBadge(statusLabel(t.status), color: statusColor(t.status))
                    detailBadge(priorityLabel(t.priority), color: priorityColor(t.priority))
                    if let c = catName, !c.isEmpty {
                        detailBadge(c, color: .secondary)
                    }
                }
            }

            Text(t.title)
                .font(.system(size: 20, weight: .bold))

            if t.status == "awaiting_acceptance" || t.acceptance_status == "pending", isAssignedToMe {
                HStack(spacing: 8) {
                    Button {
                        Task {
                            _ = try? await SupabaseApi.shared.respondAcceptance(taskId: taskId, employeeId: myEmployeeId, accepted: true)
                            await reload()
                        }
                    } label: {
                        Text("✓ Tiếp nhận").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(primaryGreen).foregroundColor(.white).cornerRadius(8)
                    }
                    Button {
                        showDeclineSheet = true
                    } label: {
                        Text("✕ Từ chối").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(Color.red.opacity(0.14)).foregroundColor(.red).cornerRadius(8)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    if t.status != "completed" {
                        Button {
                            if t.status == "pending_review" && canManageTask {
                                showReviewActionSheet = true
                            } else {
                                showSubmitReviewSheet = true
                            }
                        } label: {
                            Text(t.status == "pending_review" && canManageTask ? "✓ Nghiệm thu" : "✓ Hoàn thành")
                                .font(.system(size: 13, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(primaryGreen)
                                .foregroundColor(.white)
                                .cornerRadius(8)
                        }
                    } else if canManageTask {
                        Button { showReopenConfirm = true } label: {
                            Text("↺ Mở lại").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(Color.orange.opacity(0.16)).foregroundColor(.orange).cornerRadius(8)
                        }
                    }

                    if canManageTask {
                        Button { showEditSheet = true } label: {
                            Text("✎ Chỉnh sửa").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(Color(.secondarySystemBackground)).foregroundColor(.primary).cornerRadius(8)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func progressSection(_ t: HrTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tiến độ hoàn thành").font(.system(size: 13, weight: .bold))
                Spacer()
                Text("\(t.progress)%").font(.system(size: 17, weight: .bold)).foregroundColor(t.progress >= 100 ? primaryGreen : .blue)
            }
            ProgressView(value: Double(t.progress), total: 100)
                .tint(t.progress >= 100 ? primaryGreen : .blue)
            if isAssignedToMe && t.status != "completed" {
                HStack(spacing: 6) {
                    ForEach([0, 25, 50, 75, 100], id: \.self) { p in
                        Button {
                            Task {
                                _ = try? await SupabaseApi.shared.updateTaskProgress(taskId: taskId, progress: p)
                                await reload()
                            }
                        } label: {
                            Text("\(p)%")
                                .font(.system(size: 11, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(t.progress == p ? primaryGreen : Color(.systemGray5))
                                .foregroundColor(t.progress == p ? .white : .primary)
                                .cornerRadius(8)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    @ViewBuilder
    private func infoGridSection(_ t: HrTask) -> some View {
        let ownerName = owners.compactMap { $0.employee_id.flatMap { empMap[$0]?.full_name } ?? $0.user_id.flatMap { empMap[$0]?.full_name } }.first
            ?? t.assigned_to.flatMap { empMap[$0]?.full_name }
            ?? "Chưa chỉ định"
        let projName = (t.project_name?.isEmpty == false) ? t.project_name! : "Không thuộc dự án"
        let createdDate = String((t.created_date ?? t.created_at ?? "--").prefix(10))
        let dueDate = String((t.due_date ?? "--").prefix(10))

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                infoBox(label: "Người thực hiện", value: ownerName)
                infoBox(label: "Dự án", value: projName)
            }
            HStack(spacing: 8) {
                infoBox(label: "Ngày tạo", value: createdDate)
                infoBox(label: "Hạn hoàn thành", value: dueDate)
            }
        }
    }

    private func infoBox(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }

    @ViewBuilder
    private func assigneesSection(_ t: HrTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nhân sự thực hiện").font(.system(size: 14, weight: .bold))
            Text("Phụ trách (\(owners.count))").font(.caption).foregroundColor(.secondary)
            if owners.isEmpty {
                Text("Chưa có người phụ trách").font(.caption).foregroundColor(.secondary)
            } else {
                ForEach(Array(owners.enumerated()), id: \.offset) { _, a in
                    let name = a.employee_id.flatMap { empMap[$0]?.full_name } ?? a.user_id.flatMap { empMap[$0]?.full_name } ?? "Nhân sự"
                    Text("• \(name)").font(.subheadline)
                }
            }

            if !collaborators.isEmpty {
                Text("Phối hợp (\(collaborators.count))").font(.caption).foregroundColor(.secondary).padding(.top, 4)
                ForEach(Array(collaborators.enumerated()), id: \.offset) { _, a in
                    let name = a.employee_id.flatMap { empMap[$0]?.full_name } ?? a.user_id.flatMap { empMap[$0]?.full_name } ?? "Nhân sự"
                    Text("• \(name)").font(.subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    @ViewBuilder
    private func reviewInfoSection(_ t: HrTask) -> some View {
        if let rs = t.review_status, !rs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Kết quả nghiệm thu").font(.system(size: 14, weight: .bold))
                Text("Trạng thái: \(rs == "approved" ? "Đạt" : (rs == "rework" ? "Yêu cầu làm lại" : "Chờ duyệt"))")
                    .font(.subheadline)
                if let score = t.review_score {
                    Text("Điểm: \(score)%").font(.subheadline)
                }
                if let note = t.review_note, !note.isEmpty {
                    Text("Nhận xét: \(note)").font(.subheadline).foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
    }

    private func textCard(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .bold))
            Text(content).font(.subheadline).foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private var reportsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Báo cáo & Bình luận (\(reports.count))").font(.system(size: 14, weight: .bold))
            if reports.isEmpty {
                Text("Chưa có báo cáo tiến độ nào").font(.caption).foregroundColor(.secondary)
            } else {
                ForEach(reports) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(r.reporter_name ?? empMap[r.user_id]?.full_name ?? "Nhân sự")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(primaryGreen)
                            Spacer()
                            if let dt = r.created_at?.prefix(10) {
                                Text(String(dt)).font(.caption2).foregroundColor(.secondary)
                            }
                        }
                        if !r.content.isEmpty {
                            Text(r.content).font(.subheadline)
                        }
                        if let atts = r.attachments, !atts.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(atts) { att in
                                    let isImg = (att.type?.lowercased().hasPrefix("image/") == true)
                                        || att.name.lowercased().hasSuffix(".png")
                                        || att.name.lowercased().hasSuffix(".jpg")
                                        || att.name.lowercased().hasSuffix(".jpeg")
                                        || att.name.lowercased().hasSuffix(".webp")
                                    if isImg, let thumb = URL(string: resolveDriveThumbUrl(att.url)) {
                                        Button {
                                            if let openU = URL(string: att.url) { UIApplication.shared.open(openU) }
                                        } label: {
                                            AsyncImage(url: thumb) { phase in
                                                switch phase {
                                                case .success(let img):
                                                    img.resizable().scaledToFill()
                                                        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 180)
                                                        .clipped().cornerRadius(8)
                                                case .failure:
                                                    Label(att.name, systemImage: "photo").font(.caption)
                                                default:
                                                    ProgressView().frame(height: 80)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        Button {
                                            if let openU = URL(string: att.url) { UIApplication.shared.open(openU) }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "paperclip").foregroundColor(primaryGreen)
                                                Text(att.name.isEmpty ? "Tệp đính kèm" : att.name)
                                                    .font(.caption).lineLimit(1)
                                                Spacer()
                                                Image(systemName: "arrow.up.right.square").font(.caption).foregroundColor(.secondary)
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 6)
                                            .background(Color(.systemBackground))
                                            .cornerRadius(6)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(10)
                    .background(Color(.systemGray6))
                    .cornerRadius(8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func sendComment() {
        let txt = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!txt.isEmpty || !pendingFiles.isEmpty), let uid = myUserId else { return }
        sendingComment = true
        uploadErrorMsg = nil
        let filesToUpload = pendingFiles
        let folderTitle = "Báo cáo · \(String((txt.isEmpty ? (task?.title ?? "Nhiệm vụ") : txt).prefix(40)))"
        Task {
            var uploaded: [ReportAttachment] = []
            for pf in filesToUpload {
                if let att = await SupabaseApi.shared.uploadTaskReportFile(
                    taskId: taskId,
                    folderName: folderTitle,
                    fileName: pf.name,
                    mimeType: pf.mimeType,
                    fileData: pf.data
                ) {
                    uploaded.append(att)
                } else {
                    await MainActor.run {
                        uploadErrorMsg = "Không tải được tệp \"\(pf.name)\" lên Drive"
                    }
                }
            }
            var ok = false
            if filesToUpload.isEmpty || !uploaded.isEmpty || !txt.isEmpty {
                ok = (try? await SupabaseApi.shared.addReport(
                    taskId: taskId,
                    userId: uid,
                    reporterName: myName,
                    content: txt,
                    attachments: uploaded
                )) ?? false
            }
            await MainActor.run {
                if ok {
                    commentText = ""
                    pendingFiles = []
                }
                sendingComment = false
            }
            if ok { await reload() }
        }
    }

    private func reload() async {
        loading = true
        async let tasksReq = SupabaseApi.shared.getTasks()
        async let assignReq = SupabaseApi.shared.getAssignees(taskIds: [taskId])
        async let repReq = SupabaseApi.shared.getReports(taskId: taskId)
        async let empReq = SupabaseApi.shared.getAllEmployees()
        async let catReq = SupabaseApi.shared.getTaskCategories()

        let allTasks = (try? await tasksReq) ?? []
        let ass = (try? await assignReq) ?? []
        let reps = (try? await repReq) ?? []
        let emps = (try? await empReq) ?? []
        let cats = (try? await catReq) ?? []

        await MainActor.run {
            task = allTasks.first { $0.id == taskId }
            assignees = ass
            reports = reps
            employees = emps
            categories = cats
            loading = false
        }
    }

    private func detailBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .cornerRadius(12)
    }

    private func statusLabel(_ s: String) -> String {
        switch s {
        case "completed": return "Hoàn thành"
        case "in_progress": return "Đang thực hiện"
        case "pending_review": return "Chờ nghiệm thu"
        case "awaiting_acceptance": return "Chờ xác nhận"
        case "declined": return "Đã từ chối"
        default: return "Chờ xử lý"
        }
    }

    private func statusColor(_ s: String) -> Color {
        switch s {
        case "completed": return primaryGreen
        case "in_progress": return .blue
        case "pending_review": return Color(red: 0.90, green: 0.32, blue: 0.0)
        case "awaiting_acceptance": return .orange
        case "declined": return .red
        default: return .gray
        }
    }

    private func priorityLabel(_ p: String) -> String {
        switch p {
        case "urgent": return "Khẩn cấp"
        case "high": return "Cao"
        case "low": return "Thấp"
        default: return "Trung bình"
        }
    }

    private func priorityColor(_ p: String) -> Color {
        switch p {
        case "urgent": return .red
        case "high": return .orange
        case "low": return .gray
        default: return primaryGreen
        }
    }
}

private func resolveDriveThumbUrl(_ rawUrl: String) -> String {
    if let r = try? NSRegularExpression(pattern: "/file/d/([a-zA-Z0-9_-]+)", options: []),
       let m = r.firstMatch(in: rawUrl, options: [], range: NSRange(rawUrl.startIndex..<rawUrl.endIndex, in: rawUrl)),
       m.numberOfRanges > 1,
       let rng = Range(m.range(at: 1), in: rawUrl) {
        return "https://drive.google.com/thumbnail?id=\(rawUrl[rng])&sz=w1000"
    }
    if let r = try? NSRegularExpression(pattern: "[?&]id=([a-zA-Z0-9_-]+)", options: []),
       let m = r.firstMatch(in: rawUrl, options: [], range: NSRange(rawUrl.startIndex..<rawUrl.endIndex, in: rawUrl)),
       m.numberOfRanges > 1,
       let rng = Range(m.range(at: 1), in: rawUrl) {
        return "https://drive.google.com/thumbnail?id=\(rawUrl[rng])&sz=w1000"
    }
    return rawUrl
}

private func mimeTypeForExtension(_ ext: String) -> String {
    switch ext.lowercased() {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "webp": return "image/webp"
    case "gif": return "image/gif"
    case "pdf": return "application/pdf"
    case "doc": return "application/msword"
    case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    case "xls": return "application/vnd.ms-excel"
    case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    default: return "application/octet-stream"
    }
}

private struct ReportPhotoPicker: UIViewControllerRepresentable {
    @Environment(\.presentationMode) var presentationMode
    let onPicked: (Data?, String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: ReportPhotoPicker
        init(_ parent: ReportPhotoPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                let data = img.jpegData(compressionQuality: 0.85)
                let stamp = Int(Date().timeIntervalSince1970)
                parent.onPicked(data, "bao-cao-\(stamp).jpg")
            }
            parent.presentationMode.wrappedValue.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}
