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

    /// V261215 — add the Road to Esquire banner and pin it between the
    /// search field and the level list.
    ///
    /// The banner is inserted INTO the existing vertical stack (the one
    /// that already holds the search field and the collection view), so
    /// the stack owns the layout. Pinning it over the collection view
    /// instead would cover the first level card.
    private func setupRoadBanner() {
        roadBanner.onTap = { [weak self] in
            self?.presentRoadToEsquire()
        }

        guard let stack = searchView.superview as? UIStackView else {
            return
        }

        // Index 0 is the search view; the banner goes directly below it.
        let index = stack.arrangedSubviews.firstIndex(of: searchView).map { $0 + 1 } ?? 0
        stack.insertArrangedSubview(roadBanner, at: index)
        roadBanner.snp.makeConstraints { make in
            make.height.equalTo(66)
        }
    }

    /// V261215 — refresh the banner's avatar and progress.
    ///
    /// The banner uses the SAME loader as the map screen, so the two
    /// can never disagree about how far the student has got.
    private func refreshRoadBanner() {
        RoadProgressLoader(useCase: SectionsUseCase())
            .load()
            .subscribe(onSuccess: { [weak self] progress in
                self?.roadBanner.configure(progress: progress,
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
        navigationController?.navigationBar.isHidden = true

        searchView.isHidden = !IsEnableLogin
        updateSearchTitle()

        // V261215 — refresh the Road to Esquire banner every time Home
        // appears, so the progress is current after a drill.
        refreshRoadBanner()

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
                
                switch profile.memberPlan {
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
            guard let memberPlan = Storage.profileInfo?.memberPlan else {
                return false
            }
            return memberPlan != .free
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
