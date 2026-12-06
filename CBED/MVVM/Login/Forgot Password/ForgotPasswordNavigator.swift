//
//  ForgotPasswordNavigator.swift
//  CBED
//
//  Created by Jimmy Hoang on 14/07/2021.
//

import UIKit

protocol ForgotPasswordNavigatorType {
    func showForgotPasswordSuccessAlert()
}

struct ForgotPasswordNavigator: ForgotPasswordNavigatorType {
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
        // DISMISSAL (the black-screen bug): the old handler called
        // `navigationController.popViewController(animated: true)` from
        // inside the UIAlertAction handler — i.e. DURING the alert's own
        // dismissal animation. UIKit was still tearing the alert down, so
        // the nav pop raced it and the window was left with a broken /
        // empty stack: a black screen that did not respond to anything.
        //
        // The fix:
        //   1. Dismiss the alert EXPLICITLY and pop in its dismissal
        //      COMPLETION handler, so the pop can never race the alert's
        //      teardown.
        //   2. Hide the loading overlay before the transition. That overlay
        //      is attached to the WINDOW, not to this view controller, so
        //      it survives the pop and would keep absorbing every touch
        //      on the Login screen that follows.
        //   3. If the stack is not what we expect afterwards, rebuild the
        //      Login screen as the window's root so the user is never
        //      left staring at an empty window.
        //
        // The alert is captured BY REFERENCE in the action handler so the
        // handler can dismiss it itself. `alert` is declared `var` and the
        // closure captures the box, so by the time the handler runs it
        // holds the presented controller.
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
                alert?.dismiss(animated: true) {
                    Self.popBackToLogin(navigationController: navigationController)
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

    /// Pop back to the Login screen, with a hard fallback so the user is
    /// never left looking at an empty window.
    private static func popBackToLogin(navigationController: UINavigationController) {
        let nav = navigationController

        // The loading overlay lives on the WINDOW, so it survives this pop.
        // Remove it first or it keeps absorbing touches on the Login screen.
        LoadingIndicatorView.hide()

        // Preferred path: the Login screen is the root of this nav stack
        // (`goToLogin()` builds `UINavigationController(rootViewController:
        // loginVC)`), so popping to the root returns the user there.
        if nav.viewControllers.first is LoginViewController,
           nav.viewControllers.count > 1 {
            nav.popToRootViewController(animated: true)
            return
        }

        // The stack is deeper than expected but still poppable.
        if nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
            return
        }

        // Last resort: rebuild the Login screen and make it the window's
        // root. This is the path that actually clears a black screen:
        // whatever happened to the stack, the window ends up with a real
        // root view controller.
        //
        // The fallback needs a REAL window — `LoginNavigator` holds its
        // window `unowned`, so handing it a throwaway `UIWindow()` would
        // crash the moment anything touched it. Bail out instead if the
        // app delegate has no window.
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
