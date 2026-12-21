import Foundation
import UserNotifications
import UIKit

extension Notification.Name {
    static let kbaPushReceived = Notification.Name("kbaPushReceived")
}

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private override init() {
        super.init()
    }

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            if let error = error {
                print("Notification permission error: \(error)")
            } else if granted {
                self.scheduleDailyAttendanceReminder()
            }
        }
    }

    func scheduleDailyAttendanceReminder() {
        let center = UNUserNotificationCenter.current()
        let oldIdentifier = "kba_daily_attendance_reminder"
        let weekdayIds = (2...7).map { "kba_daily_attendance_reminder_\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: [oldIdentifier] + weekdayIds)

        let content = UNMutableNotificationContent()
        content.title = "KBA - Nhắc chấm công"
        content.body = "Đã quá 8:05, bạn hãy mở app để chấm công ngay."
        content.sound = .default

        // Chỉ nhắc từ Thứ 2 (weekday = 2) đến Thứ 7 (weekday = 7), nghỉ Chủ nhật (weekday = 1)
        for weekday in 2...7 {
            var dateComponents = DateComponents()
            dateComponents.weekday = weekday
            dateComponents.hour = 8
            dateComponents.minute = 5
            dateComponents.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
            let request = UNNotificationRequest(
                identifier: "kba_daily_attendance_reminder_\(weekday)",
                content: content,
                trigger: trigger
            )

            center.add(request) { error in
                if let err = error {
                    print("Failed to schedule daily reminder (\(weekday)): \(err)")
                }
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        NotificationCenter.default.post(name: .kbaPushReceived, object: notification.request.content.userInfo)
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .badge, .list])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        NotificationCenter.default.post(name: .kbaPushReceived, object: response.notification.request.content.userInfo)
        completionHandler()
    }

    func triggerMessageNotification(title: String, body: String, conversationId: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = UNNotificationSound(named: UNNotificationSoundName("message_sound.mp3"))
        content.userInfo = ["conversationId": conversationId]

        let request = UNNotificationRequest(
            identifier: "msg_\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let err = error {
                print("Failed to add notification request: \(err)")
            }
        }

        SoundManager.shared.playMessageSound()
    }

    func triggerSystemNotification(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "Thông báo KBA" : title
        content.body = body.isEmpty ? "Bạn có thông báo mới" : body
        content.sound = UNNotificationSound(named: UNNotificationSoundName("message_sound.mp3"))
        content.userInfo = ["notifId": id]

        let request = UNNotificationRequest(
            identifier: "notif_\(id)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let err = error {
                print("Failed to add system notification: \(err)")
            }
        }

        SoundManager.shared.playMessageSound()
    }
}
