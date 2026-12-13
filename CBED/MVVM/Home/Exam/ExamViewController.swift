//
//  ExamViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 17/06/2021.
//

import UIKit
import RxSwift
import RxCocoa
import FirebaseAnalytics

final class ExamViewController: UIViewController, UICollectionViewDelegateFlowLayout {
    
    // MARK: - IBOutlets
    @IBOutlet weak var labelTitle: UILabel!
    @IBOutlet weak var labelSubtitle: UILabel!
    @IBOutlet weak var labelQuestion: UILabel!
    @IBOutlet weak var containerView: UIView!
    @IBOutlet weak var buttonBack: UIButton!
    @IBOutlet weak var scrollView: UIScrollView!
    @IBOutlet weak var labelTime: UILabel!
    @IBOutlet weak var buttonCheckAnswer: CustomBorderButton!
    @IBOutlet weak var buttonEliminateAnswer: CustomBorderButton!
    
    // MARK: - Properties
    
    var viewModel: ExamViewModel!
    var disposeBag = DisposeBag()
    
    private var collectionView: AnswerCollectionView2<CommonCollectionViewSection<SelectableAnswer>, AnswerCell>!
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.contentInset = .init(top: 16, left: 0, bottom: 0, right: 0)
        setupFont()
        setupCollectionView()
        bindViewModel()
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
        setupFont()
        collectionView?.reloadData()
    }
    
    deinit {
        logDeinit()
    }
    
    // MARK: - Methods
    
    func bindViewModel() {
        let input = ExamViewModel.Input(firstLoadTrigger: rxViewWillAppear,
                                        answerTapped: collectionView.rxItemSelected(),
                                        checkAnswerTapped: buttonCheckAnswer.rxButtonTapped,
                                        buttonEliminateAnswerTapped: buttonEliminateAnswer.rxButtonTapped)
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .answers
            .asDriverOnErrorJustComplete()
            .drive(collectionView.rx.items(dataSource: collectionView.rxDatasource)),
        output
            .currentQuestion
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] question in
                self?.labelQuestion.text = question.content
            }),
        output
            .navigationTitle
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] title in
                self?.labelTitle.text = title
            }),
        output
            .numberOfQuestions
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] title in
                self?.labelSubtitle.text = title
            }),
        output
            .timerText
            .asDriver(onErrorJustReturn: "N/A")
            .drive(onNext: { [weak self] text in
                self?.labelTime.text = text
            }),
        buttonBack
            .rxButtonTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                self?.navigationController?.popViewController(animated: true)
            }),
        output
            .scrollToTopInvoked
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] _ in
                self?.scrollView.setContentOffset(.zero, animated: true)
            }),
         output
            .isDisableCheckAnswer
            .asDriverOnErrorJustComplete()
            .drive(buttonCheckAnswer.rx.isEnabled),
        output
            .isLoading
            .asDriverOnErrorJustComplete()
            .drive(LoadingIndicatorView.rx.isAnimating),
        output
            .error
            .asDriverOnErrorJustComplete()
            .drive(errorBinding),
         output
            .answerEvaluated
            .asDriverOnErrorJustComplete()
            .drive(onNext: { [weak self] result in
                self?.handleAnswerEvaluated(result)
            }),
         output
            .eliminateButtonTitle
            .asDriverOnErrorJustComplete()
            .drive(buttonEliminateAnswer.rx.title())
        ]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    // MARK: - Answer feedback (V261213)
    
    /// React to a graded answer.
    ///
    /// - Correct: float a "+1" badge over the answer area, and a
    ///   "Nx STREAK!" badge once the student is on a run of 3+.
    /// - Partial: float a "+N" badge in amber.
    /// - Wrong: shake the answer card horizontally.
    private func handleAnswerEvaluated(_ result: QuestionEvaluationResult) {
        switch result.type {
        case .correct(let points):
            showFloatingBadge(text: "+\(points)",
                              tint: UIColor.systemGreen)
            if result.streak >= 3 {
                showFloatingBadge(text: "\(result.streak)x STREAK!",
                                  tint: UIColor.systemOrange)
            }
        case .partial(let points):
            showFloatingBadge(text: "+\(points)",
                              tint: UIColor.systemOrange)
        case .wrong:
            containerView.shakeHorizontally()
        }
    }
    
    /// Float a badge over the answer area and remove it when done.
    private func showFloatingBadge(text: String, tint: UIColor) {
        let badge = FloatingBadgeView()
        badge.configure(text: text, tint: tint)
        badge.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(badge)
        containerView.bringSubviewToFront(badge)

        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            badge.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 24),
            badge.heightAnchor.constraint(equalToConstant: 40),
        ])

        badge.floatUpAndFade { [weak badge] in
            badge?.removeFromSuperview()
        }
    }
    
    private func setupCollectionView() {
        collectionView = AnswerCollectionView2(lineSpacing: 14)
        collectionView.isScrollEnabled = false
        collectionView.contentInset = .init(top: 0,
                                            left: 0,
                                            bottom: 0,
                                            right: 0)
        containerView.addSubview(collectionView)
        collectionView.snp.makeConstraints { $0.edges.equalTo(containerView.snp.edges) }
    }
    
    private func setupFont() {
        labelTitle.applyAppFontScaling()
        labelSubtitle.applyAppFontScaling()
        labelTime.applyAppFontScaling()
        labelQuestion.scaledFont(style: .body)
    }
}
