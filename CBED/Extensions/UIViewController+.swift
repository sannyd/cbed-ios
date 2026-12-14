//
//  UIViewController+.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import UIKit
import RxSwift
import Alamofire

extension UIViewController {
    public func logDeinit() {
        print(String(describing: type(of: self)) + " deinit")
    }
}

// MARK: Rx
extension UIViewController {
    var rxViewWillAppear: Observable<Void> {
        return rx
            .sentMessage(#selector(UIViewController.viewWillAppear))
            .take(1)
            .mapToVoid()
    }
}

struct ServerError: Error, Decodable {
    let code: String?
    let detail: String
}

struct ForgotPasswordError: Codable, Error {
    let email: [String]
}


extension UIViewController {
    var errorBinding: Binder<Error> {
        return Binder(self, binding: { (vc, error) in
            if let serverError = error as? ServerError {
                if serverError.detail.lowercased().contains("not found") {
                    vc.showPopup(withTitle: "Sorry",
                                 message: "Current Membership required.")
                } else {
                    vc.showPopup(withTitle: "Error",
                                 message: serverError.detail)
                }
            } else if let customError = error as? CustomError {
                vc.showPopup(withTitle: "Error",
                             message: customError.errorString)
            } else if let forgotPassError = error as? ForgotPasswordError {
                    vc.showPopup(withTitle: "Error",
                                 message: forgotPassError.email.first)
            } else if error is AuthError {
                // V261213 — the request was refused because the student
                // has no access token, NOT because the network is down.
                //
                // This used to fall into the generic branch below, which
                // claimed "There appears to be no internet connectivity"
                // to a student who was online. The request never left
                // the device, so the connectivity claim was always false.
                //
                // In guest mode ("alternative config" / "Newcomer") the
                // app falls back to a shared account, so this is the
                // "you are browsing as a guest" case, not a failure.
                // Say nothing alarming: the guest-mode call sites skip
                // the requests that need a token, so this only fires if
                // something genuinely slipped through.
                print("[AuthError] request skipped: no access token")
            } else {
                vc.showPopup(withTitle: "Error",
                             message: "There appears to be no internet connectivity. Any progress will not be recorded until connected to the internet")
            }
        })
    }
    
    func showPopup(withTitle title: String,
                   message: String?,
                   cancelMessage: String = "Close",
                   completion: (() -> Void)? = nil) {
        UIAlertHelper.showAlertController(title: title, message: message, cancel: cancelMessage, others: nil) { (_, _) in
            completion?()
        }
    }
}
