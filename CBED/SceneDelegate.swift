//
//  SceneDelegate.swift
//  CBED
//
//  Created for iOS 27 / iPadOS 27 compliance. Adds the
//  UIWindowSceneDelegate lifecycle the App Store reviewer
//  expects. The window / root view controller setup that
//  used to live in `AppDelegate.application(_:didFinishLaunchingWithOptions:)`
//  has been moved here.
//
//  Reference: Guideline 2.1(a) — Launch crash on iPadOS 27
//  due to missing `UIApplicationSceneManifest` config.
//

import UIKit

@available(iOS 13.0, *)
class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            // If we somehow get a non-window scene, refuse to create a
            // window — that path always crashes anyway and a clear
            // log line is more useful than a trap.
            assertionFailure("SceneDelegate: expected a UIWindowScene, got \(type(of: scene))")
            return
        }

        let window = UIWindow(windowScene: windowScene)
        self.window = window

        // V11.1.14.1: in a scene-based lifecycle the canonical
        // window lives on SceneDelegate. Legacy AppDelegate
        // methods (logout, applyAppTheme, getCurrentVC) still
        // reach through `AppDelegate.window`, so mirror the
        // reference here. Once SceneDelegate owns a window,
        // AppDelegate.window always returns the same instance.
        AppDelegate.shared?.window = window

        // Apply the saved theme (light / dark / system) BEFORE the
        // root VC is shown so the user never sees a flash of the
        // wrong style. The same call used to live in
        // AppDelegate.applyAppTheme().
        AppDelegate.shared?.applyAppThemeToWindow(window)

        // Root VC: AppViewController wired through the home storyboard.
        let appVC: AppViewController = StoryboardManager.getVCFromHomeSB()
        appVC.viewModel = .init(useCase: AppUseCase(), navigator: AppNavigator())
        window.rootViewController = appVC
        window.makeKeyAndVisible()

        // V261216 -- the viral referral loop.
        //
        // A challenge link can arrive in TWO ways, and both have to be
        // caught:
        //
        //   * `connectionOptions.userActivities` -- a Universal Link,
        //     which iOS delivers when the app is opened BY the link.
        //   * `connectionOptions.urlContexts` -- the app's own
        //     `barexamdrills://` scheme.
        //
        // The code and the section are persisted here, before
        // anything else happens, so they survive the app being killed
        // before the student has signed in.
        captureReferralLink(from: connectionOptions)
    }

    /// V261216 -- capture an incoming challenge link.
    ///
    /// It stores the referral code and the section so the drill can be
    /// launched once the app has settled.  A URL that is not a
    /// challenge link is ignored, so the ordinary Facebook and Google
    /// sign-in redirects are unaffected.
    private func captureReferralLink(from options: UIScene.ConnectionOptions) {
        // The app's own scheme.
        for context in options.urlContexts {
            if ReferralChallengeLauncher.handle(url: context.url) {
                return
            }
        }

        // A Universal Link.
        for activity in options.userActivities {
            guard activity.activityType == NSUserActivityTypeBrowsingWeb,
                  let url = activity.webpageURL else { continue }
            if ReferralChallengeLauncher.handle(url: url) {
                return
            }
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // V11.1.14.1: when the scene tears down, drop the
        // AppDelegate's mirror of the window. SceneDelegate is
        // about to dealloc the window; if we kept the AppDelegate
        // ref alive, the legacy logout path could try to swap
        // rootViewController on a freed window and crash.
        if AppDelegate.shared?.window === self.window {
            AppDelegate.shared?.window = nil
        }
        self.window = nil
    }

    /// V261216 -- a challenge link tapped while the app is running.
    ///
    /// iOS delivers the Universal Link here rather than through
    /// `connectionOptions`, so the same capture runs.
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return }
        _ = ReferralChallengeLauncher.handle(url: url)
    }

    /// V261216 -- the app's own scheme, while the app is running.
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            _ = ReferralChallengeLauncher.handle(url: context.url)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // V261213 — resume the ambient study loop when the app comes
        // back to the foreground (only if the student asked for it).
        if Storage.isBackgroundMusicEnabled {
            AudioFeedbackManager.shared.startBackgroundMusic()
        }
        // Route to the legacy applicationDidBecomeActive so the
        // FaceID prompt logic in AppDelegate keeps working without
        // duplication.
        AppDelegate.shared?.applicationDidBecomeActiveForScene()
    }

    /// V261213 — pause the ambient loop when the app leaves the
    /// foreground so it does not keep playing in the background.
    func sceneWillResignActive(_ scene: UIScene) {
        AudioFeedbackManager.shared.pauseBackgroundMusic()
    }

    /// V261213 — also pause when the app is fully backgrounded.
    func sceneDidEnterBackground(_ scene: UIScene) {
        AudioFeedbackManager.shared.pauseBackgroundMusic()
    }
}
