//
//  ForgotPasswordViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 14/07/2021.
//

import UIKit
import RxSwift
import RxCocoa
import IQKeyboardManagerSwift

final class ForgotPasswordViewController: UIViewController {

    // MARK: - IBOutlets
    @IBOutlet weak var emailTextfield: UITextField!
    @IBOutlet weak var buttonSend: CustomBorderButton!
    @IBOutlet weak var buttonBack: UIButton!

    // MARK: - Properties

    var viewModel: ForgotPasswordViewModel!
    var disposeBag = DisposeBag()

    // MARK: - Life Cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        configureEmailField()
        disableKeyboardToolbar()
        bindViewModel()
    }

    deinit {
        logDeinit()
    }

    // MARK: - Methods

    /// V261206 — the email field's keyboard configuration.
    ///
    /// The storyboard already sets `keyboardType = emailAddress` and
    /// `textContentType = email`, but the iOS Email AutoFill feature
    /// ("Passwords" autofill) can still attach a credential-provider
    /// accessory view to the field. On this screen that accessory is what
    /// users saw as a floating "Email" circle with a checkmark sitting
    /// above the keyboard, and tapping it froze the field.
    ///
    /// Setting the traits again in code (rather than only in the
    /// storyboard) makes the intent explicit and is what the keyboard
    /// reads when it decides whether to offer autofill.
    ///
    /// `textContentType = .emailAddress` (rather than `.email`) asks for
    /// the address-only autofill, and `keyboardType = .emailAddress`
    /// gives the email keyboard with no "return" key that could submit
    /// the form by accident.
    private func configureEmailField() {
        emailTextfield.keyboardType = .emailAddress
        emailTextfield.textContentType = .emailAddress
        emailTextfield.autocorrectionType = .no
        emailTextfield.spellCheckingType = .no
        emailTextfield.smartDashesType = .no
        emailTextfield.smartQuotesType = .no
        emailTextfield.smartInsertDeleteType = .no
        emailTextfield.returnKeyType = .done
        emailTextfield.delegate = self
    }

    /// V261206 — stop IQKeyboardManager from managing the keyboard here.
    ///
    /// IQKeyboardManager installs its own `inputAccessoryView` (a toolbar
    /// with a Done button) on every text field it sees, and it re-installs
    /// it on every keyboard notification by calling `reloadInputViews()`.
    /// On the Forgot Password screen that produced the floating Email
    /// circle / checkmark accessory above the keyboard, and the repeated
    /// `reloadInputViews()` cycle is what froze Email AutoFill.
    ///
    /// Adding this class to `disabledToolbarClasses` makes IQ skip the
    /// toolbar for this controller entirely — it never installs one, and
    /// it never reloads the input views to manage one. The field keeps
    /// the system's own email keyboard and autofill.
    ///
    /// `disabledDistanceHandlingClasses` stops IQ from also moving the
    /// view to keep the field above the keyboard; this screen is short
    /// enough that it does not need the adjustment, and leaving it on
    /// causes IQ to keep mutating the view's frame during keyboard
    /// transitions.
    ///
    /// The class lists are checked against the view controller that
    /// CONTAINS the focused text field (IQ resolves it via
    /// `viewContainingController()`), so registering this class here
    /// matches correctly.
    private func disableKeyboardToolbar() {
        let manager = IQKeyboardManager.shared

        if !manager.disabledToolbarClasses.contains(where: { $0 == ForgotPasswordViewController.self }) {
            manager.disabledToolbarClasses.append(ForgotPasswordViewController.self)
        }
        if !manager.disabledDistanceHandlingClasses.contains(where: { $0 == ForgotPasswordViewController.self }) {
            manager.disabledDistanceHandlingClasses.append(ForgotPasswordViewController.self)
        }
    }

    func bindViewModel() {
        let input = ForgotPasswordViewModel.Input(email: emailTextfield.rx.text.orEmpty.asObservable(),
                                                  buttonSendTrigger: buttonSend.rxButtonTapped)
        let output = viewModel.transform(input, disposeBag: disposeBag)

        [output
            .isButtonSendValid
            .asDriverOnErrorJustComplete()
            .drive(buttonSend.rx.isEnabled),
        output
            .isLoading
            .asDriverOnErrorJustComplete()
            .drive(LoadingIndicatorView.rx.isAnimating),
        output
            .error
            .asDriverOnErrorJustComplete()
            .drive(errorBinding),
        buttonBack
            .rxButtonTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                self?.navigationController?.popViewController(animated: true)
            })]
            .forEach { $0.disposed(by: disposeBag) }
    }
}

// MARK: - UITextFieldDelegate
extension ForgotPasswordViewController: UITextFieldDelegate {
    /// V261206 — dismiss the keyboard instead of trapping focus. The Done
    /// key (or the keyboard's return) must always be able to close it,
    /// otherwise the field can keep the keyboard up over the Send button.
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
