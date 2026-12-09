//
//  ForgotPasswordNavigator.swift
//  CBED
//
//  Created by Jimmy Hoang on 14/07/2021.
//

import UIKit
import SwiftEntryKit

protocol ForgotPasswordNavigatorType {
    func showForgotPasswordSuccessAlert()
}

struct ForgotPasswordNavigator: ForgotPasswordNavigatorType {
    /// V261206 — how long to wait for UIKit's alert-dismissal completion
    /// before running the navigation anyway. Mirrors the timeout
    /// `ExamNavigator` arms around `SwiftEntryKit.dismiss`, for the same
    /// reason: a dismissal completion is not guaranteed to fire.
    private static let dismissCompletionTimeout: TimeInterval = 1.0

    unowned let navigationController: UINavigationController

    func showForgotPasswordSuccessAlert() {
        // V261206 — the alert copy, and the dismissal.
        //
        // COPY: the old title was "Congratulation" (not a word) and the
        // message said only "Password reset email has been sent!" — which
        // left users unsure whether to look in their inbox at all. The new
        // title is "Congratulations!" and the message names the sender and
        // the spam folder, which is where password-reset mail actually
        // lands most often.
        //
        // DISMISSAL (the black-screen bug). The original handler was:
        //
        //     UIAlertHelper.showAlertController(...) { _, index in
        //         navigationController.popViewController(animated: true)
        //     }
        //
        // That is broken in FOUR independent ways. Each one alone can
        // leave the user staring at an empty black window:
        //
        //  (1) RACE WITH THE ALERT'S OWN TEARDOWN. The handler runs
        //      while UIKit is still dismissing the alert, so the nav pop
        //      races the alert's dismissal.
        //
        //  (2) THE LOADING OVERLAY IS STILL UP. `isLoading` is driven by
        //      `ActivityIndicator`, which flips to `false` in the same
        //      event turn the success fires — but the Rx `Binder` that
        //      applies it to `LoadingIndicatorView` schedules on the main
        //      queue, so the overlay is STILL ON SCREEN when the alert
        //      appears and when OK is tapped. The overlay is attached to
        //      the WINDOW (not to this view controller), so it survives
        //      the pop and keeps absorbing every touch on the Login
        //      screen that follows — a black, unresponsive screen.
        //
        //  (3) THE POP MAY HAVE NOTHING TO POP TO. `popViewController`
        //      pops the TOP controller. If the stack was ever rebuilt, or
        //      the Forgot Password screen ended up as the nav's ROOT
        //      (`viewControllers.count == 1`), the pop removes the only
        //      view controller and the window is left with an EMPTY
        //      stack: a pure black screen with nothing to render.
        //
        //  (4) A STRAY OVERLAY WINDOW CAN STILL BE KEY. SwiftEntryKit
        //      runs its entries in their own `EKWindow` at
        //      `.statusBar` window level. If one were ever left
        //      displayed, it stays key and swallows all touches.
        //
        // The fix below handles all four.

        // (2) Take the loading overlay down BEFORE the alert goes up.
        // The overlay is a full-window view that hit-tests, so leaving it
        // up while the alert is presented risks it sitting over the
        // alert — and, worse, surviving the navigation below and
        // blacking out the Login screen the user lands on.
        LoadingIndicatorView.hide()

        // The alert is captured BY REFERENCE so the action handler can
        // dismiss it itself. `alert` is declared `var` and the closure
        // captures the box, so by the time the handler runs it holds the
        // presented controller.
        var alert: UIAlertController?
        alert = UIAlertHelper.showAlertController(
            title: "Congratulations!",
            message: "Please check your email as well as your spam folder for a password reset from Bar Exam Drills.",
            cancel: "OK",
            others: nil,
            handleAction: { [navigationController] _, _ in
                // V261206: `ForgotPasswordNavigator` is a STRUCT, so
                // `[weak self]` does not compile. Capture the navigation
                // controller directly — it is an `unowned let`, and the nav
                // controller does not own the navigator, so the closure
                // holds it without creating a retain cycle.
                //
                // (1) Dismiss the alert EXPLICITLY and do the navigation
                //     in its dismissal COMPLETION handler, so the pop can
                //     never race the alert's teardown.
                //
                // Safety net: UIKit does not guarantee the dismissal
                // completion runs (the same reason `ExamNavigator` arms a
                // timeout around `SwiftEntryKit.dismiss`). If it never
                // fires, the user would be left staring at the alert with
                // no way forward. Run the navigation once after a short
                // timeout as well, guarded so it happens exactly once.
                var didReturn = false
                let returnToLoginOnce = {
                    guard !didReturn else { return }
                    didReturn = true
                    Self.returnToLogin(navigationController: navigationController)
                }

                alert?.dismiss(animated: true, completion: returnToLoginOnce)

                DispatchQueue.main.asyncAfter(deadline: .now() + Self.dismissCompletionTimeout) {
                    returnToLoginOnce()
                }
            }
        )

        // On iPad the alert is a popover; anchor it to the middle of the nav
        // controller's view so it cannot present off-screen.
        if let popover = alert?.popoverPresentationController {
            popover.sourceView = navigationController.view
            popover.sourceRect = CGRect(
                x: navigationController.view.bounds.midX,
                y: navigationController.view.bounds.midY,
                width: 0,
                height: 0
            )
            popover.permittedArrowDirections = []
        }
    }

    /// Return the user to the Login screen, whichever way this screen was
    /// presented, and never leave an empty black window behind.
    private static func returnToLogin(navigationController: UINavigationController) {
        let nav = navigationController

        // (2) Belt-and-braces: the overlay lives on the WINDOW, so it
        // survives the navigation transition. Remove it FIRST — otherwise
        // it keeps absorbing every touch on the Login screen and the user
        // sees a black screen that responds to nothing.
        LoadingIndicatorView.hide()

        // (4) A SwiftEntryKit entry runs in its own `EKWindow` above the
        // app's window. If one is still up it stays key and swallows
        // touches. The Forgot Password flow does not use SwiftEntryKit,
        // but the app does elsewhere (exam results, in-app purchase), and
        // a stale entry window would black out the Login screen after
        // this pop. Dismiss any leftovers.
        if SwiftEntryKit.isCurrentlyDisplaying {
            SwiftEntryKit.dismiss(.all)
        }

        // (3) If this screen was presented MODALLY, dismiss it back to
        // whatever is underneath — do NOT call popViewController, which
        // would pop the PRESENTING screen's nav stack by mistake.
        //
        // `presentingViewController` is non-nil only when `present(...)`
        // was called on that controller. A PUSHED controller has nil
        // here, and the nav that owns it is the one that "presents" it,
        // so the `!== nav` guard keeps a modally-presented nav from
        // being mistaken for a modally-presented child.
        let topVC = nav.visibleViewController
        if let topVC = topVC,
           let presenter = topVC.presentingViewController,
           presenter !== nav {
            topVC.dismiss(animated: true)
            return
        }

        // Pushed on a nav stack: only pop if there is genuinely a
        // controller underneath to reveal. `popViewController` on a
        // one-controller stack removes the ONLY controller and leaves the
        // window with an empty stack — a pure black screen.
        if nav.viewControllers.count > 1 {
            // Prefer popping straight to Login when it is in the stack.
            if let index = nav.viewControllers.firstIndex(where: { $0 is LoginViewController }),
               index != nav.viewControllers.count - 1 {
                nav.popToViewController(nav.viewControllers[index], animated: true)
            } else {
                nav.popViewController(animated: true)
            }
            return
        }

        // (3) Forgot Password IS the nav's root (or the stack was rebuilt
        // underneath us) — there is nothing to pop to. Rebuild the Login
        // flow as the window's root so the user is never left on an empty
        // window.
        resetWindowRootToLogin()
    }

    /// Rebuild the Login screen as the window's root view controller.
    ///
    /// The fallback needs a REAL window: `LoginNavigator` holds its window
    /// `unowned`, so handing it a throwaway `UIWindow()` would crash the
    /// moment anything touched it. Bail out instead if the app delegate
    /// has no window.
    private static func resetWindowRootToLogin() {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate,
              let window = appDelegate.window else {
            return
        }

        let loginVC = StoryboardManager.instanceLoginVC()
        let newNav = UINavigationController(rootViewController: loginVC)
        loginVC.viewModel = .init(
            useCase: LoginUseCase(),
            navigator: LoginNavigator(window: window, navigationController: newNav)
        )
        window.rootViewController = newNav
        window.makeKeyAndVisible()
    }
}
