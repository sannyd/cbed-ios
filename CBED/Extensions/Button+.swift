//
//  Button+.swift
//  CantecCentral
//
//  Created by Jimmy Hoang on 5/20/21.
//

import UIKit
import RxSwift

// MARK: Rx
extension UIButton {
    static func installTapFeedbackSwizzle() {
        _ = buttonTapFeedbackSwizzleToken
    }

    var rxButtonTapped: Observable<Void> {
        return rx
            .tap
            .asObservable()
    }

    private static let buttonTapFeedbackSwizzleToken: Void = {
        Swizzler.swizzleSelector(classToSwizzle: UIButton.self,
                                 originalSelector: #selector(sendAction(_:to:for:)),
                                 swizzledSelector: #selector(cbed_sendAction(_:to:for:)))
    }()

    @objc dynamic
    private func cbed_sendAction(_ action: Selector, to target: Any?, for event: UIEvent?) {
        if shouldPlayTapFeedback(for: event) {
            AudioFeedbackManager.shared.playButtonTapIfEnabled()

            // V261213 — the tactile squish: shrink to 0.94x, then spring
            // back. Runs on the button's own transform, so it is
            // independent of whatever the button's owner does with it.
            playTapSquish()
        }

        cbed_sendAction(action, to: target, for: event)
    }

    /// Whether this tap should produce tap feedback.
    ///
    /// `event` is nil for programmatic / accessibility activations, and
    /// `window` is nil while the button is not in a hierarchy. Skipping
    /// those keeps the app from clicking at itself during layout.
    private func shouldPlayTapFeedback(for event: UIEvent?) -> Bool {
        guard isEnabled,
              window != nil,
              event != nil else {
            return false
        }

        return true
    }
}
