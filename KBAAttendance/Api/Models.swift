import Foundation

struct AuthUser: Codable { let id: String; let email: String? }

struct AuthResponse: Codable {
    let access_token: String?
    let refresh_token: String?
    let expires_in: Int?
    let user: AuthUser?
    let error: String?
    let error_description: String?
    let msg: String?
}

struct Employee: Codable, Identifiable {
    let id: String
    let full_name: String
    let employee_code: String?
    let position: String?
    let department: String?
    let user_id: String?
    let is_active: Bool?
}

struct AttendanceRecord: Codable, Identifiable {
    var id: String?
    let employee_id: String
    let work_date: String
    var check_in: String?
    var check_out: String?
    var status: String = "present"
    var notes: String?
    var off_site: Bool? = false
}

struct LeaveRequest: Codable, Identifiable {
    let id: String
    let employee_id: String
    let leave_type: String
    let start_date: String
    let end_date: String
    let total_days: Double?
    let reason: String?
    let status: String
    let approved_at: String?
    let created_at: String?
}

struct CreateLeavePayload: Codable {
    let employee_id: String
    let leave_type: String
    let start_date: String
    let end_date: String
    let time_period: String?
    let start_time: String?
    let end_time: String?
    let shift_info: String?
    let reason: String?
    let notes: String?
    let approver_id: String?
    let notification_recipients: [String]?
    let status: String
}

// MARK: - Chat Models

struct ChatMember: Codable {
    let user_id: String
    let full_name: String?
    let last_read_at: String?
}

struct ChatLastMessage: Codable {
    let content: String?
    let attachment_name: String?
    let sender_id: String?
    let created_at: String?
}

struct ChatConversation: Codable, Identifiable {
    let id: String
    var is_group: Bool?
    var name: String?
    var last_message_at: String?
    var created_by: String?
    var members: [ChatMember]?
    var last_message: ChatLastMessage?
    var unread_count: Int?
    var display_name: String?

    // Custom decode to handle numeric unread_count whether Int or Double or 0
    enum CodingKeys: String, CodingKey {
        case id, is_group, name, last_message_at, created_by, members, last_message, unread_count, display_name
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        is_group = try container.decodeIfPresent(Bool.self, forKey: .is_group)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        last_message_at = try container.decodeIfPresent(String.self, forKey: .last_message_at)
        created_by = try container.decodeIfPresent(String.self, forKey: .created_by)
        members = try container.decodeIfPresent([ChatMember].self, forKey: .members)
        last_message = try container.decodeIfPresent(ChatLastMessage.self, forKey: .last_message)
        display_name = try container.decodeIfPresent(String.self, forKey: .display_name)
        
        if let count = try? container.decodeIfPresent(Int.self, forKey: .unread_count) {
            unread_count = count
        } else if let countDouble = try? container.decodeIfPresent(Double.self, forKey: .unread_count) {
            unread_count = Int(countDouble)
        } else {
            unread_count = 0
        }
    }

    func resolvedTitle(myUserId: String) -> String {
        if let d = display_name, !d.trimmingCharacters(in: .whitespaces).isEmpty {
            return d
        }
        if let n = name, !n.trimmingCharacters(in: .whitespaces).isEmpty {
            return n
        }
        if let other = members?.first(where: { $0.user_id != myUserId }), let fn = other.full_name, !fn.isEmpty {
            return fn
        }
        return "Chat"
    }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    let id: String
    let conversation_id: String
    let sender_id: String
    var content: String?
    var attachment_url: String?
    var attachment_name: String?
    var attachment_type: String?
    var created_at: String?
    var edited_at: String?
    var deleted_at: String?
}

struct ProfileLite: Codable, Identifiable {
    let id: String
    let full_name: String?
}

struct ChatSendPayload: Codable {
    let conversation_id: String
    let sender_id: String
    let content: String?
    var attachment_url: String? = nil
    var attachment_name: String? = nil
    var attachment_type: String? = nil
}

// MARK: - Equipment & Tools Models

struct EquipmentItem: Codable, Identifiable {
    let id: String
    let asset_id: String
    let asset_name: String
    var asset_type: String?
    var brand: String?
    var unit: String?
    var stock_quantity: Double?
    var allocated_quantity: Double?
    var warehouse_name: String?
    var physical_status: String?
    var current_status: String?
    var serial_number: String?
    var supplier: String?
    var notes: String?
    var created_at: String?

    enum CodingKeys: String, CodingKey {
        case id, asset_id, asset_name, asset_type, brand, unit
        case stock_quantity, allocated_quantity, warehouse_name
        case physical_status, current_status, serial_number, supplier, notes, created_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        asset_id = (try? container.decode(String.self, forKey: .asset_id)) ?? ""
        asset_name = (try? container.decode(String.self, forKey: .asset_name)) ?? ""
        asset_type = try? container.decodeIfPresent(String.self, forKey: .asset_type)
        brand = try? container.decodeIfPresent(String.self, forKey: .brand)
        unit = try? container.decodeIfPresent(String.self, forKey: .unit)
        warehouse_name = try? container.decodeIfPresent(String.self, forKey: .warehouse_name)
        physical_status = try? container.decodeIfPresent(String.self, forKey: .physical_status)
        current_status = try? container.decodeIfPresent(String.self, forKey: .current_status)
        serial_number = try? container.decodeIfPresent(String.self, forKey: .serial_number)
        supplier = try? container.decodeIfPresent(String.self, forKey: .supplier)
        notes = try? container.decodeIfPresent(String.self, forKey: .notes)
        created_at = try? container.decodeIfPresent(String.self, forKey: .created_at)

        if let sq = try? container.decodeIfPresent(Double.self, forKey: .stock_quantity) {
            stock_quantity = sq
        } else if let sqInt = try? container.decodeIfPresent(Int.self, forKey: .stock_quantity) {
            stock_quantity = Double(sqInt)
        } else {
            stock_quantity = 0
        }

        if let aq = try? container.decodeIfPresent(Double.self, forKey: .allocated_quantity) {
            allocated_quantity = aq
        } else if let aqInt = try? container.decodeIfPresent(Int.self, forKey: .allocated_quantity) {
            allocated_quantity = Double(aqInt)
        } else {
            allocated_quantity = 0
        }
    }
}


// MARK: - User Permissions

struct UserPermissionsResult: Codable {
    var allowed_modules: [String] = []
    var can_edit_modules: [String] = []
}

// MARK: - Warehouse Models

struct Warehouse: Codable, Identifiable {
    let id: String
    let name: String
    var description: String?
    var is_active: Bool? = true
}

struct AssetMasterInfo: Codable, Identifiable {
    var id: String?
    var asset_id: String?
    var sku: String?
    var asset_name: String?
    var unit: String?
    var asset_type: String?
    var brand: String?
    var stock_quantity: Double?
    var notes: String?
}

struct WarehouseStockItem: Codable, Identifiable {
    let id: String
    let warehouse_name: String
    var quantity: Double = 0.0
    var asset: AssetMasterInfo?

    enum CodingKeys: String, CodingKey {
        case id, warehouse_name, quantity, asset
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        warehouse_name = try container.decode(String.self, forKey: .warehouse_name)
        asset = try? container.decodeIfPresent(AssetMasterInfo.self, forKey: .asset)
        if let q = try? container.decodeIfPresent(Double.self, forKey: .quantity) {
            quantity = q
        } else if let qInt = try? container.decodeIfPresent(Int.self, forKey: .quantity) {
            quantity = Double(qInt)
        } else {
            quantity = 0.0
        }
    }
}

// MARK: - Tool Check Models

struct ToolCheckItem: Codable, Identifiable {
    let id: String
    var code: String?
    let name: String
    var note: String?
    var sort_order: Int? = 0
    var created_at: String?
}

struct ToolCheckEntry: Codable, Identifiable {
    var id: String?
    let item_id: String
    let check_date: String
    var in_warehouse: Bool = false
    var project_name: String?
    var note: String?
    var inspector: String?
}

struct ToolCheckEntryUpsert: Codable {
    let item_id: String
    let check_date: String
    let in_warehouse: Bool
    var project_name: String?
    var note: String?
    var inspector: String?
}

// MARK: - Project Models

struct Project: Codable, Identifiable {
    let id: String
    var name: String
    var description: String?
    var location: String?
    var status: String?
    var start_date: String?
    var end_date: String?
    var budget: String?
    var priority: String?
    var project_kind: String?
    var created_by: String?
    var created_at: String?
    var parent_id: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description, location, status, start_date, end_date
        case budget, priority, project_kind, created_by, created_at, parent_id
    }

    init(id: String, name: String, description: String? = nil, location: String? = nil, status: String? = nil, start_date: String? = nil, end_date: String? = nil, budget: String? = nil, priority: String? = nil, project_kind: String? = nil, created_by: String? = nil, created_at: String? = nil, parent_id: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.location = location
        self.status = status
        self.start_date = start_date
        self.end_date = end_date
        self.budget = budget
        self.priority = priority
        self.project_kind = project_kind
        self.created_by = created_by
        self.created_at = created_at
        self.parent_id = parent_id
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        location = try? container.decodeIfPresent(String.self, forKey: .location)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        start_date = try? container.decodeIfPresent(String.self, forKey: .start_date)
        end_date = try? container.decodeIfPresent(String.self, forKey: .end_date)
        priority = try? container.decodeIfPresent(String.self, forKey: .priority)
        project_kind = try? container.decodeIfPresent(String.self, forKey: .project_kind)
        created_by = try? container.decodeIfPresent(String.self, forKey: .created_by)
        created_at = try? container.decodeIfPresent(String.self, forKey: .created_at)
        parent_id = try? container.decodeIfPresent(String.self, forKey: .parent_id)

        if let bStr = try? container.decodeIfPresent(String.self, forKey: .budget) {
            budget = bStr
        } else if let bDouble = try? container.decodeIfPresent(Double.self, forKey: .budget) {
            budget = String(bDouble)
        } else if let bInt = try? container.decodeIfPresent(Int.self, forKey: .budget) {
            budget = String(bInt)
        } else {
            budget = nil
        }
    }
}

struct ProjectTeamMember: Codable, Identifiable {
    var id: String?
    let project_id: String
    var user_id: String?
    var role: String?
    var manual_name: String?
    var position: String?
    var department: String?
    var joined_at: String?
}

struct ProjectItem: Codable, Identifiable {
    let id: String
    let project_id: String
    var item_name: String
    var description: String?
    var status: String = "pending"
    var completion_percentage: Int = 0
    var start_date: String?
    var end_date: String?
    var parent_id: String?
    var stage: String = "info"
    var substage: String?
    var sort_order: Int = 0
    var quantity: Double = 1.0
    var unit: String = "hạng mục"
    var unit_price: Double = 0.0
    var total_price: Double = 0.0
    var last_update_reason: String?
    var created_at: String?

    var name: String { item_name }

    enum CodingKeys: String, CodingKey {
        case id, project_id, item_name, description, status, completion_percentage
        case start_date, end_date, parent_id, stage, substage, sort_order
        case quantity, unit, unit_price, total_price, last_update_reason, created_at
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        project_id = (try? c.decode(String.self, forKey: .project_id)) ?? ""
        item_name = (try? c.decode(String.self, forKey: .item_name)) ?? ""
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "pending"
        if let pInt = try? c.decodeIfPresent(Int.self, forKey: .completion_percentage) {
            completion_percentage = pInt
        } else if let pD = try? c.decodeIfPresent(Double.self, forKey: .completion_percentage) {
            completion_percentage = Int(pD)
        } else {
            completion_percentage = 0
        }
        start_date = try? c.decodeIfPresent(String.self, forKey: .start_date)
        end_date = try? c.decodeIfPresent(String.self, forKey: .end_date)
        parent_id = try? c.decodeIfPresent(String.self, forKey: .parent_id)
        stage = (try? c.decodeIfPresent(String.self, forKey: .stage)) ?? "info"
        substage = try? c.decodeIfPresent(String.self, forKey: .substage)
        sort_order = (try? c.decodeIfPresent(Int.self, forKey: .sort_order)) ?? 0
        quantity = (try? c.decodeIfPresent(Double.self, forKey: .quantity)) ?? 1.0
        unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? "hạng mục"
        unit_price = (try? c.decodeIfPresent(Double.self, forKey: .unit_price)) ?? 0.0
        total_price = (try? c.decodeIfPresent(Double.self, forKey: .total_price)) ?? 0.0
        last_update_reason = try? c.decodeIfPresent(String.self, forKey: .last_update_reason)
        created_at = try? c.decodeIfPresent(String.self, forKey: .created_at)
    }
}

struct ProjectWorkGroup: Codable, Identifiable {
    var id: String?
    let project_id: String
    let stage: String
    let key: String
    let name: String
    var sort_order: Int = 0
}

struct CreateWorkGroupPayload: Codable {
    let project_id: String
    let stage: String
    let key: String
    let name: String
    var sort_order: Int = 0
}

struct InventoryItemRef: Codable, Identifiable {
    let id: String
    var product_code: String?
    let product_name: String
    var unit: String?
    var stock_quantity: Double?
}

struct ProjectMaterial: Codable, Identifiable {
    let id: String
    let project_id: String
    let inventory_item_id: String
    var quantity_needed: Double = 0.0
    var quantity_issued: Double = 0.0
    var status: String = "pending"
    var notes: String?
    var created_at: String?
}

struct CreateProjectMaterialPayload: Codable {
    let project_id: String
    let inventory_item_id: String
    let quantity_needed: Double
    var quantity_issued: Double = 0.0
    var status: String = "pending"
    var notes: String?
    var created_by: String?
}

struct AssetMasterRef: Codable {
    var asset_id: String?
    let asset_name: String
    var unit: String?
}

struct ProjectAssetAllocation: Codable, Identifiable {
    let id: String
    var quantity: Double?
    var allocation_date: String?
    var purpose: String?
    var status: String?
    var allocated_to_name: String?
    var recipient_name: String?
    var recipient_status: String?
    var allocation_code: String?
    var asset_master_data: AssetMasterRef?
}

struct CreateProjectPayload: Codable {
    let name: String
    var description: String?
    var location: String?
    var status: String = "planning"
    var priority: String = "medium"
    var start_date: String?
    var end_date: String?
    var budget: Double?
    var created_by: String?
    var project_kind: String = "management"
    var parent_id: String?
}

struct UpdateProjectPayload: Codable {
    var name: String?
    var description: String?
    var location: String?
    var status: String?
    var priority: String?
    var start_date: String?
    var end_date: String?
    var budget: Double?
    var completed_at: String?
    var project_kind: String?
}

struct CreateProjectItemPayload: Codable {
    let project_id: String
    let item_name: String
    var description: String?
    var status: String = "pending"
    var completion_percentage: Int = 0
    var start_date: String?
    var end_date: String?
    var parent_id: String?
    var stage: String = "info"
    var substage: String?
    var sort_order: Int = 0
    var created_by: String?
}

struct UpdateProjectItemPayload: Codable {
    var item_name: String?
    var description: String?
    var status: String?
    var completion_percentage: Int?
    var start_date: String?
    var end_date: String?
    var stage: String?
    var substage: String?
    var last_update_reason: String?
}

struct CreateTeamMemberPayload: Codable {
    let project_id: String
    var user_id: String?
    var manual_name: String?
    let role: String
    var position: String?
    var department: String?
}

struct ProjectSummaryStats {
    var progress: Int = 0
    var totalTasks: Int = 0
    var completedTasks: Int = 0
    var inProgressTasks: Int = 0
    var pendingTasks: Int = 0
    var memberCount: Int = 0
    var subProjectCount: Int = 0
}

struct IncompleteWorkItem: Identifiable {
    let id: String
    let kind: String // "sub_project", "project_item", "hr_task"
    let title: String
    let projectId: String
    let projectName: String?
    let isSubProjectWork: Bool
    var subProjectCompleted: Bool = false
    let status: String
    let progress: Int
}

struct PipelineSubstage: Identifiable {
    var id: String { key }
    let key: String
    let label: String
    let description: String
    let unit: String
}

struct PipelineStage: Identifiable {
    var id: String { key }
    let key: String
    let stepNumber: Int
    let label: String
    let short: String
    let substages: [PipelineSubstage]
}

struct WorkGroupTemplate: Identifiable {
    var id: String { key }
    let key: String
    let label: String
}

enum ProjectPipeline {
    static let defaultContractorBranch = "main_contractor"

    private static let contractorBranches: [WorkGroupTemplate] = [
        WorkGroupTemplate(key: "main_contractor", label: "Nhà thầu chính"),
        WorkGroupTemplate(key: "subcontractor", label: "Nhà thầu phụ"),
        WorkGroupTemplate(key: "supplier", label: "Nhà cung cấp")
    ]

    private static let paymentBranches: [WorkGroupTemplate] = contractorBranches + [
        WorkGroupTemplate(key: "business_expense", label: "Công tác phí")
    ]

    private static let branchedStageKeys: Set<String> = ["contract", "acceptance", "payment", "settlement"]

    static func defaultWorkGroups(stageKey: String) -> [WorkGroupTemplate] {
        if stageKey == "payment" || stageKey == "settlement" { return paymentBranches }
        if branchedStageKeys.contains(stageKey) { return contractorBranches }
        return [WorkGroupTemplate(key: defaultContractorBranch, label: "Chung")]
    }

    static func parseSubstage(_ value: String?) -> (String, String) {
        let raw = value ?? ""
        guard let range = raw.range(of: "::", options: .backwards) else {
            return (raw, defaultContractorBranch)
        }
        let sub = String(raw[..<range.lowerBound])
        let br = String(raw[range.upperBound...])
        return (sub, br.isEmpty ? defaultContractorBranch : br)
    }

    static func encodeSubstage(_ substage: String, branch: String = defaultContractorBranch) -> String {
        if !branch.isEmpty && branch != defaultContractorBranch {
            return "\(substage)::\(branch)"
        }
        return substage
    }

    static func substageLabel(stageKey: String, rawSubstage: String?) -> String {
        let (subKey, _) = parseSubstage(rawSubstage)
        return stages.first(where: { $0.key == stageKey })?
            .substages.first(where: { $0.key == subKey })?.label
            ?? (subKey.isEmpty ? "Khác" : subKey)
    }

    static func branchLabel(stageKey: String, rawSubstage: String?, customGroups: [ProjectWorkGroup] = []) -> String {
        let (_, branch) = parseSubstage(rawSubstage)
        return customGroups.first(where: { $0.stage == stageKey && $0.key == branch })?.name
            ?? defaultWorkGroups(stageKey: stageKey).first(where: { $0.key == branch })?.label
            ?? "Nhóm khác"
    }

    static func normalizeProgress(status: String, pct: Int) -> (String, Int) {
        if status == "cancelled" { return ("cancelled", 0) }
        if status == "completed" || pct >= 100 { return ("completed", 100) }
        if pct > 0 || status == "in_progress" {
            let snapped = max(25, min(75, ((pct + 12) / 25) * 25))
            return ("in_progress", snapped)
        }
        return ("pending", 0)
    }

    static let stages: [PipelineStage] = [
        PipelineStage(key: "info", stepNumber: 1, label: "Thông tin dự án / công trình", short: "Thông tin", substages: [
            PipelineSubstage(key: "info_general", label: "Thông tin chung", description: "Xác lập thông tin chủ đầu tư, địa điểm, quy mô, thời gian dự kiến.", unit: "hồ sơ"),
            PipelineSubstage(key: "info_survey", label: "Khảo sát hiện trạng", description: "Khảo sát mặt bằng, mái, tủ điện, thông số điện; lập biên bản khảo sát.", unit: "lần")
        ]),
        PipelineStage(key: "quote", stepNumber: 2, label: "Báo giá dự án / công trình", short: "Báo giá", substages: [
            PipelineSubstage(key: "quote_system", label: "Báo giá hệ thống", description: "Báo giá hệ thống điện mặt trời.", unit: "bộ"),
            PipelineSubstage(key: "quote_materials", label: "Báo giá vật tư", description: "Báo giá vật tư - thiết bị theo danh mục đề xuất.", unit: "bộ")
        ]),
        PipelineStage(key: "contract", stepNumber: 3, label: "Hợp đồng", short: "Hợp đồng", substages: [
            PipelineSubstage(key: "contract_owner", label: "Hợp đồng chủ đầu tư", description: "Hợp đồng kinh tế với chủ đầu tư.", unit: "hợp đồng"),
            PipelineSubstage(key: "contract_supplier", label: "Hợp đồng nhà cung cấp", description: "Hợp đồng mua sắm vật tư - thiết bị.", unit: "hợp đồng"),
            PipelineSubstage(key: "contract_subcontractor", label: "Hợp đồng nhà thầu phụ", description: "Hợp đồng giao khoán thi công.", unit: "hợp đồng")
        ]),
        PipelineStage(key: "construction", stepNumber: 4, label: "Triển khai", short: "Triển khai", substages: [
            PipelineSubstage(key: "construction_schedule", label: "Tiến độ thi công", description: "Lập và theo dõi tiến độ thi công.", unit: "hạng mục"),
            PipelineSubstage(key: "construction_method", label: "Biện pháp thi công", description: "Biện pháp thi công, bản vẽ triển khai.", unit: "bộ"),
            PipelineSubstage(key: "construction_material_request", label: "Đề xuất vật tư", description: "Lập danh mục vật tư - thiết bị theo thiết kế.", unit: "bộ"),
            PipelineSubstage(key: "construction_purchase", label: "Mua sắm vật tư", description: "Đặt hàng, theo dõi giao nhận vật tư.", unit: "đơn"),
            PipelineSubstage(key: "construction_team", label: "Đội thi công (quản lý)", description: "Phân công đội thi công, chỉ huy trưởng.", unit: "đội"),
            PipelineSubstage(key: "construction_tools", label: "Công cụ dụng cụ (CCDC)", description: "Phân bổ CCDC từ tài sản master.", unit: "bộ"),
            PipelineSubstage(key: "construction_safety", label: "Hồ sơ an toàn", description: "Hồ sơ an toàn lao động công trường.", unit: "hồ sơ")
        ]),
        PipelineStage(key: "acceptance", stepNumber: 5, label: "Nghiệm thu", short: "Nghiệm thu", substages: [
            PipelineSubstage(key: "acceptance_phase1", label: "Nghiệm thu giai đoạn 1", description: "Nghiệm thu khối lượng giai đoạn 1.", unit: "lần"),
            PipelineSubstage(key: "acceptance_phase2", label: "Nghiệm thu giai đoạn 2", description: "Nghiệm thu hoàn thành, chạy thử, bàn giao.", unit: "lần")
        ]),
        PipelineStage(key: "payment", stepNumber: 6, label: "Thanh toán", short: "Thanh toán", substages: [
            PipelineSubstage(key: "payment_supplier", label: "Thanh toán nhà cung cấp vật tư", description: "Thanh toán đơn mua vật tư - thiết bị.", unit: "đợt"),
            PipelineSubstage(key: "payment_subcontractor", label: "Thanh toán nhà thầu phụ", description: "Thanh toán khối lượng thi công nhà thầu phụ.", unit: "đợt")
        ]),
        PipelineStage(key: "settlement", stepNumber: 7, label: "Quyết toán", short: "Quyết toán", substages: [
            PipelineSubstage(key: "settlement_final", label: "Quyết toán dự án", description: "Tổng hợp khối lượng, chi phí và giá trị quyết toán.", unit: "hồ sơ")
        ]),
        PipelineStage(key: "completion", stepNumber: 8, label: "Hoàn tất dự án / công trình", short: "Hoàn tất", substages: [
            PipelineSubstage(key: "completion_handover", label: "Bàn giao & bảo hành", description: "Bàn giao hồ sơ hoàn công, hướng dẫn vận hành, bảo hành.", unit: "hồ sơ")
        ])
    ]
}

// MARK: - Task Models

struct HrTask: Codable, Identifiable {
    let id: String
    var title: String
    var description: String?
    var category: String?
    var category_id: String?
    var assigned_to: String?
    var progress: Int = 0
    var status: String = "pending"
    var priority: String = "medium"
    var created_date: String?
    var start_date: String?
    var due_date: String?
    var notes: String?
    let created_by: String
    var created_at: String?
    var updated_at: String?
    var project_name: String?
    var project_id: String?
    var project_item_id: String?
    var acceptance_status: String?
    var acceptance_note: String?
    var acceptance_responded_at: String?
    var submitted_at: String?
    var submitted_by: String?
    var review_status: String?
    var review_score: Int?
    var review_rating: String?
    var review_note: String?
    var reviewed_by: String?
    var reviewed_at: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, category, category_id, assigned_to, progress, status, priority
        case created_date, start_date, due_date, notes, created_by, created_at, updated_at
        case project_name, project_id, project_item_id, acceptance_status, acceptance_note, acceptance_responded_at
        case submitted_at, submitted_by, review_status, review_score, review_rating, review_note, reviewed_by, reviewed_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = (try? container.decode(String.self, forKey: .title)) ?? ""
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        category = try? container.decodeIfPresent(String.self, forKey: .category)
        category_id = try? container.decodeIfPresent(String.self, forKey: .category_id)
        assigned_to = try? container.decodeIfPresent(String.self, forKey: .assigned_to)
        status = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? "pending"
        priority = (try? container.decodeIfPresent(String.self, forKey: .priority)) ?? "medium"
        created_date = try? container.decodeIfPresent(String.self, forKey: .created_date)
        start_date = try? container.decodeIfPresent(String.self, forKey: .start_date)
        due_date = try? container.decodeIfPresent(String.self, forKey: .due_date)
        notes = try? container.decodeIfPresent(String.self, forKey: .notes)
        created_by = (try? container.decode(String.self, forKey: .created_by)) ?? ""
        created_at = try? container.decodeIfPresent(String.self, forKey: .created_at)
        updated_at = try? container.decodeIfPresent(String.self, forKey: .updated_at)
        project_name = try? container.decodeIfPresent(String.self, forKey: .project_name)
        project_id = try? container.decodeIfPresent(String.self, forKey: .project_id)
        project_item_id = try? container.decodeIfPresent(String.self, forKey: .project_item_id)
        acceptance_status = try? container.decodeIfPresent(String.self, forKey: .acceptance_status)
        acceptance_note = try? container.decodeIfPresent(String.self, forKey: .acceptance_note)
        acceptance_responded_at = try? container.decodeIfPresent(String.self, forKey: .acceptance_responded_at)
        submitted_at = try? container.decodeIfPresent(String.self, forKey: .submitted_at)
        submitted_by = try? container.decodeIfPresent(String.self, forKey: .submitted_by)
        review_status = try? container.decodeIfPresent(String.self, forKey: .review_status)
        review_score = try? container.decodeIfPresent(Int.self, forKey: .review_score)
        review_rating = try? container.decodeIfPresent(String.self, forKey: .review_rating)
        review_note = try? container.decodeIfPresent(String.self, forKey: .review_note)
        reviewed_by = try? container.decodeIfPresent(String.self, forKey: .reviewed_by)
        reviewed_at = try? container.decodeIfPresent(String.self, forKey: .reviewed_at)

        if let pInt = try? container.decodeIfPresent(Int.self, forKey: .progress) {
            progress = pInt
        } else if let pDouble = try? container.decodeIfPresent(Double.self, forKey: .progress) {
            progress = Int(pDouble)
        } else {
            progress = 0
        }
    }
}

struct TaskCategory: Codable, Identifiable {
    let id: String
    let name: String
    var code: String?
    var sort_order: Int?
}

struct HrTaskAssignee: Codable, Identifiable {
    var id: String?
    let task_id: String
    var employee_id: String?
    var user_id: String?
    var role: String // "owner" or "collaborator"
    var acceptance_status: String?
    var acceptance_note: String?
    var acceptance_responded_at: String?
}

struct ReportAttachment: Codable, Identifiable, Hashable {
    var id: String { url.isEmpty ? UUID().uuidString : url }
    let name: String
    let url: String
    var type: String?
    var size: Int64?
}

struct HrTaskReport: Codable, Identifiable {
    var id: String?
    let task_id: String
    let user_id: String
    var reporter_name: String?
    let content: String
    var attachments: [ReportAttachment]?
    var created_at: String?
}

struct TaskRecurrence: Codable {
    var freq: String = "weekly" // "daily", "weekly", "monthly"
    var weekday: Int = 1 // 1: Monday, 2: Tuesday ...
}

struct CreateTaskPayload: Codable {
    let title: String
    var description: String?
    var project_id: String?
    var project_name: String?
    var project_item_id: String?
    var category_id: String?
    var priority: String = "medium"
    var start_date: String?
    var due_date: String?
    var assigned_to: String?
    let created_by: String
    var status: String = "awaiting_acceptance"
    var progress: Int = 0
    let created_date: String
    var recurrence: TaskRecurrence?
    var notes: String?
}

struct UpdateTaskPayload: Codable {
    var title: String?
    var description: String?
    var project_id: String?
    var project_name: String?
    var project_item_id: String?
    var category_id: String?
    var priority: String?
    var start_date: String?
    var due_date: String?
    var notes: String?
    var status: String?
    var progress: Int?
}

struct CreateAssigneePayload: Codable {
    let task_id: String
    var employee_id: String?
    var user_id: String?
    let role: String // "owner" or "collaborator"
    var acceptance_status: String?
}

struct CreateReportPayload: Codable {
    let task_id: String
    let user_id: String
    var reporter_name: String?
    let content: String
    var attachments: [ReportAttachment] = []
}

// MARK: - Notifications
struct AppNotification: Codable, Identifiable {
    let id: String
    var user_id: String?
    var type: String?
    var title: String?
    var message: String?
    var reference_id: String?
    var is_read: Bool?
    var created_at: String?

    var safeType: String { type ?? "info" }
    var safeTitle: String {
        let t = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Thông báo" : t
    }
    var safeMessage: String { message ?? "" }
    var isRead: Bool { is_read ?? false }
}

struct NotificationCardFormat {
    let projectName: String?
    let title: String
    let lines: [String]
    let timeLabel: String
    let iconEmoji: String
    let hasLink: Bool
}

enum NotificationDestination: Identifiable, Hashable {
    case taskDetail(String)
    case taskList
    case projectDetail(String)
    case projectList
    case chatList
    case leave

    var id: String {
        switch self {
        case .taskDetail(let id): return "task_\(id)"
        case .taskList: return "task_list"
        case .projectDetail(let id): return "project_\(id)"
        case .projectList: return "project_list"
        case .chatList: return "chat_list"
        case .leave: return "leave"
        }
    }
}
