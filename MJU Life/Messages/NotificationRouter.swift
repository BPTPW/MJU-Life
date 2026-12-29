import UserNotifications

final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    private let navigation: CampusNavigation

    init(navigation: CampusNavigation) {
        self.navigation = navigation
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.notification.request.content.userInfo["inbox"] != nil else { return }
        await openInbox()
    }

    @MainActor private func openInbox() {
        navigation.tab = .activity
        navigation.messages = true
    }
}
