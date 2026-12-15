//
//  LevelViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import UIKit
import RxSwift
import RxCocoa
import SnapKit

final class LevelViewController: UIViewController {
    
    // MARK: - IBOutlets
    @IBOutlet weak var gradientView: UIView!
    @IBOutlet weak var containerView: UIView!
    @IBOutlet weak var gradientViewHeight: NSLayoutConstraint!
    @IBOutlet weak var searchView: UIView!
    @IBOutlet weak var searchTitleLabel: UILabel!
    @IBOutlet weak var unlockView: UIView!
    
    // MARK: - Properties
    
    var viewModel: LevelViewModel!
    var disposeBag = DisposeBag()
    
    private var collectionView: CommonCollectionView<CommonCollectionViewSection<LevelM>, LevelCell>!
    private var hasShownMPRESubscriberWarning = false

    /// V261215 — the "Road to Esquire" progress banner, pinned above
    /// the level list.
    private let roadBanner = RoadToEsquireBannerView()
    private let roadBannerDisposeBag = DisposeBag()
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        searchView.isUserInteractionEnabled = true

        setupCollectionView()
        setupGradientView()
        setupRoadBanner()
        bindViewModel()
        
        searchView.setCornerRadius(radius: 20)
        updateSearchTitle()
    }

    /// V261215 — add the Road to Esquire banner and pin it above the
    /// level list.
    ///
    /// V261215 FIX: the banner never appeared on device because this
    /// method looked for the WRONG container.
    ///
    /// The old code did:
    ///
    ///     guard let stack = searchView.superview as? UIStackView
    ///
    /// but in `Home.storyboard` the search view (`PZK-vt-x6n`) is a
    /// plain `UIView` sitting DIRECTLY in the scene's root view — its
    /// superview is a `UIView`, never a `UIStackView`. The cast
    /// therefore always failed, the guard returned early, and the
    /// banner was never added to ANY hierarchy. That is why nothing
    /// appeared on device even though the code looked correct.
    ///
    /// The real vertical container is the scene's root stack
    /// (`zPP-vO-nRl`), whose arranged subviews are `containerView`
    /// (the level list) and `unlockView` (the bottom promo strip).
    /// The banner goes in as the FIRST arranged subview, which puts it
    /// directly under the gradient header and above the level list.
    ///
    /// The container is found by WALKING the hierarchy rather than by
    /// a hard-coded view id, so a storyboard re-layout cannot silently
    /// break it again: the first vertical stack that already contains
    /// `containerView` is the one that owns the level list.
    private func setupRoadBanner() {
        roadBanner.onTap = { [weak self] in
            self?.presentRoadToEsquire()
        }

        guard let stack = view.findLevelStackView(containing: containerView) else {
            // Do NOT fail silently: log it, because a missing banner
            // is invisible in the UI and would be mistaken for a data
            // problem.
            print("[RoadToEsquire] ERROR: could not find the Home level stack view; the banner will not be shown")
            return
        }

        // Insert at the TOP so the banner sits between the gradient
        // header and the first level card.
        stack.insertArrangedSubview(roadBanner, at: 0)
        roadBanner.snp.makeConstraints { make in
            make.height.equalTo(66)
        }

        // V261215 FIX: the banner must be VISIBLE IMMEDIATELY, with
        // the default `.neutral` silhouette, before (and even if) the
        // `/sections/?level=5` request comes back. Previously the
        // banner was only configured from the async loader's success
        // handler, so it rendered empty until the network answered and
        // stayed empty forever if the request failed.
        roadBanner.configure(progress: RoadProgress.empty, style: Storage.resolvedAvatarStyle)
    }

    /// V261215 — refresh the banner's avatar and progress.
    ///
    /// The banner uses the SAME loader as the map screen, so the two
    /// can never disagree about how far the student has got.
    private func refreshRoadBanner() {
        // The loader reads the track the student is on, so the banner
        // shows the right total: X/56 (standard), X/21 (Baby Bar) or
        // X/7 (NextGen UBE).
        RoadProgressLoader(useCase: SectionsUseCase(), track: RoadTrack.current)
            .load()
            .subscribe(onSuccess: { [weak self] progress in
                self?.roadBanner.configure(progress: progress,
                                           style: Storage.resolvedAvatarStyle)
            }, onFailure: { [weak self] error in
                // V261215 — the banner is VISIBLE from the moment it is
                // added, so a failed request must not leave a stale or
                // empty banner on screen: fall back to the zero road.
                //
                // Before this, the banner was only ever configured from
                // the SUCCESS handler, so a failed (or unauthenticated)
                // request left it showing whatever it had — nothing.
                print("[RoadToEsquire] banner load failed: \(error)")
                self?.roadBanner.configure(progress: RoadProgress.empty,
                                           style: Storage.resolvedAvatarStyle)
            })
            .disposed(by: roadBannerDisposeBag)
    }

    /// V261215 — open the Road to Esquire map.
    private func presentRoadToEsquire() {
        let navigator = RoadToEsquireNavigator(navigationController: navigationController ?? UINavigationController(),
                                              useCase: SectionsUseCase())
        navigator.openRoadToEsquire()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // V261215 — hide the nav bar through the navigation
        // controller's API and WITHOUT animation.
        //
        // Setting `navigationBar.isHidden` directly desynchronises the
        // controller's internal state, and animating the change can
        // race with the tab bar's own tab-switch transition: an
        // interrupted animation leaves the navigation controller with a
        // `transitionCoordinator` that never clears, and UIKit then
        // IGNORES every subsequent pop. That is what made the Edit
        // Profile back arrow look dead.
        navigationController?.setNavigationBarHidden(true, animated: false)

        searchView.isHidden = !IsEnableLogin
        updateSearchTitle()

        // V261215 — refresh the Road to Esquire banner every time Home
        // appears, so the progress is current after a drill.
        refreshRoadBanner()

        // V261215 — the avatar style can change in Settings while Home
        // is off screen, so re-render the banner with the current
        // style on every appearance.
        roadBanner.setStyle(Storage.resolvedAvatarStyle)

        // V11.1.11: force the level collection view to lay out its
        // (already-rendered) cells before appearing. Without this, the
        // very first cold-launch of Home screen shows the upper half of
        // each floating circular badge clipped until the user pulls-to-
        // refresh — by which point the next layout pass has settled
        // the frames. Doing it here guarantees frames are computed
        // before the cells appear on screen, so the badge renders in
        // full on the very first paint.
        collectionView.layoutIfNeeded()

        if !IsEnableLogin {
            if CurrentMembershipType == nil {
                unlockView.isHidden = false
            } else {
                unlockView.isHidden = true
            }
        } else {
            if let userProfile = Storage.profileInfo {
                if userProfile.memberPlan == .free {
                    unlockView.isHidden = false
                } else {
                    unlockView.isHidden = true
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentMPRESubscriberWarningIfNeeded()
        firePendingLevelUpCelebrationIfNeeded()
    }
    
    /// V261213 — fire the level-up celebration.
    ///
    /// The exam records a pending celebration when a section is graded
    /// >= 90% (the backend's own unlock threshold). The unlock itself
    /// lives on the server, so this screen is where the student actually
    /// SEES the newly unlocked content -- which makes it the right place
    /// to celebrate.
    private func firePendingLevelUpCelebrationIfNeeded() {
        guard let pendingLevelID = Storage.pendingLevelUpLevelID else {
            return
        }
        
        // Only celebrate if the level that was just unlocked is one of the
        // levels this screen is actually showing.
        guard displayedLevelIDs.contains(pendingLevelID) else {
            return
        }
        
        // Clear it first so a re-render cannot double-fire.
        Storage.pendingLevelUpLevelID = nil
        
        AudioFeedbackManager.shared.playIfEnabled(.levelUp)
        AudioFeedbackManager.shared.playHaptic(.success)
        burstConfetti(colors: [.systemRed, .systemGreen, .systemBlue,
                               .systemYellow, .systemPurple],
                      intensity: 1.0)
    }
    
    /// The ids of the levels currently rendered in the collection view.
    private var displayedLevelIDs: Set<Int> = []
    
    deinit {
        logDeinit()
    }
    
    // MARK: - Methods
    
    func bindViewModel() {
        let pullToRefreshTrigger = collectionView
            .refreshControl!
            .rx
            .controlEvent(.valueChanged)
            .asObservable()
        
        let viewWillAppear = rx
            .sentMessage(#selector(UIViewController.viewWillAppear))
            .mapToVoid()
        
        let purchaseSuccessfulTrigger = NotificationCenter.default.rx
            .notification(.PurchaseSuccessful)
            .mapToVoid()
        
        let input = LevelViewModel.Input(firstLoadTrigger: Observable.merge(pullToRefreshTrigger,
                                                                            purchaseSuccessfulTrigger,
                                                                            rxViewWillAppear),
                                         viewWillAppear: viewWillAppear,
                                         levelTapped: collectionView.rxModelSelected(),
                                         searchViewTapped: searchView.rxGestureTapped.map { LevelM(id: Storage.examLocation.searchLevelID, name: nil) },
                                         unlockViewTapped: unlockView.rxGestureTapped)
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .levels
            .do(onNext: { [weak self] sections in
                // V261213 — remember which levels are on screen so the
                // level-up celebration can tell whether the level that
                // was just unlocked is one of them.
                self?.displayedLevelIDs = Set(sections.flatMap { section in
                    section.items.map { $0.id }
                })
            })
            .drive(collectionView.rx.items(dataSource: collectionView.rxDatasource)),
         output
            .isReloading
            .drive(onNext: { [weak self] isLoading in
                if isLoading {
                    self?.collectionView.refreshControl?.beginRefreshing()
                } else {
                    self?.collectionView.refreshControl?.endRefreshing()
                }
            }),
         output
            .isLoading
            .drive(LoadingIndicatorView.rx.isAnimating),
        output
            .userProfile
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] profile in
                guard let profile = profile, IsEnableLogin else {
                    return
                }
                
                // V261215 -- the EFFECTIVE plan: a student whose
                // exam has been sat is Free again, so the "unlock"
                // prompt comes back.
                switch MembershipExpiryService.effectivePlan(plan: profile.memberPlan,
                                                              isTutor: profile.isTutor || profile.isEmailZoom) {
                case .free:
                    self?.unlockView.isHidden = false
                default:
                    self?.unlockView.isHidden = true
                }
                self?.presentMPRESubscriberWarningIfNeeded()
            })]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    private func setupCollectionView() {
        collectionView = CommonCollectionView<CommonCollectionViewSection<LevelM>, LevelCell>(lineSpacing: 30)
        collectionView.contentInset = .init(top: 20, left: 0, bottom: 30, right: 0)
        containerView.addSubview(collectionView)
        collectionView.snp.makeConstraints { $0.edges.equalTo(containerView.snp.edges) }
    }
    
    private func setupGradientView() {
        let layer = gradientView.layer as! CAGradientLayer
        layer.startPoint = .init(x: 0.5, y: 0)
        layer.endPoint = .init(x: 0.5, y: 1)
        layer.colors = [#colorLiteral(red: 0.1607843137, green: 0.3568627451, blue: 0.8784313725, alpha: 1).cgColor, #colorLiteral(red: 0.5058823529, green: 0.2078431373, blue: 0.8862745098, alpha: 1).cgColor]
        
        gradientView.roundCorners([.layerMinXMaxYCorner,
                                   .layerMaxXMaxYCorner], radius: 50)
    }

    private func updateSearchTitle() {
        searchTitleLabel.text = Storage.examLocation.homeSearchTitle
    }

    private func presentMPRESubscriberWarningIfNeeded() {
        guard Storage.examLocation == .mpre,
              isCurrentUserSubscriber,
              !hasShownMPRESubscriberWarning,
              presentedViewController == nil else {
            return
        }

        hasShownMPRESubscriberWarning = true
        let alert = UIAlertController(title: "MPRE Materials",
                                      message: "If you are a subscriber and are only seeing MPRE materials, please go to Settings to update your jurisdiction to your correct exam location.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private var isCurrentUserSubscriber: Bool {
        if IsEnableLogin {
            // V261215 -- the EFFECTIVE plan, so a student whose
            // exam has been sat is treated as Free.
            guard let profile = Storage.profileInfo else {
                return false
            }
            let plan = MembershipExpiryService.effectivePlan(plan: profile.memberPlan,
                                                             isTutor: profile.isTutor || profile.isEmailZoom)
            return plan != .free
        }

        return CurrentMembershipType != nil
    }
}

class GradientBackgroundView: UIView {
    // Enables more convenient access to layer
    var gradientLayer: CAGradientLayer {
        return layer as! CAGradientLayer
    }
    
    override open class var layerClass: AnyClass {
        return CAGradientLayer.classForCoder()
    }
}

// MARK: - V261215: view tree helpers

private extension UIView {
    /// Find the vertical stack that owns `target`.
    ///
    /// V261215 — used to place the Road to Esquire banner on the Home
    /// screen. The Home scene's root view holds a vertical stack whose
    /// arranged subviews are the level list and the bottom promo strip.
    /// Finding it by CONTENT (does this stack contain the level list?)
    /// rather than by a hard-coded storyboard view id means a
    /// storyboard re-layout cannot silently break the banner again.
    func findLevelStackView(containing target: UIView) -> UIStackView? {
        // Breadth-first: prefer the SHALLOWEST stack that contains the
        // target, because the deeper stacks here are the row stacks
        // inside each level card.
        var queue: [UIView] = [self]
        var best: UIStackView?

        while !queue.isEmpty {
            let current = queue.removeFirst()

            if let stack = current as? UIStackView,
               stack.axis == .vertical,
               stack.arrangedSubviews.contains(target),
               best == nil {
                best = stack
            }

            queue.append(contentsOf: current.subviews)
        }

        return best
    }
}
