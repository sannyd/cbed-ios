//
//  RoadToEsquireNavigator.swift
//  CBED
//
//  V261215 — navigation for the "Road to Esquire" map.
//
//  Launching a stone means opening THAT section's drill. The map only
//  knows the section id, so the navigator fetches the section's detail
//  and pushes the exam exactly the way the Sections screen does.
//

import UIKit
import RxSwift

protocol RoadToEsquireNavigatorType {
    /// Open the drill for a stepping-stone.
    func openSection(_ stone: RoadStone)
    /// Open the map itself (used by the Home banner).
    func openRoadToEsquire()
    /// V261216 — open the paywall.
    ///
    /// A Free student who taps a LOCKED stone or a LOCKED rank card
    /// lands here, so the locked content has a next step.
    func openPaywall()
}

final class RoadToEsquireNavigator: RoadToEsquireNavigatorType {

    unowned let navigationController: UINavigationController
    let useCase: SectionsUseCaseType

    /// The navigator is a CLASS so it can own a `DisposeBag`.
    ///
    /// A struct's `DisposeBag` is deallocated with the struct, which
    /// would cancel the in-flight section fetch the moment the
    /// navigator goes out of scope — and the fetch's whole job is to
    /// push the exam screen.
    private let disposeBag = DisposeBag()

    init(navigationController: UINavigationController,
         useCase: SectionsUseCaseType) {
        self.navigationController = navigationController
        self.useCase = useCase
    }

    func openSection(_ stone: RoadStone) {
        guard hasAccessToken else { return }

        useCase
            .getSectionByID(id: stone.sectionID)
            .subscribe(onSuccess: { [weak self] detail in
                guard let self else { return }
                self.pushExam(for: detail)
            })
            .disposed(by: disposeBag)
    }

    /// V261216 — push the paywall.
    ///
    /// It is the SAME self-serve screen the Home screen's promo strip
    /// opens, so the tiers, the StoreKit products and the purchase
    /// flow are identical -- a student is never shown a different,
    /// smaller offer because they came from the map.
    func openPaywall() {
        let vc: InAppPurchaseViewController = StoryboardManager.getVCFromHomeSB()
        vc.viewModel = .init(useCase: InAppPurchaseUseCase(),
                             navigator: InAppPurchaseNavigator(navigationController: navigationController))
        navigationController.pushViewController(vc, animated: true)
    }

    func openRoadToEsquire() {
        let vc = RoadToEsquireViewController()
        vc.viewModel = .init(useCase: useCase,
                             navigator: RoadToEsquireNavigator(navigationController: navigationController,
                                                             useCase: useCase))
        navigationController.pushViewController(vc, animated: true)
    }

    private func pushExam(for detail: SectionDetailM) {
        // A section with no questions is a video / PDF drill, which
        // opens in the preview web view instead of the exam.
        if (detail.questions ?? []).isEmpty {
            if let url = detail.youtubeUrls?.first {
                let preview = StoryboardManager.instancePreviewWebViewVC()
                preview.viewModel = .init(useCase: PreviewWebViewUseCase(),
                                          navigator: PreviewWebViewNavigator(),
                                          usefulLinkURL: url)
                navigationController.pushViewController(preview, animated: true)
            }
            return
        }

        // The exam is launched from the level the stone came from, so
        // a Baby Bar or NextGen stone opens the right bank.
        let track = RoadTrack.current
        let level = LevelM(id: track.levelID, name: track.levelName)
        let examVC: ExamViewController = StoryboardManager.getVCFromHomeSB()
        examVC.viewModel = .init(useCase: ExamUseCase(),
                                 navigator: ExamNavigator(navigationController: navigationController),
                                 sectionDetail: detail,
                                 level: level,
                                 customTimeLimitMinutes: nil)
        navigationController.pushViewController(examVC, animated: true)
    }

}
