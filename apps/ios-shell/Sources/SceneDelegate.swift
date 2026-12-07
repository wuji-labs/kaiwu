// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var rootController: KaiwuViewController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let initialURL = Self.extractLaunchURL(from: connectionOptions)
        let vc = KaiwuViewController(initialURL: initialURL)
        rootController = vc

        let win = UIWindow(windowScene: windowScene)
        win.backgroundColor = .black
        win.overrideUserInterfaceStyle = .dark
        win.rootViewController = vc
        win.makeKeyAndVisible()
        window = win
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        rootController?.handleSceneDidBecomeActive()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        rootController?.handleIncomingURL(url)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return }
        rootController?.handleIncomingURL(url)
    }

    private static func extractLaunchURL(from options: UIScene.ConnectionOptions) -> URL? {
        if let ctx = options.urlContexts.first {
            return ctx.url
        }
        if let activity = options.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb }),
           let url = activity.webpageURL {
            return url
        }
        return nil
    }
}
