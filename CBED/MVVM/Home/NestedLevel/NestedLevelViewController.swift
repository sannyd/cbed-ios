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

final class NestedLevelViewController: UIViewController {
    
    // MARK: - IBOutlets
    @IBOutlet weak var gradientView: UIView!
    @IBOutlet weak var containerView: UIView!
    @IBOutlet weak var gradientViewHeight: NSLayoutConstraint!
    @IBOutlet weak var labelTitle: UILabel!
    @IBOutlet weak var buttonBack: UIButton!
    // MARK: - Properties
    
    var viewModel: NestedLevelViewModel!
    var disposeBag = DisposeBag()
    
    private var collectionView: CommonCollectionView<CommonCollectionViewSection<LevelM>, LevelCell>!
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()

        setupCollectionView()
        bindViewModel()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // V261215 — hide via the navigation controller's API, without
        // animation, so it cannot race with the tab-switch transition.
        navigationController?.setNavigationBarHidden(true, animated: false)
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        firePendingLevelUpCelebrationIfNeeded()
    }
    
    /// V261213 — fire the level-up celebration.
    ///
    /// The exam records a pending celebration when a section is graded
    /// >= 90% (the backend's own unlock threshold). The nested level
    /// screen is where the student SEES the newly unlocked drills, so
    /// that is where the fanfare and confetti belong.
    private func firePendingLevelUpCelebrationIfNeeded() {
        guard let pendingLevelID = Storage.pendingLevelUpLevelID else {
            return
        }
        
        // Only celebrate if the level that was just unlocked is one of the
        // nested levels this screen is showing.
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
        let viewWillAppear = rx
            .sentMessage(#selector(UIViewController.viewWillAppear))
            .mapToVoid()
        
        let input = NestedLevelViewModel.Input(firstLoadTrigger: Observable.merge(rxViewWillAppear),
                                               viewWillAppear: viewWillAppear,
                                               levelTapped: collectionView.rxModelSelected())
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
         buttonBack
            .rxButtonTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                self?.navigationController?.popViewController(animated: true)
            }),
         output.title
            .drive(onNext: { [weak self] title in
                self?.labelTitle.text = title
            })
        ]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    private func setupCollectionView() {
        collectionView = CommonCollectionView<CommonCollectionViewSection<LevelM>, LevelCell>(lineSpacing: 30)
        collectionView.contentInset = .init(top: 20, left: 0, bottom: 30, right: 0)
        containerView.addSubview(collectionView)
        collectionView.snp.makeConstraints { $0.edges.equalTo(containerView.snp.edges) }
    }
}
