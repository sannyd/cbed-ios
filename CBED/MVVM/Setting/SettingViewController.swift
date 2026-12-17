//
//  SettingViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import UIKit
import RxSwift
import RxCocoa
import LocalAuthentication
import SwiftyMenu
import FirebaseAnalytics

enum ExamLocation: String, CaseIterable {
    case ube = "UBE JX"
    case mpre = "MPRE"
    case florida = "Florida"
    case california = "California"
    case georgia = "Georgia"
    case nextGen = "NextGen"

    // TODO: Change to true for Version 11.0 release to reveal NextGen.
    static let isNextGenEnabled = true

    static let defaultLocation: ExamLocation = .mpre

    static var selectableLocations: [ExamLocation] {
        allCases.filter { isNextGenEnabled || $0 != .nextGen }
    }

    var isSelectable: Bool {
        Self.selectableLocations.contains(self)
    }
    
    var searchLevelID: Int {
        switch self {
        case .ube:
            return 7
        case .mpre:
            return 17
        case .florida:
            return 13
        case .california:
            return 9
        case .georgia:
            return 14
        case .nextGen:
            return 8
        }
    }

    var homeSearchTitle: String {
        switch self {
        case .mpre:
            return "Search MPRE Qs"
        case .nextGen:
            return "Search NextGen"
        case .georgia:
            return "Search Georgia Essays"
        default:
            return "Search Essays"
        }
    }
    
    var allowLevelIDs: [Int] {
        switch self {
        case .ube:
            return [5, 40, 7, 11, 19, 8]
        case .mpre:
            // MPRE-focused exam location: Free Essay + MPRE Drills.
            // MPRE Drills is exclusive to the .mpre exam location and
            // must NEVER appear under other jurisdictions.
            return [8, 17]
        case .florida:
            return [5, 40, 4, 13, 8]
        case .california:
            return [5, 40, 9, 10, 15, 8]
        case .georgia:
            return [5, 40, 14, 11, 8]
        case .nextGen:
            return [5, 40, 8, 29, 30, 31, 33, 34, 35]
        }
    }
}

extension ExamLocation: SwiftyMenuDisplayable {
    public var displayableValue: String {
        return self.rawValue
    }
    
    public var retrievableValue: Any {
        return self
    }
}

final class SettingViewController: UIViewController {
    
    // MARK: - IBOutlets
    @IBOutlet weak var labelName: UILabel!
    @IBOutlet weak var buttonDeactivate: CustomBorderButton!
    @IBOutlet weak var labelEmail: UILabel!
    @IBOutlet weak var labelMembership: UILabel!
    /// V11.3 — displays "Version <marketing> (<build>)" under the
    /// Membership row. Bound to `labelVersion` in Setting.storyboard.
    @IBOutlet weak var labelVersion: UILabel!
    @IBOutlet weak var buttonLogout: UIButton!
    @IBOutlet weak var profileImageView: UIImageView!
    @IBOutlet weak var buttonRestorePurchase: CustomBorderButton!
    @IBOutlet weak var buttonEdit: UIButton!
    @IBOutlet weak var faceIDSwitch: UISwitch!
    @IBOutlet weak var soundEffectsSwitch: UISwitch!
    /// V261213 — the "Background music" switch, directly below the
    /// "Sound effects" switch in Setting.storyboard. Gates the ambient
    /// study loop.
    @IBOutlet weak var backgroundMusicSwitch: UISwitch!
    /// V261213 — the "Music style" wheel, directly below "Background
    /// music". Picks which of the five BGM loops plays.
    @IBOutlet weak var musicStyleTextfield: UITextField!
    @IBOutlet weak var appearanceSegmentedControl: UISegmentedControl!
    @IBOutlet weak var fontSizeTextfield: UITextField!
    @IBOutlet weak var examLocationMenu: SwiftyMenu!

    /// 2026-12-09 — publishes the chosen "Exam location" so the view
    /// model can push it to the server.
    private let examLocationTrigger = PublishRelay<String>()
    
    @IBOutlet weak var essayTextfield: UITextField!
    @IBOutlet weak var mptTextfield: UITextField!
    @IBOutlet weak var buttonSave: UIButton!
    @IBOutlet weak var countContainerView: UIView!

    /// V261215 — the "Change Avatar Style" row.
    private var avatarStyleRow: UIStackView?
    
    
    // MARK: - Properties
    
    var viewModel: SettingViewModel!
    var disposeBag = DisposeBag()
    private var codeMenuAttributes = SwiftyMenuAttributes()
    private let dropDownOptionsDataSource = ExamLocation.selectableLocations
    
    private let essayPickerView = UIPickerView()
    private let mptPickerView = UIPickerView()
    private let fontSizePickerView = UIPickerView()
    private let fontSizeOptionsDataSource = AppFontSize.allCases
    /// V261213 — the "Music style" wheel.
    private let musicStylePickerView = UIPickerView()
    private let musicStyleOptionsDataSource = AudioFeedbackManager.BGMTrack.allCases
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()

        setupAvatarStyleRow()
        configureScrollableLayout()
        configurePickerTextField(essayTextfield, inputView: essayPickerView)
        configurePickerTextField(mptTextfield, inputView: mptPickerView)
        configurePickerTextField(fontSizeTextfield, inputView: fontSizePickerView)
        configurePickerTextField(musicStyleTextfield, inputView: musicStylePickerView)
        profileImageView.setRoundShape()
        soundEffectsSwitch.isOn = Storage.isButtonSoundEnabled
        backgroundMusicSwitch.isOn = Storage.isBackgroundMusicEnabled
        musicStyleTextfield.text = Storage.selectedBGMTrack.displayName
        if let selectedRow = musicStyleOptionsDataSource.firstIndex(of: Storage.selectedBGMTrack) {
            musicStylePickerView.selectRow(selectedRow, inComponent: 0, animated: false)
        }
        appearanceSegmentedControl.selectedSegmentIndex = Storage.appTheme.rawValue
        fontSizeTextfield.text = Storage.appFontSize.title
        fontSizeTextfield.applyAppFontScaling()
        if let selectedRow = fontSizeOptionsDataSource.firstIndex(of: Storage.appFontSize) {
            fontSizePickerView.selectRow(selectedRow, inComponent: 0, animated: false)
        }
        bindViewModel()
        buttonDeactivate.isHidden = !IsEnableDeleteAccount
        setupSwiftDrawer()
        configureVersionLabel()
    }

    /// V261209 — renders the app version + build number into the Settings
    /// version row, e.g. "Version 261216 (1)".
    ///
    /// Read dynamically from `Bundle.main.infoDictionary` so the displayed
    /// value can never drift from the shipped binary. The fallback literals
    /// match the V261216 release (marketing 261216, build 1) and are
    /// only used if the bundle keys are somehow absent.
    private func configureVersionLabel() {
        let info = Bundle.main.infoDictionary
        let appVersion = info?["CFBundleShortVersionString"] as? String ?? "261216"
        let buildVersion = info?["CFBundleVersion"] as? String ?? "1"
        labelVersion.text = "Version \(appVersion) (\(buildVersion))"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let screenClass = String(describing: type(of: self))
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screenClass,
            AnalyticsParameterScreenClass: screenClass
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // V261215 FIX: hide the nav bar through the navigation
        // controller's API.
        //
        // Setting `navigationBar.isHidden` DIRECTLY desynchronises the
        // navigation controller's internal "is the bar hidden" state
        // from what the controller believes. The controller keeps
        // animating the bar as if it were still visible, and the
        // desync can leave a push/pop transition wedged with a
        // `transitionCoordinator` that never clears -- which makes the
        // next pop a no-op and strands the student on the pushed
        // screen.
        navigationController?.setNavigationBarHidden(true, animated: false)
        buttonLogout.isHidden = !IsEnableLogin
        buttonEdit.isHidden = !IsEnableLogin
        
        if !IsEnableLogin {
            updateProfileForLoginDisable()
        }
        
        checkFaceID()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        profileImageView.setRoundShape()
    }
    
    // MARK: - V261215: Avatar style

    /// V261215 — the "Change Avatar Style" row.
    ///
    /// The Settings screen is a storyboard whose rows live in a
    /// vertical stack, so the row is built in code and inserted into
    /// that stack. Inserting it next to the "Exam location" row keeps
    /// the personalisation settings together.
    private func setupAvatarStyleRow() {
        let title = UILabel()
        title.text = "Change Avatar Style"
        title.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 16)
        title.textColor = .label

        let value = UILabel()
        value.text = Storage.resolvedAvatarStyle.displayName
        value.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 16)
        value.textColor = .secondaryLabel
        value.textAlignment = .right
        value.tag = Self.avatarStyleValueTag

        let row = UIStackView(arrangedSubviews: [title, value])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = true
        row.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                        action: #selector(handleAvatarStyleTapped)))
        row.snp.makeConstraints { make in
            make.height.equalTo(44)
        }

        avatarStyleRow = row

        // V261215 FIX: the row never appeared on device.
        //
        // The old code did:
        //
        //     guard let stack = examLocationMenu.superview as? UIStackView
        //
        // but in `Setting.storyboard` the exam-location menu
        // (`kzG-45-Xwk`, a `SwiftyMenu`) is a direct child of the
        // scene's ROOT VIEW — its superview is a `UIView`, never a
        // `UIStackView`. The cast always failed and the guard returned
        // early, so the "Change Avatar Style" row was never added to
        // any hierarchy.
        //
        // The Settings screen's rows are NOT in a stack: they are
        // individually constrained to the root view. A row added to a
        // stack would therefore have no layout at all. Instead, the
        // row is added to the root view and pinned to the exam-location
        // menu, exactly like the storyboard's own rows are.
        //
        // Pinning below the exam-location menu keeps the two
        // personalisation settings together and pushes the rows below
        // (the face-id row) down, which is the same chain the
        // storyboard uses for its own rows.
        view.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.equalTo(examLocationMenu.snp.leading)
            make.trailing.equalTo(examLocationMenu.snp.trailing)
            make.top.equalTo(examLocationMenu.snp.bottom).offset(12)
        }
    }

    private static let avatarStyleValueTag = 9_261_501

    /// V261215 — present the 3-style picker.
    @objc private func handleAvatarStyleTapped() {
        let picker = RoadToEsquireAvatarPicker()
        // V261216 -- the "Managing Partner" style is only offered once
        // the student has earned it by referring someone.
        picker.setManagingPartnerUnlocked(ReferralRewards.hasManagingPartnerUnlocked)
        picker.setSelected(Storage.avatarStyle)
        picker.onSelect = { [weak self] _ in
            self?.dismiss(animated: true)
            self?.updateAvatarStyleValue()
        }
        picker.onCancel = { [weak self] in
            self?.dismiss(animated: true)
        }

        // A plain UIViewController wrapper -- this project does not use
        // SwiftUI, so there is no UIHostingController to lean on.
        let vc = UIViewController()
        vc.modalPresentationStyle = .overFullScreen
        vc.view.backgroundColor = .clear
        vc.view.addSubview(picker)
        picker.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        present(vc, animated: true)
    }

    /// V261215 — refresh the row's value after a change.
    private func updateAvatarStyleValue() {
        guard let value = view.viewWithTag(Self.avatarStyleValueTag) as? UILabel else {
            return
        }
        value.text = Storage.resolvedAvatarStyle.displayName
    }

    private func setupSwiftDrawer() {
        examLocationMenu.isUserInteractionEnabled = true
        examLocationMenu.items = dropDownOptionsDataSource
        codeMenuAttributes.multiSelect = .disabled
        codeMenuAttributes.hideOptionsWhenSelect = .enabled
        codeMenuAttributes.rowStyle = .value(height: 44,
                                             backgroundColor: .secondarySystemBackground,
                                             selectedColor: .secondarySystemBackground)
        codeMenuAttributes.roundCorners = .all(radius: 8)
        codeMenuAttributes.border = .value(color: .separator, width: 0.5)
        codeMenuAttributes.textStyle = .value(color: .label,
                                              separator: ", ",
                                              font: UIFont.appFont(name: Constants.Font.LatoRegular, size: 14))
        codeMenuAttributes.placeHolderStyle = .value(text: Storage.examLocation.rawValue, textColor: .label)
        codeMenuAttributes.separatorStyle = .value(color: .separator, isBlured: true, style: .singleLine)
        codeMenuAttributes.headerStyle = .value(backgroundColor: .secondarySystemBackground, height: 44)
        examLocationMenu.configure(with: codeMenuAttributes)
        
        examLocationMenu.didSelectItem = { [weak self] menu, item, index in
            guard let self else { return }
            if let examLocation = item.retrievableValue as? ExamLocation {
                Storage.examLocation = examLocation
                // 2026-12-09 — push the choice to the server so the
                // backend can auto-detect the NextGen cohort from it.
                // The local copy is updated first, so the UI is correct
                // even if the push fails.
                self.examLocationTrigger.accept(examLocation.rawValue)
            }
        }
    }
    
    private func configurePickerTextField(_ textField: UITextField, inputView: UIView) {
        textField.inputView = inputView
        textField.inputAccessoryView = pickerToolbar()
        textField.tintColor = .clear
        textField.inputAssistantItem.leadingBarButtonGroups = []
        textField.inputAssistantItem.trailingBarButtonGroups = []
    }
    
    private func pickerToolbar() -> UIToolbar {
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(dismissPicker))
        ]
        return toolbar
    }
    
    @objc private func dismissPicker() {
        view.endEditing(true)
    }

    private func checkFaceID() {
        let context = LAContext()
        
        //        context.localizedCancelTitle = "Enter Username/Password"
        
        // First check if we have the needed hardware support.
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            faceIDSwitch.isEnabled = true
            faceIDSwitch.isOn = Storage.isEnableFaceID
        } else {
            faceIDSwitch.isEnabled = false
            Storage.isEnableFaceID = false
        }
    }
    
    deinit {
        logDeinit()
    }
    
    // MARK: - Methods

    private func configureScrollableLayout() {
        let storyboardView = view!
        let designHeight = max(storyboardView.bounds.height, 896)

        let rootView = UIView(frame: .zero)
        rootView.backgroundColor = storyboardView.backgroundColor

        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.backgroundColor = storyboardView.backgroundColor

        storyboardView.translatesAutoresizingMaskIntoConstraints = false
        self.view = rootView
        rootView.addSubview(scrollView)
        scrollView.addSubview(storyboardView)

        // V261215 FIX: the root view is SIZED BY UIKIT, not by a
        // constraint pinned to `view.superview`.
        //
        // The old code installed the root view's constraints from
        // `viewWillLayoutSubviews`, using `view?.superview` as the
        // parent. During a push / pop that superview is UIKit's
        // temporary `UITransitionView` -- NOT the real container. The
        // root view was therefore pinned to a transition view that is
        // mid-animation and about to be torn down, and the constraint
        // was never re-installed (the guard is "install once"). The
        // result on device:
        //
        //   * the Settings view collapsed to a 236x0 frame, so the
        //     screen rendered BLANK after the student came back from
        //     Edit Profile -- the "black screen";
        //   * the navigation controller's `transitionCoordinator` never
        //     cleared, because the transition it was driving had a
        //     child view with contradictory geometry. UIKit ignores a
        //     pop issued while a transition is active, so the top-left
        //     back arrow appeared to do NOTHING.
        //
        // Letting UIKit own the VC's root view frame (it sizes it to
        // the container's bounds) removes the dependency on whichever
        // view happens to be the superview at the time.
        scrollView.snp.makeConstraints { make in
            make.edges.equalTo(rootView.safeAreaLayoutGuide)
        }

        // The storyboard's own content is laid out inside the scroll
        // view's CONTENT guide, with its width pinned to the scroll
        // view's FRAME guide so it tracks the real screen width.
        NSLayoutConstraint.activate([
            storyboardView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            storyboardView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            storyboardView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            storyboardView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            storyboardView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            storyboardView.heightAnchor.constraint(greaterThanOrEqualToConstant: designHeight)
        ])
    }

    /// Wrap the storyboard's root view in a UIScrollView so the Settings
    /// screen can scroll vertically when the content (font-size rows, exam
    /// location picker, face-id row, etc.) exceeds the screen height.
    ///
    /// Pre-flight check: the storyboard's root view is referenced via
    /// `view!` here. We capture its CURRENT frame (already set by UIKit
    /// to the device's actual screen dimensions — not the storyboard's
    /// 414×896 design rect) and use those to size the new `rootView` we
    /// swap in.
    ///
    /// Original bug: this method used `UIView(frame: storyboardView.frame)`
    /// which at design-time is 414×896. The storyboard's root view's frame
    /// at runtime IS 414×896 too (UIKit reads `<rect>` from the storyboard
    /// XML verbatim), so on any device whose width was less than 414 the
    /// contents were vertically and horizontally anchored to a 414-pixel
    /// container sitting inside a 390-pixel window — left-bleeding off
    /// the screen with the avatar's centerX anchored to the wrong center.
    ///
    /// Fix: use `CGRect.zero` for the rootView frame and pin rootView to
    /// its parent's edges via Auto Layout. This way the layout tracks the
    /// actual screen size on every device.
    /// Install rootView → superview constraints once superview is
    /// guaranteed to be non-nil. Uses the parent's `safeAreaLayoutGuide`
    /// so the scrollable content respects the tab bar / status bar /
    /// home-indicator insets — pinning to the raw edges previously made
    /// the last rows sit underneath the tab bar.
    func bindViewModel() {
        let essayStart = BehaviorSubject<Int>(value: 0)
        let mptStart = PublishSubject<Int>()
        
        let viewWillAppear = rx
            .sentMessage(#selector(UIViewController.viewWillAppear))
            .mapToVoid()
        
        let essayCount = Observable.merge(essayPickerView.rx.modelSelected(Int.self).map { $0.first ?? 0}.asObservable(),
                                          essayStart.asObservable())
            .do(onNext: { [weak self] number in
                self?.essayTextfield.text = "\(number)"
            })
        
            .asObservable()
        let mptcount = Observable.merge(mptPickerView.rx.modelSelected(Int.self).map { $0.first ?? 0}.asObservable(),
                                        mptStart.asObservable())
            .do(onNext: { [weak self] number in
                self?.mptTextfield.text = "\(number)"
            })
            .asObservable()
        let buttonSaveTrigger = buttonSave.rxButtonTapped
            .withLatestFrom(Observable.combineLatest(essayCount, mptcount))
        //            .map { [weak self] _ in (Int(self?.essayTextfield.text ?? "0") ?? 0, Int(self?.mptTextfield.text ?? "0") ?? 0) }
        
        let input = SettingViewModel.Input(viewWillAppear: viewWillAppear,
                                           buttonRestorePurchaseTrigger: buttonRestorePurchase.rxButtonTapped,
                                           buttonEditTrigger: buttonEdit.rxButtonTapped,
                                           buttonDeactivateTrigger: buttonDeactivate.rxButtonTapped,
                                           buttonSaveTrigger: buttonSaveTrigger,
                                           examLocationTrigger: examLocationTrigger.asObservable()
        )
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .profileInfo
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] profileInfo in
                let name = IsEnableLogin ? profileInfo.name : "Newcomer"
                self?.labelName.text = "Name: \(name)"
                let email = IsEnableLogin ? profileInfo.email : "N/A"
                self?.labelEmail.text = "Email: \(email)"
                self?.labelEmail.isHidden = !IsEnableLogin
                // V261215 -- the EFFECTIVE plan, so a student whose
                // exam has been sat reads "No Membership".
                let membership: String
                if IsEnableLogin {
                    let plan = MembershipExpiryService.effectivePlan(
                        plan: profileInfo.memberPlan,
                        isTutor: profileInfo.isTutor || profileInfo.isEmailZoom
                    )
                    membership = plan.stringValue
                } else {
                    membership = CurrentMembershipType?.name ?? ""
                }
                self?.labelMembership.text = "Membership: \(membership)"
                self?.profileImageView.loadImage(with: profileInfo.avatar, placeholder: #imageLiteral(resourceName: "img_user_placeholder"))
                essayStart.onNext(profileInfo.essayCount)
                mptStart.onNext(profileInfo.mptCount)
                self?.countContainerView.isHidden = !(IsEnableLogin ? profileInfo.isEmailZoom : false)
            }),
         output
            .restorePurchaseSuccess
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                if !IsEnableLogin {
                    self?.updateProfileForLoginDisable()
                }
            }),
         output
            .deactivateSuccess
            .asDriverOnErrorJustComplete()
            .drive(onNext: { _ in
                let appDelegate = UIApplication.shared.delegate as! AppDelegate
                appDelegate.logout()
            }),
         output
            .isLoading
            .asDriverOnErrorJustComplete()
            .drive(LoadingIndicatorView.rx.isAnimating),
         output
            .error
            .asDriverOnErrorJustComplete()
            .drive(errorBinding),
         output
            .essaysPickerData
            .asDriverOnErrorJustComplete()
            .drive(essayPickerView.rx.itemTitles){ _, item in
                return "\(item)"
            },
         output
            .mptPickerData
            .asDriverOnErrorJustComplete()
            .drive(mptPickerView.rx.itemTitles){ _, item in
                return "\(item)"
            },
         Observable
            .just(fontSizeOptionsDataSource)
            .bind(to: fontSizePickerView.rx.itemTitles) { _, item in
            item.title
        },
         Observable
            .just(musicStyleOptionsDataSource)
            .bind(to: musicStylePickerView.rx.itemTitles) { _, item in
            item.displayName
        },
         buttonLogout
            .rxButtonTapped
            .subscribe(onNext: { _ in
                let appDelegate = UIApplication.shared.delegate as! AppDelegate
                appDelegate.logout()
            }),
         faceIDSwitch
            .rx
            .isOn
            .skip(1)
            .subscribe(onNext: { isEnableFaceID in
                Storage.isEnableFaceID = isEnableFaceID
            }),
         soundEffectsSwitch
            .rx
            .isOn
            .skip(1)
            .subscribe(onNext: { isEnabled in
                Storage.isButtonSoundEnabled = isEnabled
            }),
         backgroundMusicSwitch
            .rx
            .isOn
            .skip(1)
            .subscribe(onNext: { isEnabled in
                // V261213 — start / pause the loop IMMEDIATELY so the
                // student hears the change without leaving Settings.
                Storage.isBackgroundMusicEnabled = isEnabled
                AudioFeedbackManager.shared.applyBackgroundMusicPreference()
            }),
         musicStylePickerView
            .rx
            .modelSelected(AudioFeedbackManager.BGMTrack.self)
            .compactMap { $0.first }
            .subscribe(onNext: { [weak self] track in
                self?.applyMusicStyle(track)
            }),
         appearanceSegmentedControl
            .rx
            .selectedSegmentIndex
            .skip(1)
            .compactMap(AppTheme.init(rawValue:))
            .subscribe(onNext: { theme in
                Storage.appTheme = theme
                let appDelegate = UIApplication.shared.delegate as? AppDelegate
                appDelegate?.applyAppTheme()
            }),
         fontSizePickerView
            .rx
            .modelSelected(AppFontSize.self)
            .compactMap { $0.first }
            .subscribe(onNext: { [weak self] fontSize in
                self?.applyFontSize(fontSize)
            })]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    /// V261213 — apply the "Music style" selection.
    ///
    /// Selecting a track does three things:
    ///   1. stores the choice,
    ///   2. turns "Background music" ON if it was off (picking a track
    ///      clearly means the student wants to hear it), and
    ///   3. previews the new track immediately so they can hear what
    ///      they picked without leaving Settings.
    private func applyMusicStyle(_ track: AudioFeedbackManager.BGMTrack) {
        musicStyleTextfield.text = track.displayName

        let isNewSelection = Storage.selectedBGMTrack != track
        Storage.selectedBGMTrack = track

        // Turning the switch on is part of the gesture -- the student
        // just told us they want music.
        if !Storage.isBackgroundMusicEnabled {
            Storage.isBackgroundMusicEnabled = true
            backgroundMusicSwitch.setOn(true, animated: true)
        }

        if isNewSelection {
            AudioFeedbackManager.shared.switchBackgroundMusic(to: track)
        } else {
            AudioFeedbackManager.shared.applyBackgroundMusicPreference()
        }
    }

    private func applyFontSize(_ fontSize: AppFontSize) {
        fontSizeTextfield.text = fontSize.title
        fontSizeTextfield.applyAppFontScaling()
        guard Storage.appFontSize != fontSize else {
            return
        }
        Storage.appFontSize = fontSize
        setupSwiftDrawer()
        NotificationCenter.default.post(name: .AppFontSizeDidChange, object: nil)
    }
    
    private func updateProfileForLoginDisable() {
        labelName.text = "Newcomer"
        labelMembership.text = "Membership: \(CurrentMembershipType?.name ?? "Free")"
        labelEmail.isHidden = true
        profileImageView.image = #imageLiteral(resourceName: "img_user_placeholder")
        
        //        if CurrentMembershipType == nil {
        //            buttonRestorePurchase.isHidden = false
        //        } else {
        //            buttonRestorePurchase.isHidden = true
        //        }
    }
}
