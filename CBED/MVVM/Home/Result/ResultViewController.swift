//
//  ResultViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 24/06/2021.
//

import UIKit
import RxSwift
import RxCocoa
import SwiftConfettiView
import SwiftEntryKit

final class ResultViewController: UIViewController {
    
    // MARK: - IBOutlets
    @IBOutlet weak var resultImageView: UIImageView!
    @IBOutlet weak var labelTitle: UILabel!
    @IBOutlet weak var labelResult: UILabel!
    @IBOutlet weak var labelReason: UILabel!
    @IBOutlet weak var buttonShare: UIButton!
    @IBOutlet weak var buttonBack: CustomBorderButton!
    @IBOutlet weak var buttonTakeNewTest: CustomBorderButton!
    @IBOutlet weak var buttonTryAgain: CustomBorderButton!
    
    private var confettiView: SwiftConfettiView!
    
    // MARK: - Properties
    
    var viewModel: ResultViewModel!
    var disposeBag = DisposeBag()
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupFonts()
        setupConfettiView()
        bindViewModel()

        // V261216 -- the viral referral loop.
        //
        // The student arrived through a challenge link, so this drill
        // is the one the sharer challenged them to.  When it ends:
        //
        //   * the referral is claimed, which attaches the referrer and
        //     increments their `successful_referrals`
        //   * the student is sent to the self-serve paywall, because a
        //     challenge that does not unlock anything is not worth
        //     taking
        //
        // The claim happens FIRST, so the referral is recorded even if
        // the student backs out of the paywall.
        if ReferralState.code != nil {
            claimReferralAndRouteToPaywall()
        }
    }

    /// V261216 -- claim the referral, then open the paywall.
    private func claimReferralAndRouteToPaywall() {
        guard let code = ReferralState.code else { return }

        let sectionId = ReferralState.sectionId
        let score = viewModel.result.correct

        let disposeBag = DisposeBag()
        AppUseCase()
            .claimReferral(body: ReferralClaimRequestM(code: code,
                                                       section_id: sectionId,
                                                       score: score))
            .observe(on: MainScheduler.instance)
            .subscribe(onSuccess: { [weak self] (response: ReferralClaimResponseM) in
                // The claim is done either way -- the backend is
                // idempotent, so a second claim cannot double-count.
                ReferralState.clear()
                self?.routeToPaywall()
            }, onFailure: { [weak self] (_: Error) in
                // A guest has no account to attach the referrer to, so
                // the claim cannot succeed.  The student still gets
                // the paywall -- they took the drill, they should see
                // what it unlocks.
                ReferralState.clear()
                self?.routeToPaywall()
            })
            .disposed(by: disposeBag)
    }

    /// V261216 -- push the self-serve paywall.
    ///
    /// It is the SAME screen the Home screen's promo strip opens, so
    /// the tiers and the purchase flow are identical.
    private func routeToPaywall() {
        guard let navigationController = navigationController else { return }
        let vc: InAppPurchaseViewController = StoryboardManager.getVCFromHomeSB()
        vc.viewModel = .init(useCase: InAppPurchaseUseCase(),
                             navigator: InAppPurchaseNavigator(navigationController: navigationController))
        navigationController.pushViewController(vc, animated: true)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        setupFonts()
    }
    
    deinit {
        logDeinit()
    }
    
    // MARK: - Methods
    
    private func setupConfettiView() {
        confettiView = SwiftConfettiView(frame: self.view.bounds)
        confettiView.isUserInteractionEnabled = false
        confettiView.type = .confetti
        confettiView.intensity = 0.75
        confettiView.colors = [.red, .green, .blue]
        view.addSubview(confettiView)
        view.bringSubviewToFront(confettiView)
    }
    
    private func setupFonts() {
        labelTitle.applyAppFontScaling()
        labelReason.applyAppFontScaling()
    }
    
    func bindViewModel() {
        let input = ResultViewModel.Input(firstLoadTrigger: rxViewWillAppear,
                                          buttonShareTrigger: buttonShare.rxButtonTapped,
                                          buttonTryAgainTrigger: buttonTryAgain.rxButtonTapped,
                                          buttonTakeNewTestTrigger: buttonTakeNewTest.rxButtonTapped,
                                          buttonBackToHomeTrigger: buttonBack.rxButtonTapped)
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .result
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] type in
                self?.resultImageView.image = type.image
                self?.labelResult.attributedText = type.score
                self?.labelTitle.text = type.title
                switch type {
                case .pass:
                    AudioFeedbackManager.shared.playIfEnabled(.pass)
                    // V261213 — a success haptic on the pass screen.
                    AudioFeedbackManager.shared.playHaptic(.success)
                    self?.confettiView.startConfetti()
                    self?.buttonTakeNewTest.isHidden = false
                    self?.buttonTryAgain.isHidden = true
                case .fail:
                    AudioFeedbackManager.shared.playIfEnabled(.fail)
                    self?.buttonTakeNewTest.isHidden = true
                    self?.buttonShare.isHidden = true
                    self?.labelReason.isHidden = false
                    
                    let correctPercentage = Double(type.result.correct ?? 1) / Double(type.result.total ?? 0) * 100
                    if correctPercentage <= 30 {
                        // V261213 — a warning haptic for the "Slow Down"
                        // speed bump.
                        AudioFeedbackManager.shared.playHaptic(.warning)
                        let alertVC = CustomAlertView()
                        let title = "Slow Down"
                        let buttonTitle = "OK"
                        alertVC.setupAlertView(title: title,
                                               description: "You’ve just scored under 30%. You will need to do the previous subject over again. This is to make sure you’re going through each subject with thought and care. Please think of this as a “speed bump” to slow you down.",
                                               type: .wrong(points: 0),
                                               leftButtonTitle: buttonTitle,
                                               rightButtonTitle: nil,
                                               explainationLink: nil)
                        alertVC.onOKTapped = {
                            SwiftEntryKit.dismiss()
                        }
                        let attribute = EKAttributes.createCustomAlertAttributes(isDismissable: false)
                        SwiftEntryKit.display(entry: alertVC, using: attribute)
                    }
                }
            }),
         output
            .buttonShareInvoked
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] result in
                self?.showSharingVC()
            })]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    /// V261216 — share the student's result.
    ///
    /// The old code took a RAW SCREENSHOT of this view and handed it,
    /// the title and the App Store URL straight to the activity view
    /// controller.  That meant the recipient saw the student's own
    /// status bar and the app's buttons, the screenshot went to EVERY
    /// service (including Mail, where a phone screen grab looked like
    /// a phone photo), and iMessage rendered a bare blue URL with no
    /// preview at all.
    ///
    /// Now a purpose-DRAWN card is shared instead: the student's own
    /// avatar, their rank, the level and subject, the score and a
    /// peer-challenge badge.  It is wrapped in a `UIActivityItemSource`
    /// so each service gets the right item, and the link carries
    /// `LPLinkMetadata` so Messages, Facebook and X render a real
    /// preview.
    func showSharingVC() {
        let card = makeShareCard()
        let levelSubject = shareLevelSubject()
        let score = shareScore()

        // V261216 -- the share link carries the student's own referral
        // code, so the friend who taps it is attributed to them.
        let ac = ViralShare.makeActivityViewController(card: card,
                                                      levelSubject: levelSubject,
                                                      score: score,
                                                      rankTitle: shareRankTitle(),
                                                      featureTitle: RoadTrack.current.featureTitle,
                                                      avatar: shareAvatar(),
                                                      referralCode: Storage.profileInfo?.referralCode,
                                                      sectionId: viewModel.sectionId,
                                                      scoreValue: viewModel.result.correct)
        // The share sheet must not be presented while another one is
        // up, or UIKit refuses to present it and the tap does
        // nothing.
        if presentedViewController is UIActivityViewController { return }
        present(ac, animated: true)
    }

    /// The level and subject the student just cleared.
    ///
    /// The section's name is the backend's own "Level 1 - Torts", so
    /// it is used verbatim.  A student who clears the drill without a
    /// section name (which only happens off the normal exam path)
    /// gets a generic label rather than an empty card.
    private func shareLevelSubject() -> String {
        viewModel.sectionName ?? "a Bar Exam Drill"
    }

    /// The score, e.g. "8 / 10".
    private func shareScore() -> String {
        let correct = viewModel.result.correct ?? 0
        let total = viewModel.result.total ?? 0
        return "\(correct) / \(total)"
    }

    /// The level the student just cleared.
    ///
    /// It comes from the section's own name -- "Level 3 - Torts" is
    /// level 3 -- because that is the same level the map shows for the
    /// stone the student came from.  A drill with no section name
    /// (which only happens off the normal exam path) is level 1.
    private func shareLevel() -> Int {
        guard let name = viewModel.sectionName else { return 1 }
        // "Level 3 - Torts" -> 3
        let words = name.split(whereSeparator: { $0.isWhitespace })
        // The number is the SECOND word ("Level" is the first), so the
        // search starts after it.
        guard let levelWord = words.dropFirst().first(where: { Int($0) != nil }) else { return 1 }
        return Int(levelWord) ?? 1
    }

    /// The student's rank title.
    ///
    /// It is the rank of the milestone that covers the level the
    /// student just cleared, which is the same milestone the map
    /// shows for that level.
    private func shareRankTitle() -> String {
        let track = RoadTrack.current
        return track.milestone(forLevel: shareLevel()).title
    }

    /// The student's avatar sprite for the milestone they are at.
    ///
    /// It is the milestone's ARTWORK rank, which on the Baby Bar
    /// differs from its title -- "Rising 2L / 2E" shows the Rank 2
    /// sprite -- so the rank is taken from the milestone, never from
    /// its title.
    private func shareAvatar() -> UIImage? {
        let track = RoadTrack.current
        let rank = track.milestone(forLevel: shareLevel()).rank
        return rank.image(style: Storage.resolvedAvatarStyle)
    }

    /// Draw the share card.
    private func makeShareCard() -> UIImage {
        let content = ViralShareCard.Content(avatar: shareAvatar(),
                                             rankTitle: shareRankTitle(),
                                             featureTitle: RoadTrack.current.featureTitle,
                                             levelSubject: shareLevelSubject(),
                                             score: shareScore(),
                                             challenge: "Can you hit 90% to unlock the next level?")
        return ViralShareCard.render(content)
    }
}
