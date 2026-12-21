import SwiftUI

@main
struct KBAAttendanceApp: App {
    @StateObject private var store = SessionStore()
    @StateObject private var chatSync = ChatSyncService.shared

    init() {
        UINavigationBar.appearance().tintColor = UIColor(red: 0.07, green: 0.45, blue: 0.20, alpha: 1)
        NotificationManager.shared.setup()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(chatSync)
                .task {
                    store.load()
                    let s = store.session
                    await SupabaseApi.shared.setTokens(token: s.token, refresh: s.refreshToken)
                    await SupabaseApi.shared.setSavedCredentials(email: s.savedEmail, password: s.savedPassword)
                    await SupabaseApi.shared.setOnTokensRefreshed { [weak store] access, refresh in
                        await MainActor.run { store?.updateTokens(token: access, refresh: refresh) }
                    }
                    // Không tự động đăng xuất người dùng; chỉ đăng xuất khi người dùng tự bấm Đăng xuất
                    await SupabaseApi.shared.setOnAuthExpired { }
                    if let uid = s.userId, store.isLoggedIn {
                        ChatSyncService.shared.start(userId: uid)
                    }
                }
                .onChange(of: store.isLoggedIn) { loggedIn in
                    if loggedIn, let uid = store.session.userId {
                        ChatSyncService.shared.start(userId: uid)
                    } else {
                        ChatSyncService.shared.stop()
                    }
                }
                .tint(Color(red: 0.07, green: 0.45, blue: 0.20))
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: SessionStore
    var body: some View {
        Group {
            if store.isLoading {
                ProgressView()
            } else if store.isLoggedIn {
                HomeScreen()
            } else {
                LoginScreen()
            }
        }
    }
}
