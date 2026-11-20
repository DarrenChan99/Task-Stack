import AppKit
import CosmoCore
import UserNotifications

/// Level 2: system banner with the mascot, title and time. Actions: Done, Snooze.
final class BannerNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    var onAction: (_ id: Int64, _ action: String) -> Void = { _, _ in }

    override init() {
        super.init()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: "nag",
            actions: [UNNotificationAction(identifier: "done", title: "Done"),
                      UNNotificationAction(identifier: "snooze", title: "Snooze")],
            intentIdentifiers: [])])
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if !granted { NSLog("Cosmo notifications not allowed: \(String(describing: error))") }
        }
    }

    func post(_ item: Item, now: Date) {
        guard let id = item.id else { return }
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = [item.dueAt.map { Fmt.due($0, now: now) }, item.estimateMin > 0 ? Fmt.estimate(item.estimateMin) : nil]
            .compactMap { $0 }.joined(separator: " · ")
        content.categoryIdentifier = "nag"
        content.sound = .default
        content.userInfo = ["id": id]
        if let url = MascotState.talk.pngFile(scale: 8),
           let attachment = try? UNNotificationAttachment(identifier: "mascot", url: copy(url), options: nil) {
            content.attachments = [attachment]
        }
        center.add(UNNotificationRequest(identifier: "item-\(id)", content: content, trigger: nil))
    }

    func clear(_ id: Int64) {
        center.removeDeliveredNotifications(withIdentifiers: ["item-\(id)"])
    }

    /// The system moves attachment files into its own store, so hand it a fresh copy each time.
    private func copy(_ url: URL) -> URL {
        let dst = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try? FileManager.default.copyItem(at: url, to: dst)
        return dst
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["id"] as? Int64 else { return }
        let action = response.actionIdentifier
        await MainActor.run { onAction(id, action) }
    }
}
