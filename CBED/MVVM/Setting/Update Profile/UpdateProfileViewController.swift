//
//  UpdateProfileViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 8/29/21.
//

import UIKit
import RxSwift
import RxCocoa

final class UpdateProfileViewController: UIViewController {
    
    // MARK: - IBOutlets
    @IBOutlet weak var profileImageView: UIImageView!
    @IBOutlet weak var nameTextfield: UITextField!
    @IBOutlet weak var stateTextfield: UITextField!
    @IBOutlet weak var phoneTextfield: PhoneTextfield!
    @IBOutlet weak var buttonBack: UIButton!
    
    @IBOutlet weak var buttonUpdate: CustomBorderButton!
    /// V11.3 — displays "User ID: <id>" under the phone-number row.
    /// Bound to `labelUserId` in Setting.storyboard.
    @IBOutlet weak var labelUserId: UILabel!
    // MARK: - Properties
    
    var viewModel: UpdateProfileViewModel!
    var disposeBag = DisposeBag()
    
    private let statePicker = UIPickerView()
    
    // MARK: - Life Cycle
    
    // MARK: - Life Cycle

    /// V261215 — keep the navigation bar hidden, through the API.
    ///
    /// This scene draws its OWN header: a black top-left back arrow
    /// (`Ns2-hq-Yyz`, inside the `CustomBorderView` `kUF-R4-wrK`) with
    /// the "Edit Account" title beside it. The system navigation bar
    /// is therefore HIDDEN on this screen -- showing it would put a
    /// SECOND back arrow on screen, the bar's "< Back" item directly
    /// above the scene's own arrow.
    ///
    /// The fix that matters is the API: the bar used to be hidden by
    /// mutating `navigationBar.isHidden` DIRECTLY, which desynchronises
    /// the navigation controller's internal "is the bar hidden" state
    /// from what the controller believes. The controller then keeps
    /// animating the bar as if it were still visible, and the desync
    /// can leave a push/pop transition wedged with a
    /// `transitionCoordinator` that never clears -- which makes UIKit
    /// IGNORE the next `popViewController`, so the top-left back arrow
    /// silently does nothing and the student is stranded on a screen
    /// that looks broken.
    ///
    /// `setNavigationBarHidden(_:animated:)` keeps the controller's
    /// state correct. It is NOT animated, so it cannot race with the
    /// transition that is bringing this screen on screen.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        profileImageView.setRoundShape()
        stateTextfield.inputView = statePicker
        nameTextfield.text = Storage.profileInfo?.name
        stateTextfield.text = Storage.profileInfo?.state
        phoneTextfield.text = Storage.profileInfo?.phone
        configureUserIdLabel()
        bindViewModel()
    }

    /// V11.3 — renders the signed-in user's account id, e.g. "User ID: 2815".
    ///
    /// The id comes from `Storage.profileInfo?.id`, which is the `id` field
    /// decoded from the `/api/users/me` payload. It is the same value the
    /// app sends to Firebase Analytics via `Analytics.setUserID(String(uid))`
    /// in `AppViewModel`, so the number shown here is the one that shows up
    /// in GA4 — which is the point: it lets a user quote their id and have
    /// support tie the session to a specific account.
    ///
    /// Shows "User ID: N/A" when the profile has not loaded yet (logged
    /// out, or the fetch failed) rather than an empty row.
    private func configureUserIdLabel() {
        guard let userId = Storage.profileInfo?.id else {
            labelUserId.text = "User ID: N/A"
            return
        }
        labelUserId.text = "User ID: \(userId)"
    }
    
    deinit {
        logDeinit()
    }
    
    // MARK: - Methods
    
    /// V261215 — the top-left back arrow.
    ///
    /// This screen is normally PUSHED onto the Settings navigation
    /// stack, but the same storyboard scene can also be presented
    /// MODALLY (a nav controller of its own, for example). A single
    /// `popViewController` is wrong for the modal case: the modal's
    /// nav controller has nothing to pop back to, so the pop is a
    /// no-op and the student is stranded on a screen whose back arrow
    /// does nothing -- which reads as a black screen.
    ///
    /// So: if this VC was presented modally, DISMISS it. Otherwise pop
    /// the navigation stack, but only when there is something to pop
    /// back to -- popping the last VC would leave an empty navigation
    /// controller (a blank screen with no way back).
    private func dismissOrPop() {
        // V261215 — if a navigation transition is still in flight, UIKit
        // IGNORES a `popViewController` issued right now and drops it
        // silently. That is the "the top-left back arrow does nothing"
        // symptom: the pop never happens and the student is stranded on
        // a screen whose arrow is dead.
        //
        // So wait for the in-flight transition to finish, then pop.
        if let coordinator = navigationController?.transitionCoordinator,
           coordinator.isAnimated {
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.performBackAction()
            }
            return
        }

        performBackAction()
    }

    /// The actual back action, once no transition is in flight.
    private func performBackAction() {
        // 1. This VC was presented modally on its own.
        if presentingViewController != nil {
            dismiss(animated: true)
            return
        }

        // 2. This VC lives inside a nav controller THAT was presented
        //    modally. `self.presentingViewController` is nil in this
        //    case -- the NAV CONTROLLER is the presented one -- so the
        //    nav controller is what has to be dismissed.
        if let nav = navigationController, nav.presentingViewController != nil {
            nav.dismiss(animated: true)
            return
        }

        // 3. Pushed onto the app's own nav stack: pop, but only when
        //    there is something to pop back to. Popping the last VC
        //    would leave an empty navigation controller -- a blank
        //    screen with no way back.
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
            return
        }

        // 4. Nothing to go back to. Do nothing rather than leave the
        //    student on a screen with a dead back arrow.
        print("[UpdateProfile] back tapped but there is nothing to pop or dismiss")
    }
    
    func bindViewModel() {
        let profileImageTrigger = profileImageView
            .rxGestureTapped
            .flatMap { _ -> Observable<Int> in
                return self.showAlert(title: "", message: "Choose or take an image", style: .actionSheet, actions: [
                    .init(title: "Camera", style: .default),
                    .init(title: "Gallery", style: .default),
                    .init(title: "Cancel", style: .cancel)
                ])
            }
        
        let state = statePicker
            .rx
            .modelSelected(String.self)
            .map { $0.first ?? "" }
            .do(onNext: { [weak self] text in
                self?.stateTextfield.text = text
            })
            .asObservable()
        
        let input = UpdateProfileViewModel.Input(profileImageTrigger: profileImageTrigger,
                                                 name: nameTextfield.rx.text.orEmpty.asObservable(),
                                                 state: state,
                                                 phone: phoneTextfield.rx.text.map { _ in self.phoneTextfield.text ?? "" }.asObservable(),
                                                 buttonUpdateTrigger: buttonUpdate.rxButtonTapped)
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .isButtonUpdateValid
            .asDriver(onErrorJustReturn: false)
            .drive(buttonUpdate.rx.isEnabled),
         output
            .profileImage
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] image in
                if image ==  nil {
                    self?.profileImageView.image = #imageLiteral(resourceName: "img_user_placeholder")
                } else {
                    self?.profileImageView.image = image
                }
            }),
         output
            .states
            .asDriverOnErrorJustComplete()
            .drive(statePicker.rx.itemTitles){ _, item in
                return "\(item)"
            },
         output
            .isLoading
            .asDriver(onErrorJustReturn: false)
            .drive(LoadingIndicatorView.rx.isAnimating),
         output
            .error
            .asDriverOnErrorJustComplete()
            .drive(errorBinding),
         buttonBack
            .rxButtonTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                self?.dismissOrPop()
            })]
            .forEach { $0.disposed(by: disposeBag) }
    }
}
