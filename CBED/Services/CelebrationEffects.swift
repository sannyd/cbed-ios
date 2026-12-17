//
//  CelebrationEffects.swift
//  CBED
//
//  V261213 — the visual side of "game juice": the floating +1 / streak
//  badge, the wrong-answer card shake, and the level-up confetti burst.
//
//  These are deliberately kept in one file so the motion vocabulary is
//  consistent across screens and so the exam screen does not have to grow
//  a pile of animation code.
//

import UIKit
import SwiftConfettiView

// MARK: - Floating badge

/// A small pill that floats up and fades out over the answer card.
///
/// Used for the "+1" point award and the "Nx STREAK!" callout.
final class FloatingBadgeView: UIView {

    private let label = UILabel()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        isUserInteractionEnabled = false
        backgroundColor = .clear

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        label.textAlignment = .center
        label.numberOfLines = 1
        label.font = UIFont.systemFont(ofSize: 28, weight: .heavy)
        label.textColor = .white
        label.layer.shadowColor = UIColor.black.withAlphaComponent(0.45).cgColor
        label.layer.shadowOffset = CGSize(width: 0, height: 2)
        label.layer.shadowRadius = 3
        label.layer.shadowOpacity = 1
        label.layer.masksToBounds = false

        stack.addArrangedSubview(label)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// Configure the badge text. `tint` colors the text.
    func configure(text: String, tint: UIColor) {
        label.text = text
        label.textColor = tint
    }

    /// Float the badge up and fade it out.
    ///
    /// `completion` runs on the main queue once the animation is done, so
    /// the caller can remove the view from its superview.
    func floatUpAndFade(duration: TimeInterval = 1.1,
                        completion: (() -> Void)? = nil) {
        let original = frame.origin

        UIView.animate(withDuration: duration * 0.7,
                       delay: 0,
                       usingSpringWithDamping: 0.55,
                       initialSpringVelocity: 0.4,
                       options: [.curveEaseOut],
                       animations: {
                           self.transform = CGAffineTransform(translationX: 0,
                                                             y: -70)
                           self.alpha = 0
                       },
                       completion: { _ in
                           // Restore the frame so repeated use starts from
                           // the same place.
                           self.transform = .identity
                           self.frame.origin = original
                           completion?()
                       })
    }
}

// MARK: - Shake

extension UIView {
    /// A short horizontal shake -- the "you got it wrong" tell.
    ///
    /// The keyframes step right, left, right, left with decreasing
    /// amplitude so it reads as a recoil rather than a wobble.
    func shakeHorizontally(duration: TimeInterval = 0.4,
                           amplitude: CGFloat = 10,
                           completion: (() -> Void)? = nil) {
        let steps: [(CGFloat, TimeInterval)] = [
            (amplitude, 0.0),
            (-amplitude * 0.8, 0.08),
            (amplitude * 0.6, 0.16),
            (-amplitude * 0.35, 0.24),
            (0, duration),
        ]

        var animations: [() -> Void] = []
        var times: [NSNumber] = []
        var current: TimeInterval = 0

        for (offset, _stepTime) in steps {
            animations.append {
                self.transform = CGAffineTransform(translationX: offset, y: 0)
            }
            times.append(NSNumber(value: current))
            current += duration / Double(steps.count)
        }

        UIView.animateKeyframes(withDuration: duration,
                                delay: 0,
                                options: [.calculationModeCubic],
                                animations: {
                                    animations.forEach { $0() }
                                },
                                completion: { _ in
                                    self.transform = .identity
                                    completion?()
                                })
    }

    /// A quick "pop" scale used by the button squish's landing.
    func popScale(to scale: CGFloat = 1.06, duration: TimeInterval = 0.12) {
        UIView.animate(withDuration: duration,
                       delay: 0,
                       usingSpringWithDamping: 0.45,
                       initialSpringVelocity: 0.6,
                       options: [],
                       animations: {
                           self.transform = CGAffineTransform(scaleX: scale, y: scale)
                       },
                       completion: nil)
    }
}

// MARK: - Button squish

extension UIButton {
    /// The tactile "squish" on tap: shrink to 0.94x, then spring back.
    ///
    /// Runs on the button's own layer so it cannot interfere with any
    /// transform the button's owner has already applied.
    func playTapSquish(duration: TimeInterval = 0.26) {
        // A second tap while the first animation is running would fight
        // over `transform`; cancel the in-flight one first.
        layer.removeAllAnimations()

        UIView.animate(withDuration: duration * 0.35,
                       delay: 0,
                       options: [.curveEaseOut, .allowUserInteraction],
                       animations: {
                           self.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
                       },
                       completion: { _ in
                           UIView.animate(withDuration: duration * 0.65,
                                          delay: 0,
                                          usingSpringWithDamping: 0.42,
                                          initialSpringVelocity: 0.8,
                                          options: [.allowUserInteraction],
                                          animations: {
                                              self.transform = .identity
                                          },
                                          completion: nil)
                       })
    }
}

// MARK: - Confetti

extension UIViewController {
    /// Fire a confetti burst over the controller's view.
    ///
    /// Used for the level-up celebration. The confetti view is added
    /// non-interactively so it never swallows a touch.
    ///
    /// V261217 -- the burst now ENDS.
    ///
    /// It used to add a `SwiftConfettiView` and start it, with
    /// nothing ever stopping it: the emitter layer kept throwing
    /// confetti for as long as the controller was alive.  On the
    /// level-up celebration the student is taken to the next screen,
    /// so the confetti kept falling over the screen BEHIND it.
    ///
    /// The burst is now stopped after a few seconds, and the view is
    /// removed when it stops.  `SwiftConfettiView` is a
    /// `CAEmitterLayer` host, so a layer with a `birthRate` of 0 still
    /// holds its cells; removing the view is what actually lets it go.
    func burstConfetti(colors: [UIColor] = [.red, .green, .blue],
                       intensity: Float = 0.9) {
        let confetti = SwiftConfettiView(frame: view.bounds)
        confetti.isUserInteractionEnabled = false
        confetti.type = .confetti
        confetti.intensity = intensity
        confetti.colors = colors
        view.addSubview(confetti)
        view.bringSubviewToFront(confetti)

        confetti.startConfetti()

        // V261217 -- stop the burst and take the view away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak confetti] in
            confetti?.stopConfetti()
            confetti?.removeFromSuperview()
        }
    }
}
