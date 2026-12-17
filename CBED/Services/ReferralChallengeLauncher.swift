//
//  ReferralChallengeLauncher.swift
//  CBED
//
//  V261216 -- launching the CHALLENGE drill straight from a link.
//
//  When a student taps a shared challenge link, the app is opened
//  with `/challenge/<code>`.  This file is what happens next:
//
//    1. The code (and the section the sharer's drill came from) are
//       persisted, so they survive the app being killed.
//    2. The referenced section is fetched from the backend.
//    3. The student is pushed STRAIGHT into that drill -- no section
//       list, no level screen, no tapping around.
//    4. When the drill is finished, the referral is claimed.
//
//  The drill is the sharer's own drill -- the same Level 1 section
//  with its 10 questions -- so "can you beat that?" is a question
//  with a real answer.
//
//  If the section cannot be fetched, or the student is not signed in,
//  nothing is pushed and nothing is claimed: the student simply lands
//  on the normal Home screen.  A broken link must never strand
//  someone on a blank screen.
//

import UIKit
import RxSwift

/// The referral loop's challenge drill.
enum ReferralChallengeLauncher {

    /// The Level 1 MBE level's id.
    ///
    /// The challenge drill is a Level 1 drill, so the exam screen's
    /// level-dependent behaviour (the 90% unlock rule, the retry
    /// scoring) is the MBE one.  It is 5 on the backend.
    static let mbeLevelId = 5

    /// Store an incoming challenge link.
    ///
    /// It is called from `SceneDelegate` the moment the link arrives,
    /// so the code survives the app being killed before the student
    /// has signed in.
    @discardableResult
    static func store(_ parsed: (code: String, sectionId: Int?, score: Int?)) -> Bool {
        ReferralState.code = parsed.code
        if let sectionId = parsed.sectionId {
            ReferralState.sectionId = sectionId
        }
        if let score = parsed.score {
            ReferralState.score = score
        }
        return true
    }

    /// Handle an incoming URL.
    ///
    /// It returns true when the URL was a challenge link, so the
    /// caller knows it was handled.
    @discardableResult
    static func handle(url: URL) -> Bool {
        guard let parsed = ReferralService.parse(url) else { return false }
        return store(parsed)
    }

    /// Launch the challenge drill, if there is one pending.
    ///
    /// It is called once the app has settled (the root view
    /// controller is up and the student is signed in), because the
    /// drill needs a navigation stack to push onto and a token to
    /// fetch the section with.
    static func launchIfPending(from viewController: UIViewController,
                                useCase: SectionDetailUseCaseType = SectionDetailUseCase()) {
        guard ReferralState.code != nil else { return }
        guard hasAccessToken else { return }

        // Which section to open.
        //
        // The link carries the sharer's section id when there was
        // one.  When it does not, the app falls back to the student's
        // own current Level 1 section, which is the drill they would
        // be doing anyway.
        guard let sectionId = ReferralState.sectionId ?? currentLevelOneSectionId() else { return }

        fetchSection(id: sectionId, useCase: useCase) { [weak viewController] result in
            guard let viewController else { return }
            switch result {
            case .success(let sectionDetail):
                pushExam(sectionDetail: sectionDetail, from: viewController)
            case .failure:
                // The link could not be honoured.  Clear it so the
                // student is not left with a pending challenge that
                // never resolves, and let them carry on normally.
                Log.e("Referral challenge: could not load section \\(sectionId)")
                ReferralState.clear()
            }
        }
    }

    /// Fetch a section by id.
    private static func fetchSection(id: Int,
                                     useCase: SectionDetailUseCaseType,
                                     completion: @escaping (Result<SectionDetailM, Error>) -> Void) {
        let disposeBag = DisposeBag()
        useCase.getSectionByID(id: id)
            .subscribe(onSuccess: { completion(.success($0)) },
                       onFailure: { completion(.failure($0)) })
            .disposed(by: disposeBag)
    }

    /// Push the exam straight onto the stack.
    private static func pushExam(sectionDetail: SectionDetailM,
                                 from viewController: UIViewController) {
        guard let navigationController = viewController.navigationController else { return }

        let examVC: ExamViewController = StoryboardManager.getVCFromHomeSB()
        examVC.viewModel = .init(useCase: ExamUseCase(),
                                 navigator: ExamNavigator(navigationController: navigationController),
                                 sectionDetail: sectionDetail,
                                 level: LevelM(id: mbeLevelId, name: "Level 1"),
                                 customTimeLimitMinutes: nil)
        navigationController.pushViewController(examVC, animated: true)
    }

    /// The student's own current Level 1 section.
    ///
    /// It is the fallback when the shared link carries no section id.
    private static func currentLevelOneSectionId() -> Int? {
        Storage.profileInfo?.currentMixedMbeSection
    }
}
