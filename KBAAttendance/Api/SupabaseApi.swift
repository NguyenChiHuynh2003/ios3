import Foundation

enum SupabaseError: Error, LocalizedError {
    case authExpired
    case http(Int, String)
    case decode(String)
    var errorDescription: String? {
        switch self {
        case .authExpired: return "Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại"
        case .http(let c, let b): return "HTTP \(c): \(b.prefix(200))"
        case .decode(let m): return "Decode error: \(m)"
        }
    }
}

actor SupabaseApi {
    static let shared = SupabaseApi()

    private(set) var currentToken: String?
    private(set) var currentRefreshToken: String?
    private(set) var savedEmail: String?
    private(set) var savedPassword: String?
    var onTokensRefreshed: ((String, String?) async -> Void)?
    var onAuthExpired: (() async -> Void)?

    func setTokens(token: String?, refresh: String?) {
        self.currentToken = token
        self.currentRefreshToken = refresh
    }
    func setSavedCredentials(email: String?, password: String?) {
        self.savedEmail = email
        self.savedPassword = password
    }
    func setOnTokensRefreshed(_ cb: @escaping (String, String?) async -> Void) { self.onTokensRefreshed = cb }
    func setOnAuthExpired(_ cb: @escaping () async -> Void) { self.onAuthExpired = cb }

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 20
        return URLSession(configuration: c)
    }()

    private let decoder: JSONDecoder = { let d = JSONDecoder(); return d }()
    private let encoder: JSONEncoder = { let e = JSONEncoder(); return e }()

    private func headers(token: String?) -> [String: String] {
        [
            "apikey": Config.supabaseAnonKey,
            "Authorization": "Bearer \(token ?? Config.supabaseAnonKey)",
            "Content-Type": "application/json"
        ]
    }

    private func makeRequest(_ url: URL, method: String, token: String?, body: Data? = nil, prefer: String? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        for (k, v) in headers(token: token) { r.setValue(v, forHTTPHeaderField: k) }
        if let p = prefer { r.setValue(p, forHTTPHeaderField: "Prefer") }
        r.httpBody = body
        return r
    }

    private func refreshAccessToken() async -> String? {
        if let rt = currentRefreshToken, !rt.isEmpty {
            let url = URL(string: "\(Config.supabaseURL)/auth/v1/token?grant_type=refresh_token")!
            let body = try? JSONSerialization.data(withJSONObject: ["refresh_token": rt])
            let req = makeRequest(url, method: "POST", token: nil, body: body)
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let auth = try? decoder.decode(AuthResponse.self, from: data),
               let newAccess = auth.access_token {
                currentToken = newAccess
                if let nr = auth.refresh_token, !nr.isEmpty { currentRefreshToken = nr }
                await onTokensRefreshed?(newAccess, auth.refresh_token)
                return newAccess
            }
        }
        // Nếu refresh token hết hạn/xoay vòng, tự động đăng nhập lại bằng thông tin đã lưu
        if let em = savedEmail, !em.isEmpty, let pw = savedPassword, !pw.isEmpty,
           let reAuth = try? await signIn(email: em, password: pw),
           let reAccess = reAuth.access_token, !reAccess.isEmpty {
            currentToken = reAccess
            if let nr = reAuth.refresh_token, !nr.isEmpty { currentRefreshToken = nr }
            await onTokensRefreshed?(reAccess, reAuth.refresh_token)
            return reAccess
        }
        return nil
    }

    private func executeAuthed(makeReq: (String) -> URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let t = currentToken else { throw SupabaseError.authExpired }
        var (data, resp) = try await session.data(for: makeReq(t))
        var http = resp as! HTTPURLResponse
        if http.statusCode == 401 || http.statusCode == 403 {
            guard let nt = await refreshAccessToken() else {
                await onAuthExpired?()
                throw SupabaseError.authExpired
            }
            (data, resp) = try await session.data(for: makeReq(nt))
            http = resp as! HTTPURLResponse
            if http.statusCode == 401 || http.statusCode == 403 {
                await onAuthExpired?()
                throw SupabaseError.authExpired
            }
        }
        return (data, http)
    }

    // MARK: - Auth
    func signIn(email: String, password: String) async throws -> AuthResponse {
        let url = URL(string: "\(Config.supabaseURL)/auth/v1/token?grant_type=password")!
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let req = makeRequest(url, method: "POST", token: nil, body: body)
        let (data, _) = try await session.data(for: req)
        return try decoder.decode(AuthResponse.self, from: data)
    }

    func getMyEmployee(userId: String) async throws -> Employee? {
        let urlStr = "\(Config.supabaseURL)/rest/v1/employees?user_id=eq.\(userId)&select=id,full_name,employee_code,position,department,user_id,is_active&limit=1"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return nil }
        return (try? decoder.decode([Employee].self, from: data))?.first
    }

    func getTodayAttendance(employeeId: String, date: String) async throws -> AttendanceRecord? {
        let urlStr = "\(Config.supabaseURL)/rest/v1/attendance_records?employee_id=eq.\(employeeId)&work_date=eq.\(date)&select=*&limit=1"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return nil }
        return (try? decoder.decode([AttendanceRecord].self, from: data))?.first
    }

    func checkIn(record: AttendanceRecord) async throws {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/attendance_records")!
        let body = try encoder.encode(record)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        if !(200..<300).contains(http.statusCode) {
            throw SupabaseError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    func updateCheckOut(recordId: String, checkOut: String) async throws {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/attendance_records?id=eq.\(recordId)")!
        let body = try JSONSerialization.data(withJSONObject: ["check_out": checkOut])
        _ = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
    }

    func getLeaveRequests(employeeId: String) async throws -> [LeaveRequest] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/leave_requests?employee_id=eq.\(employeeId)&select=*&order=created_at.desc&limit=50"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([LeaveRequest].self, from: data)) ?? []
    }

    func getAttendanceMonth(employeeId: String, from: String, to: String) async throws -> [AttendanceRecord] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/attendance_records?employee_id=eq.\(employeeId)&work_date=gte.\(from)&work_date=lte.\(to)&select=*&order=work_date.desc"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([AttendanceRecord].self, from: data)) ?? []
    }

    // MARK: - Leave Requests
    func createLeaveRequest(payload: CreateLeavePayload) async throws {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/leave_requests")!
        let body = try encoder.encode(payload)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        guard (200..<300).contains(http.statusCode) else {
            let errStr = String(data: data, encoding: .utf8) ?? ""
            throw SupabaseError.http(http.statusCode, "Lỗi tạo đơn: \(errStr)")
        }
    }

    // MARK: - Chat APIs
    func getConversations() async throws -> [ChatConversation] {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_get_conversations")!
        let body = "{}".data(using: .utf8)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ChatConversation].self, from: data)) ?? []
    }

    func createDirect(otherUserId: String) async throws -> String? {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_create_direct")!
        let body = try JSONSerialization.data(withJSONObject: ["p_other": otherUserId])
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        guard (200..<300).contains(http.statusCode) else { return nil }
        if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\"\n\r ")) {
            return str.isEmpty ? nil : str
        }
        return nil
    }

    func createGroup(name: String, members: [String]) async throws -> String? {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_create_group")!
        let body = try JSONSerialization.data(withJSONObject: ["p_name": name, "p_members": members])
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        guard (200..<300).contains(http.statusCode) else { return nil }
        if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\"\n\r ")) {
            return str.isEmpty ? nil : str
        }
        return nil
    }

    func markAsRead(conversationId: String) async throws {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_mark_as_read")!
        let body = try JSONSerialization.data(withJSONObject: ["p_conversation_id": conversationId])
        _ = try? await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
    }

    func getUnreadCount() async throws -> Int {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_get_unread_count")!
        let body = "{}".data(using: .utf8)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        guard (200..<300).contains(http.statusCode) else { return 0 }
        let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Int(s) ?? 0
    }

    func getMessages(conversationId: String, limit: Int = 100) async throws -> [ChatMessage] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/chat_messages?conversation_id=eq.\(conversationId)&select=*&order=created_at.desc&limit=\(limit)"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        let msgs = (try? decoder.decode([ChatMessage].self, from: data)) ?? []
        return msgs.reversed()
    }

    func sendMessage(payload: ChatSendPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/chat_messages")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func getActiveUsers(excludeUserId: String?) async throws -> [ProfileLite] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/employees?is_active=eq.true&user_id=not.is.null&select=user_id,full_name&order=full_name.asc&limit=500"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var list: [ProfileLite] = []
        var seen = Set<String>()
        for obj in arr {
            guard let uid = obj["user_id"] as? String, !uid.isEmpty, uid != "null" else { continue }
            if let exc = excludeUserId, uid == exc { continue }
            if seen.contains(uid) { continue }
            seen.insert(uid)
            let name = obj["full_name"] as? String
            list.append(ProfileLite(id: uid, full_name: name))
        }
        return list
    }

    // MARK: - Equipment & Tools APIs
    func getEquipmentList(limit: Int = 1000) async throws -> [EquipmentItem] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/asset_master_data?select=id,asset_id,asset_name,asset_type,brand,unit,stock_quantity,allocated_quantity,warehouse_name,physical_status,current_status,serial_number,supplier,notes,created_at&order=asset_name.asc&limit=\(limit)"
        let url = URL(string: urlStr)!
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([EquipmentItem].self, from: data)) ?? []
    }

    // MARK: - User Permissions
    func getUserPermissions(userId: String) async throws -> UserPermissionsResult {
        let urlStr = "\(Config.supabaseURL)/rest/v1/user_permissions?user_id=eq.\(userId)&select=allowed_modules,can_edit_modules&limit=1"
        guard let url = URL(string: urlStr) else { return UserPermissionsResult() }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return UserPermissionsResult() }
        let list = (try? decoder.decode([UserPermissionsResult].self, from: data)) ?? []
        return list.first ?? UserPermissionsResult()
    }

    // MARK: - Warehouse APIs
    func getWarehouses() async throws -> [Warehouse] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/warehouses?select=id,name,description,is_active&order=name.asc"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([Warehouse].self, from: data)) ?? []
    }

    func getWarehouseStock(warehouseName: String? = nil) async throws -> [WarehouseStockItem] {
        var base = "\(Config.supabaseURL)/rest/v1/asset_warehouse_stock?select=id,warehouse_name,quantity,asset:asset_master_id(id,asset_id,asset_name,sku,unit,asset_type,brand,stock_quantity,notes)&order=warehouse_name.asc&limit=1000"
        if let wh = warehouseName, !wh.isEmpty, let encoded = wh.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            base += "&warehouse_name=eq.\(encoded)"
        }
        guard let url = URL(string: base) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([WarehouseStockItem].self, from: data)) ?? []
    }

    // MARK: - Tool Check APIs
    func getToolCheckItems() async throws -> [ToolCheckItem] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/tool_check_items?select=id,code,name,note,sort_order,created_at&order=sort_order.asc,name.asc"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ToolCheckItem].self, from: data)) ?? []
    }

    func getToolCheckEntries(from: String, to: String) async throws -> [ToolCheckEntry] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/tool_check_entries?check_date=gte.\(from)&check_date=lte.\(to)&select=*&limit=1000"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ToolCheckEntry].self, from: data)) ?? []
    }

    func upsertToolCheckEntry(_ entry: ToolCheckEntryUpsert) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/tool_check_entries")!
        let body = try encoder.encode(entry)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "resolution=merge-duplicates,return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func deleteToolCheckEntry(itemId: String, checkDate: String) async throws -> Bool {
        let urlStr = "\(Config.supabaseURL)/rest/v1/tool_check_entries?item_id=eq.\(itemId)&check_date=eq.\(checkDate)"
        guard let url = URL(string: urlStr) else { return false }
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "DELETE", token: t)
        }
        return (200..<300).contains(http.statusCode)
    }

    // MARK: - Project APIs
    func getAllProjects() async throws -> [Project] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/projects?select=id,name,description,location,status,start_date,end_date,budget,priority,project_kind,created_by,created_at,parent_id&order=name.asc&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        if (200..<300).contains(http.statusCode) {
            let list = (try? decoder.decode([Project].self, from: data)) ?? []
            if !list.isEmpty { return list }
        }
        return try await getSimpleProjects()
    }

    func getSimpleProjects() async throws -> [Project] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/projects?select=id,name,parent_id&order=name.asc&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([Project].self, from: data)) ?? []
    }

    func getMemberProjectIds(userId: String) async throws -> [String] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/team_members?user_id=eq.\(userId)&select=project_id&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { $0["project_id"] as? String }
    }

    func getProjectMembers(projectId: String) async throws -> [ProjectTeamMember] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/team_members?project_id=eq.\(projectId)&select=*&limit=200"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ProjectTeamMember].self, from: data)) ?? []
    }

    func getProjectTasks(projectId: String, projectName: String) async throws -> [HrTask] {
        let encodedName = projectName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? projectName
        let urlStr = "\(Config.supabaseURL)/rest/v1/hr_tasks?or=(project_id.eq.\(projectId),project_name.eq.\(encodedName))&select=*&order=created_at.desc&limit=100"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([HrTask].self, from: data)) ?? []
    }

    func getSubProjects(parentProjectId: String) async throws -> [Project] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/projects?parent_id=eq.\(parentProjectId)&select=id,name,description,location,status,start_date,end_date,budget,priority,project_kind,created_by,created_at,parent_id&order=created_at.asc"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([Project].self, from: data)) ?? []
    }

    func createSubProject(parentProjectId: String, name: String, description: String? = nil, userId: String? = nil) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/projects")!
        var dict: [String: Any] = [
            "parent_id": parentProjectId,
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "status": "planning"
        ]
        if let desc = description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["description"] = desc.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let u = userId, !u.isEmpty {
            dict["created_by"] = u
        }
        let body = try JSONSerialization.data(withJSONObject: dict)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        return (200..<300).contains(http.statusCode)
    }

    func getProjectItems(projectId: String) async throws -> [ProjectItem] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/project_items?project_id=eq.\(projectId)&select=id,project_id,item_name,description,status,completion_percentage,start_date,end_date,parent_id,stage,substage,sort_order,quantity,unit,unit_price,total_price,last_update_reason,created_at&order=sort_order.asc,created_at.asc&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ProjectItem].self, from: data)) ?? []
    }

    func getProjectById(projectId: String) async throws -> Project? {
        let urlStr = "\(Config.supabaseURL)/rest/v1/projects?id=eq.\(projectId)&select=*&limit=1"
        guard let url = URL(string: urlStr) else { return nil }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return nil }
        return (try? decoder.decode([Project].self, from: data))?.first
    }

    func createProject(payload: CreateProjectPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/projects")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func updateProject(projectId: String, payload: UpdateProjectPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/projects?id=eq.\(projectId)")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func addProjectMember(payload: CreateTeamMemberPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/team_members")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func updateProjectMemberRole(memberId: String, role: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/team_members?id=eq.\(memberId)")!
        let body = try JSONSerialization.data(withJSONObject: ["role": role])
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func removeProjectMember(memberId: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/team_members?id=eq.\(memberId)")!
        let (_, http) = try await executeAuthed { t in self.makeRequest(url, method: "DELETE", token: t) }
        return (200..<300).contains(http.statusCode)
    }

    func createProjectItem(payload: CreateProjectItemPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_items")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func updateProjectItem(itemId: String, payload: UpdateProjectItemPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_items?id=eq.\(itemId)")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func updateProjectItemProgress(itemId: String, progress: Int, statusOverride: String? = nil, reason: String = "Cập nhật tiến độ trên ứng dụng di động") async throws -> Bool {
        let (newStatus, newPct) = ProjectPipeline.normalizeProgress(status: statusOverride ?? "in_progress", pct: progress)
        let payload = UpdateProjectItemPayload(status: newStatus, completion_percentage: newPct, last_update_reason: reason)
        return try await updateProjectItem(itemId: itemId, payload: payload)
    }

    func deleteProjectItem(itemId: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_items?id=eq.\(itemId)")!
        let (_, http) = try await executeAuthed { t in self.makeRequest(url, method: "DELETE", token: t) }
        return (200..<300).contains(http.statusCode)
    }

    func getWorkGroups(projectId: String) async throws -> [ProjectWorkGroup] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/project_work_groups?project_id=eq.\(projectId)&select=*&order=sort_order.asc&limit=200"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ProjectWorkGroup].self, from: data)) ?? []
    }

    func createWorkGroup(payload: CreateWorkGroupPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_work_groups")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func getInventoryItems() async throws -> [InventoryItemRef] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/inventory_items?select=id,product_code,product_name,unit,stock_quantity&order=product_name.asc&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([InventoryItemRef].self, from: data)) ?? []
    }

    func getProjectMaterials(projectId: String) async throws -> [(ProjectMaterial, InventoryItemRef?)] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/project_materials?project_id=eq.\(projectId)&select=*&order=created_at.desc&limit=200"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        let mats = (try? decoder.decode([ProjectMaterial].self, from: data)) ?? []
        let invs = (try? await getInventoryItems()) ?? []
        let invMap = Dictionary(uniqueKeysWithValues: invs.map { ($0.id, $0) })
        return mats.map { ($0, invMap[$0.inventory_item_id]) }
    }

    func addProjectMaterial(payload: CreateProjectMaterialPayload) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_materials")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func deleteProjectMaterial(materialId: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/project_materials?id=eq.\(materialId)")!
        let (_, http) = try await executeAuthed { t in self.makeRequest(url, method: "DELETE", token: t) }
        return (200..<300).contains(http.statusCode)
    }

    func getProjectAssets(projectId: String) async throws -> [ProjectAssetAllocation] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/asset_allocations?project_id=eq.\(projectId)&select=id,quantity,allocation_date,purpose,status,allocated_to_name,recipient_name,recipient_status,allocation_code,asset_master_data(asset_id,asset_name,unit)&order=allocation_date.desc&limit=200"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([ProjectAssetAllocation].self, from: data)) ?? []
    }

    func getProjectSummaries(projectIds: [String]) async -> [String: ProjectSummaryStats] {
        guard !projectIds.isEmpty else { return [:] }
        struct ItemLight: Decodable { let id: String; let project_id: String; let parent_id: String?; let status: String?; let completion_percentage: Int? }
        struct TaskLight: Decodable { let id: String; let project_id: String?; let status: String?; let progress: Int? }
        struct MemLight: Decodable { let project_id: String }
        struct SubLight: Decodable { let id: String; let parent_id: String? }

        var allItems: [ItemLight] = []
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/project_items?select=id,project_id,parent_id,status,completion_percentage&limit=5000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode) {
            allItems = (try? decoder.decode([ItemLight].self, from: d)) ?? []
        }

        var allTasks: [TaskLight] = []
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?project_id=not.is.null&select=id,project_id,status,progress&limit=5000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode) {
            allTasks = (try? decoder.decode([TaskLight].self, from: d)) ?? []
        }

        var allMems: [MemLight] = []
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/team_members?select=project_id&limit=5000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode) {
            allMems = (try? decoder.decode([MemLight].self, from: d)) ?? []
        }

        var allSubs: [SubLight] = []
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/projects?parent_id=not.is.null&select=id,parent_id&limit=2000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode) {
            allSubs = (try? decoder.decode([SubLight].self, from: d)) ?? []
        }

        let subsByParent = Dictionary(grouping: allSubs.filter { !($0.parent_id ?? "").isEmpty }, by: { $0.parent_id! })
        let itemsByProj = Dictionary(grouping: allItems, by: { $0.project_id })
        let tasksByProj = Dictionary(grouping: allTasks.filter { $0.project_id != nil }, by: { $0.project_id! })
        let memsByProj = Dictionary(grouping: allMems, by: { $0.project_id })

        var result: [String: ProjectSummaryStats] = [:]
        for pid in projectIds {
            let subIds = (subsByParent[pid] ?? []).map { $0.id }
            let targetIds = [pid] + subIds
            let projItems = targetIds.flatMap { itemsByProj[$0] ?? [] }
            let parentItemIds = Set(projItems.compactMap { $0.parent_id })
            let leafItems = projItems.filter { !parentItemIds.contains($0.id) }
            let effectiveItems = leafItems.isEmpty ? projItems : leafItems
            let projTasks = targetIds.flatMap { tasksByProj[$0] ?? [] }

            var stats = ProjectSummaryStats(memberCount: memsByProj[pid]?.count ?? 0, subProjectCount: subIds.count)
            if !effectiveItems.isEmpty {
                let sum = effectiveItems.reduce(0) { acc, it in
                    let norm = ProjectPipeline.normalizeProgress(status: it.status ?? "pending", pct: it.completion_percentage ?? 0)
                    return acc + norm.1
                }
                stats.progress = min(100, max(0, sum / effectiveItems.count))
                stats.totalTasks = effectiveItems.count
                stats.completedTasks = effectiveItems.filter { $0.status == "completed" || ($0.completion_percentage ?? 0) >= 100 }.count
                stats.inProgressTasks = effectiveItems.filter { $0.status == "in_progress" || ((1...99).contains($0.completion_percentage ?? 0)) }.count
                stats.pendingTasks = max(0, stats.totalTasks - stats.completedTasks - stats.inProgressTasks)
            } else if !projTasks.isEmpty {
                let sum = projTasks.reduce(0) { $0 + min(100, max(0, $1.progress ?? 0)) }
                stats.progress = min(100, max(0, sum / projTasks.count))
                stats.totalTasks = projTasks.count
                stats.completedTasks = projTasks.filter { $0.status == "completed" || ($0.progress ?? 0) >= 100 }.count
                stats.inProgressTasks = projTasks.filter { $0.status == "in_progress" || ((1...99).contains($0.progress ?? 0)) }.count
                stats.pendingTasks = max(0, stats.totalTasks - stats.completedTasks - stats.inProgressTasks)
            }
            result[pid] = stats
        }
        return result
    }

    private func nullOrEmpty(_ s: String?) -> String { s ?? "__nil__" }

    func fetchIncompleteProjectWork(projectId: String) async -> [IncompleteWorkItem] {
        let subs = (try? await getSubProjects(parentProjectId: projectId)) ?? []
        let targetIds = ([projectId] + subs.map { $0.id }).joined(separator: ",")
        var result: [IncompleteWorkItem] = []

        for s in subs where s.status != "completed" {
            result.append(IncompleteWorkItem(id: "sub_\(s.id)", kind: "sub_project", title: s.name, projectId: s.id, projectName: s.name, isSubProjectWork: true, status: s.status ?? "planning", progress: 0))
        }
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/project_items?project_id=in.(\(targetIds))&select=id,project_id,item_name,status,completion_percentage&limit=1000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode),
           let items = try? decoder.decode([ProjectItem].self, from: d) {
            for it in items where it.status != "completed" && it.status != "cancelled" && it.completion_percentage < 100 {
                result.append(IncompleteWorkItem(id: "item_\(it.id)", kind: "project_item", title: it.item_name, projectId: it.project_id, projectName: nil, isSubProjectWork: it.project_id != projectId, status: it.status, progress: it.completion_percentage))
            }
        }
        if let u = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?project_id=in.(\(targetIds))&select=*&limit=1000"),
           let (d, h) = try? await executeAuthed(makeReq: { t in self.makeRequest(u, method: "GET", token: t) }),
           (200..<300).contains(h.statusCode),
           let tList = try? decoder.decode([HrTask].self, from: d) {
            for tk in tList where tk.status != "completed" && tk.status != "declined" {
                result.append(IncompleteWorkItem(id: "task_\(tk.id)", kind: "hr_task", title: tk.title, projectId: tk.project_id ?? projectId, projectName: tk.project_name, isSubProjectWork: (tk.project_id ?? projectId) != projectId, status: tk.status, progress: tk.progress))
            }
        }
        return result
    }

    func deleteProject(projectId: String) async throws -> Bool {
        // Try RPC delete_project first
        let rpcUrl = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/delete_project")!
        let rpcBody = try? JSONSerialization.data(withJSONObject: ["project_id_to_delete": projectId])
        if let (_, http) = try? await executeAuthed(makeReq: { t in
            self.makeRequest(rpcUrl, method: "POST", token: t, body: rpcBody)
        }), (200..<300).contains(http.statusCode) {
            return true
        }

        // Fallback: DELETE directly
        let deleteUrl = URL(string: "\(Config.supabaseURL)/rest/v1/projects?id=eq.\(projectId)")!
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(deleteUrl, method: "DELETE", token: t)
        }
        return (200..<300).contains(http.statusCode)
    }

    // MARK: - Task APIs
    func getTasks() async throws -> [HrTask] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/hr_tasks?select=*&order=created_at.desc&limit=300"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([HrTask].self, from: data)) ?? []
    }

    func getTaskCategories() async throws -> [TaskCategory] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/task_categories?select=*&order=sort_order.asc,name.asc&limit=100"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([TaskCategory].self, from: data)) ?? []
    }

    func getAssignees(taskIds: [String]) async throws -> [HrTaskAssignee] {
        guard !taskIds.isEmpty else { return [] }
        let joined = taskIds.joined(separator: ",")
        let urlStr = "\(Config.supabaseURL)/rest/v1/hr_task_assignees?task_id=in.(\(joined))&select=*&limit=1000"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([HrTaskAssignee].self, from: data)) ?? []
    }

    func getReports(taskId: String) async throws -> [HrTaskReport] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/hr_task_reports?task_id=eq.\(taskId)&select=*&order=created_at.asc&limit=200"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([HrTaskReport].self, from: data)) ?? []
    }

    func createTask(
        payload: CreateTaskPayload,
        ownerEmployeeIds: [String],
        collaboratorEmployeeIds: [String],
        employees: [Employee]
    ) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks")!
        let body = try encoder.encode(payload)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=representation")
        }
        guard (200..<300).contains(http.statusCode) else { return false }
        let createdTasks = (try? decoder.decode([HrTask].self, from: data)) ?? []
        guard let createdTaskId = createdTasks.first?.id else { return false }

        let empMap = Dictionary(uniqueKeysWithValues: employees.map { ($0.id, $0) })
        var assigneesToInsert: [CreateAssigneePayload] = []

        for oid in ownerEmployeeIds where !oid.isEmpty {
            let uid = empMap[oid]?.user_id
            assigneesToInsert.append(CreateAssigneePayload(task_id: createdTaskId, employee_id: oid, user_id: uid, role: "owner", acceptance_status: "pending"))
        }

        for cid in collaboratorEmployeeIds where !cid.isEmpty && !ownerEmployeeIds.contains(cid) {
            let uid = empMap[cid]?.user_id
            assigneesToInsert.append(CreateAssigneePayload(task_id: createdTaskId, employee_id: cid, user_id: uid, role: "collaborator", acceptance_status: "pending"))
        }

        if !assigneesToInsert.isEmpty {
            let aUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_assignees")!
            let aBody = try encoder.encode(assigneesToInsert)
            _ = try? await executeAuthed { t in
                self.makeRequest(aUrl, method: "POST", token: t, body: aBody, prefer: "return=minimal")
            }
        }

        return true
    }

    func createTask(
        payload: CreateTaskPayload,
        ownerEmployeeId: String?,
        collaboratorEmployeeIds: [String],
        employees: [Employee]
    ) async throws -> Bool {
        let owners = (ownerEmployeeId?.isEmpty == false) ? [ownerEmployeeId!] : []
        return try await createTask(payload: payload, ownerEmployeeIds: owners, collaboratorEmployeeIds: collaboratorEmployeeIds, employees: employees)
    }

    func updateTask(
        taskId: String,
        payload: UpdateTaskPayload,
        ownerEmployeeIds: [String],
        collaboratorEmployeeIds: [String],
        employees: [Employee]
    ) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        guard (200..<300).contains(http.statusCode) else { return false }

        let delUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_assignees?task_id=eq.\(taskId)")!
        _ = try? await executeAuthed { t in self.makeRequest(delUrl, method: "DELETE", token: t) }

        let empMap = Dictionary(uniqueKeysWithValues: employees.map { ($0.id, $0) })
        var assigneesToInsert: [CreateAssigneePayload] = []
        for oid in ownerEmployeeIds where !oid.isEmpty {
            assigneesToInsert.append(CreateAssigneePayload(task_id: taskId, employee_id: oid, user_id: empMap[oid]?.user_id, role: "owner", acceptance_status: "accepted"))
        }
        for cid in collaboratorEmployeeIds where !cid.isEmpty && !ownerEmployeeIds.contains(cid) {
            assigneesToInsert.append(CreateAssigneePayload(task_id: taskId, employee_id: cid, user_id: empMap[cid]?.user_id, role: "collaborator", acceptance_status: "accepted"))
        }
        if !assigneesToInsert.isEmpty {
            let aUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_assignees")!
            let aBody = try encoder.encode(assigneesToInsert)
            _ = try? await executeAuthed { t in
                self.makeRequest(aUrl, method: "POST", token: t, body: aBody, prefer: "return=minimal")
            }
        }
        return true
    }

    func deleteTask(taskId: String) async throws -> Bool {
        let aUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_assignees?task_id=eq.\(taskId)")!
        _ = try? await executeAuthed { t in self.makeRequest(aUrl, method: "DELETE", token: t) }
        let rUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_reports?task_id=eq.\(taskId)")!
        _ = try? await executeAuthed { t in self.makeRequest(rUrl, method: "DELETE", token: t) }
        let tUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let (_, http) = try await executeAuthed { t in self.makeRequest(tUrl, method: "DELETE", token: t) }
        return (200..<300).contains(http.statusCode)
    }

    func respondAcceptance(
        taskId: String,
        employeeId: String?,
        accepted: Bool,
        note: String? = nil
    ) async throws -> Bool {
        let isoFmt = ISO8601DateFormatter()
        let nowIso = isoFmt.string(from: Date())
        let statusVal = accepted ? "accepted" : "declined"
        let taskStatus = accepted ? "in_progress" : "declined"

        var taskUpdate: [String: Any] = [
            "acceptance_status": statusVal,
            "acceptance_responded_at": nowIso,
            "status": taskStatus
        ]
        if accepted { taskUpdate["progress"] = 10 }
        if let n = note { taskUpdate["acceptance_note"] = n }

        let taskUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let taskBody = try JSONSerialization.data(withJSONObject: taskUpdate)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(taskUrl, method: "PATCH", token: t, body: taskBody, prefer: "return=minimal")
        }
        let taskOk = (200..<300).contains(http.statusCode)

        if let empId = employeeId, !empId.isEmpty {
            let aUrl = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_assignees?task_id=eq.\(taskId)&employee_id=eq.\(empId)")!
            var aUpdate: [String: Any] = [
                "acceptance_status": statusVal,
                "acceptance_responded_at": nowIso
            ]
            if let n = note { aUpdate["acceptance_note"] = n }
            if let aBody = try? JSONSerialization.data(withJSONObject: aUpdate) {
                _ = try? await executeAuthed { t in
                    self.makeRequest(aUrl, method: "PATCH", token: t, body: aBody, prefer: "return=minimal")
                }
            }
        }

        return taskOk
    }

    func submitTaskForReview(taskId: String, note: String, actorId: String, actorName: String) async throws -> Bool {
        let nowIso = ISO8601DateFormatter().string(from: Date())
        let updateDict: [String: Any] = [
            "status": "pending_review",
            "progress": 100,
            "reported_progress": 100,
            "submitted_at": nowIso,
            "submitted_by": actorId,
            "review_status": "pending"
        ]
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let body = try JSONSerialization.data(withJSONObject: updateDict)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        let ok = (200..<300).contains(http.statusCode)
        if ok && !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = try? await addReport(taskId: taskId, userId: actorId, reporterName: actorName, content: "[Báo hoàn thành] \(note)")
        }
        return ok
    }

    func reviewTask(
        taskId: String,
        approve: Bool,
        score: Int? = nil,
        rating: String? = nil,
        note: String? = nil,
        reviewerId: String? = nil,
        reviewerName: String? = nil
    ) async throws -> Bool {
        let nowIso = ISO8601DateFormatter().string(from: Date())
        var dict: [String: Any] = [
            "reviewed_at": nowIso,
            "review_note": (note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? note! : NSNull(),
            "reviewed_by": reviewerId ?? NSNull()
        ]
        if let s = score { dict["review_score"] = max(0, min(100, s)) }
        if let r = rating { dict["review_rating"] = r }
        if approve {
            dict["status"] = "completed"
            dict["review_status"] = "approved"
            dict["progress"] = 100
        } else {
            dict["status"] = "in_progress"
            dict["review_status"] = "rework"
            dict["progress"] = 80
        }
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let body = try JSONSerialization.data(withJSONObject: dict)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        let ok = (200..<300).contains(http.statusCode)
        if ok, let rid = reviewerId, !rid.isEmpty {
            let noteText = (note?.isEmpty == false) ? " - \(note!)" : ""
            let reportContent = approve
                ? "[Nghiệm thu ĐẠT] Điểm: \(score ?? 100)% (\(rating ?? "pass"))\(noteText)"
                : "[Yêu cầu LÀM LẠI]\(noteText.isEmpty ? " - Yêu cầu chỉnh sửa lại nội dung" : noteText)"
            _ = try? await addReport(taskId: taskId, userId: rid, reporterName: reviewerName ?? "Người quản lý", content: reportContent)
        }
        return ok
    }

    func reopenTask(taskId: String) async throws -> Bool {
        let dict: [String: Any] = [
            "status": "in_progress",
            "progress": 80,
            "review_status": NSNull()
        ]
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let body = try JSONSerialization.data(withJSONObject: dict)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func updateTaskProgress(taskId: String, progress: Int) async throws -> Bool {
        let newStatus = progress >= 100 ? "pending_review" : "in_progress"
        let updateDict: [String: Any] = [
            "progress": progress,
            "status": newStatus
        ]
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_tasks?id=eq.\(taskId)")!
        let body = try JSONSerialization.data(withJSONObject: updateDict)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func getAllEmployees() async throws -> [Employee] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/employees?select=id,full_name,employee_code,position,department,user_id,is_active&order=full_name.asc&limit=1000"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([Employee].self, from: data)) ?? []
    }

    func uploadTaskReportFile(
        taskId: String,
        folderName: String,
        fileName: String,
        mimeType: String,
        fileData: Data
    ) async -> ReportAttachment? {
        guard !fileData.isEmpty, fileData.count <= 100 * 1024 * 1024 else { return nil }
        guard let fnUrl = URL(string: "\(Config.supabaseURL)/functions/v1/drive-storage") else { return nil }

        // 1. Lấy cấu hình Drive
        let cfgBody = "{\"action\":\"config\"}".data(using: .utf8)
        guard let (cfgData, cfgHttp) = try? await executeAuthed(makeReq: { t in
            self.makeRequest(fnUrl, method: "POST", token: t, body: cfgBody)
        }), (200..<300).contains(cfgHttp.statusCode),
              let cfgObj = try? JSONSerialization.jsonObject(with: cfgData) as? [String: Any] else {
            return nil
        }
        if let enabled = cfgObj["enabled"] as? Bool, !enabled { return nil }
        let folders = cfgObj["folders"] as? [String: Any]
        guard let parentFolderId = (folders?["tasks"] as? String) ?? (cfgObj["root_folder_id"] as? String),
              !parentFolderId.isEmpty else {
            return nil
        }

        // 2. Tạo hoặc lấy thư mục báo cáo trên Drive
        let folderDict: [String: Any] = [
            "action": "folder",
            "entityType": "task",
            "entityId": taskId,
            "folderPurpose": "work_attachments",
            "folderName": String((folderName.isEmpty ? "Bao cao nhiem vu" : folderName).prefix(80)),
            "parentFolderId": parentFolderId
        ]
        guard let folderBody = try? JSONSerialization.data(withJSONObject: folderDict),
              let (fData, fHttp) = try? await executeAuthed(makeReq: { t in
                  self.makeRequest(fnUrl, method: "POST", token: t, body: folderBody)
              }), (200..<300).contains(fHttp.statusCode),
              let fObj = try? JSONSerialization.jsonObject(with: fData) as? [String: Any],
              let folderId = fObj["folderId"] as? String, !folderId.isEmpty else {
            return nil
        }

        // 3. Upload multipart/form-data
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        appendField("fileName", fileName)
        appendField("folderId", folderId)
        let safeMime = mimeType.isEmpty ? "application/octet-stream" : mimeType
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(safeMime)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        guard let (upData, upHttp) = try? await executeAuthed(makeReq: { t in
            var req = URLRequest(url: fnUrl)
            req.httpMethod = "POST"
            req.setValue(Config.supabaseAnonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            return req
        }), (200..<300).contains(upHttp.statusCode),
              let upObj = try? JSONSerialization.jsonObject(with: upData) as? [String: Any],
              let fileUrl = (upObj["directDownloadUrl"] as? String) ?? (upObj["webViewLink"] as? String),
              !fileUrl.isEmpty else {
            return nil
        }

        let resName = (upObj["name"] as? String) ?? fileName
        let resMime = (upObj["mimeType"] as? String) ?? safeMime
        let resSize = (upObj["size"] as? NSNumber)?.int64Value ?? Int64(fileData.count)
        return ReportAttachment(name: resName, url: fileUrl, type: resMime, size: resSize)
    }

    func addReport(taskId: String, userId: String, reporterName: String, content: String, attachments: [ReportAttachment] = []) async throws -> Bool {
        let payload = CreateReportPayload(task_id: taskId, user_id: userId, reporter_name: reporterName, content: content, attachments: attachments)
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/hr_task_reports")!
        let body = try encoder.encode(payload)
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func getActiveEmployees() async throws -> [Employee] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/employees?is_active=eq.true&select=id,full_name,employee_code,position,department,user_id&order=full_name.asc&limit=500"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "GET", token: t)
        }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([Employee].self, from: data)) ?? []
    }

    // MARK: - Notifications & Unread Counts
    func getNotifications(userId: String, limit: Int = 100) async throws -> [AppNotification] {
        let urlStr = "\(Config.supabaseURL)/rest/v1/notifications?user_id=eq.\(userId)&select=id,user_id,type,title,message,reference_id,is_read,created_at&order=created_at.desc&limit=\(limit)"
        guard let url = URL(string: urlStr) else { return [] }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return [] }
        return (try? decoder.decode([AppNotification].self, from: data)) ?? []
    }

    func getUnreadNotificationCount(userId: String) async throws -> Int {
        let urlStr = "\(Config.supabaseURL)/rest/v1/notifications?user_id=eq.\(userId)&is_read=eq.false&select=id&limit=200"
        guard let url = URL(string: urlStr) else { return 0 }
        let (data, http) = try await executeAuthed { t in self.makeRequest(url, method: "GET", token: t) }
        guard (200..<300).contains(http.statusCode) else { return 0 }
        struct IdOnly: Decodable { let id: String }
        return ((try? decoder.decode([IdOnly].self, from: data)) ?? []).count
    }

    func markNotificationAsRead(id: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/notifications?id=eq.\(id)")!
        let body = try JSONSerialization.data(withJSONObject: ["is_read": true])
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func markAllNotificationsAsRead(userId: String) async throws -> Bool {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/notifications?user_id=eq.\(userId)&is_read=eq.false")!
        let body = try JSONSerialization.data(withJSONObject: ["is_read": true])
        let (_, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "PATCH", token: t, body: body, prefer: "return=minimal")
        }
        return (200..<300).contains(http.statusCode)
    }

    func registerPushToken(userId: String, fcmToken: String) async -> Bool {
        let cleanToken = fcmToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty, !cleanToken.isEmpty else { return false }
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/user_push_tokens?on_conflict=user_id,token")!
        let dict: [String: Any] = [
            "user_id": userId,
            "token": cleanToken,
            "platform": "ios"
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: dict),
              let (_, http) = try? await executeAuthed(makeReq: { t in
                  self.makeRequest(url, method: "POST", token: t, body: body, prefer: "resolution=merge-duplicates,return=minimal")
              }) else {
            return false
        }
        return (200..<300).contains(http.statusCode)
    }

    func getChatUnreadCount() async throws -> Int {
        let url = URL(string: "\(Config.supabaseURL)/rest/v1/rpc/chat_get_unread_count")!
        let body = "{}".data(using: .utf8)
        let (data, http) = try await executeAuthed { t in
            self.makeRequest(url, method: "POST", token: t, body: body)
        }
        guard (200..<300).contains(http.statusCode) else { return 0 }
        let s = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(s) ?? 0
    }

    func getSenderNames(userIds: [String]) async -> [String: String] {
        let cleanIds = Array(Set(userIds.filter { !$0.isEmpty }))
        guard !cleanIds.isEmpty else { return [:] }
        let idsParam = cleanIds.joined(separator: ",")
        let urlStr = "\(Config.supabaseURL)/rest/v1/profiles?id=in.(\(idsParam))&select=id,full_name&limit=500"
        guard let url = URL(string: urlStr),
              let (data, http) = try? await executeAuthed(makeReq: { t in self.makeRequest(url, method: "GET", token: t) }),
              (200..<300).contains(http.statusCode) else {
            return [:]
        }
        struct ProfileRow: Decodable { let id: String; let full_name: String? }
        let rows = (try? decoder.decode([ProfileRow].self, from: data)) ?? []
        var map: [String: String] = [:]
        for r in rows {
            if let n = r.full_name, !n.isEmpty {
                map[r.id] = n
            }
        }
        return map
    }

    private func queryFirstField(path: String, field: String) async -> String? {
        guard let url = URL(string: "\(Config.supabaseURL)/rest/v1/\(path)") else { return nil }
        guard let (data, http) = try? await executeAuthed(makeReq: { t in self.makeRequest(url, method: "GET", token: t) }),
              (200..<300).contains(http.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let val = arr.first?[field] as? String,
              !val.isEmpty else {
            return nil
        }
        return val
    }

    func resolveNotificationDestination(_ notif: AppNotification) async -> NotificationDestination? {
        let refId = notif.reference_id ?? ""
        let t = notif.safeType
        let msg = notif.safeMessage

        if t.hasPrefix("task_") || t == "hr_task" {
            if !refId.isEmpty {
                if let directTask = await queryFirstField(path: "hr_tasks?id=eq.\(refId)&select=id&limit=1", field: "id") {
                    return .taskDetail(directTask)
                }
                if let assigneeTask = await queryFirstField(path: "hr_task_assignees?id=eq.\(refId)&select=task_id&limit=1", field: "task_id") {
                    return .taskDetail(assigneeTask)
                }
            }
            if let extracted = firstUUIDMatch(in: msg, pattern: "(?:hr-tasks/|taskId=|tasks/)([0-9a-fA-F-]{36})") {
                return .taskDetail(extracted)
            }
            return .taskList
        }
        if t == "chat_mention" || t == "chat_message" {
            return .chatList
        }
        if t.hasPrefix("leave_request") {
            return .leave
        }
        if t.hasPrefix("project_") {
            if !refId.isEmpty {
                if let actPid = await queryFirstField(path: "project_item_activity?id=eq.\(refId)&select=project_id&limit=1", field: "project_id") {
                    return .projectDetail(actPid)
                }
                if let itemPid = await queryFirstField(path: "project_items?id=eq.\(refId)&select=project_id&limit=1", field: "project_id") {
                    return .projectDetail(itemPid)
                }
                if let taskPid = await queryFirstField(path: "hr_tasks?id=eq.\(refId)&select=project_id&limit=1", field: "project_id") {
                    return .projectDetail(taskPid)
                }
                if let directPid = await queryFirstField(path: "projects?id=eq.\(refId)&select=id&limit=1", field: "id") {
                    return .projectDetail(directPid)
                }
            }
            if let extracted = firstUUIDMatch(in: msg, pattern: "(?:projects/|projectId=)([0-9a-fA-F-]{36})") {
                return .projectDetail(extracted)
            }
            return .projectList
        }
        return nil
    }

    private func firstUUIDMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}


