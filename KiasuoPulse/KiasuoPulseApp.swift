import BackgroundTasks
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

final class PulseAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let refreshTaskId = "ru.kiasuopulse.app.refresh"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self

        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskId, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleAppRefresh(task: refreshTask)
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        Self.scheduleBackgroundRefresh()
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        Self.scheduleBackgroundRefresh()
        let syncWork = Task { @MainActor in
            let ok = await KiasuoStore.shared.syncAll(notifyNew: true, allowSilentRefresh: false)
            KiasuoStore.shared.updateLiveActivityIfRunning()
            WidgetCenter.shared.reloadAllTimelines()
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = {
            syncWork.cancel()
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.notification.request.content.userInfo["kiasuo_action"] as? String
        if action == "relogin" {
            Task { @MainActor in
                let store = KiasuoStore.shared
                let ok = await store.syncAll(notifyNew: false, allowSilentRefresh: true)
                if !ok && store.authExpired {
                    store.loginSheetMode = .auth
                    store.showLoginSheet = true
                }
            }
        }
        completionHandler()
    }
}

@main
struct KiasuoPulseApp: App {
    @UIApplicationDelegateAdaptor(PulseAppDelegate.self) private var appDelegate
    @StateObject private var store = KiasuoStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView(store: store)
                .preferredColorScheme(.dark)
                .task {
                    if store.hasStoredSession {
                        await store.syncAll(notifyNew: true, allowSilentRefresh: true)
                    }
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                PulseAppDelegate.scheduleBackgroundRefresh()
            } else if newPhase == .active {
                store.reloadSharedCacheIfNewer()
                store.updateLiveActivityIfRunning()
                store.refreshNotificationAuthStatus()
            }
        }
    }
}
