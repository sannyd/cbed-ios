//
//  RoadToEsquireViewModel.swift
//  CBED
//
//  V261215 — drives the "Road to Esquire" map.
//
//  DATA SOURCE
//
//  Everything comes from the app's EXISTING endpoints:
//
//    GET /sections/?level=<id>   -> the track's sections, each with
//                                   `is_available`
//    GET /sections/<id>/          -> that section's `last_result`
//                                   (only fetched for the final
//                                   section, to detect "all done")
//
//  WHICH LEVEL
//
//  The track decides the level id:
//    * Standard Bar  -> level 5,  MBE Level Drills (56 sections)
//    * Baby Bar      -> level 5,  filtered to Contracts / Crim Law /
//                                 Torts (21 sections)
//    * NextGen UBE   -> level 29, NG 1-Choice MCQ (7 sections)
//
//  No backend change is required.
//

import Foundation
import RxSwift
import RxCocoa

// MARK: - Input + Output

extension RoadToEsquireViewModel {
    struct Input {
        let firstLoadTrigger: Observable<Void>
        let viewWillAppear: Observable<Void>
        let stoneTapped: Observable<RoadStone>
        let avatarStyleTapped: Observable<Void>
    }

    struct Output {
        let progress: Driver<RoadProgress>
        let avatarStyle: Driver<AvatarStyle>
        let needsAvatarPicker: Driver<Bool>
        let error: Driver<Error>
    }
}

// MARK: - View model

struct RoadToEsquireViewModel: ViewModel {
    let useCase: SectionsUseCaseType
    let navigator: RoadToEsquireNavigatorType

    private let errorTracker = ErrorTracker()
    private let activityIndicator = ActivityIndicator()

    /// Which bar the student is sitting.
    ///
    /// It is read at fetch time rather than captured once, so a
    /// student who switches exam location or membership sees the
    /// right road on the next load.
    private var track: RoadTrack { RoadTrack.current }

    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        let reload = Observable.merge(input.firstLoadTrigger,
                                      input.viewWillAppear)
            .flatMapLatest { [self] _ -> Observable<RoadProgress> in
                return self.fetchRoad()
                    .catch { _ in .empty() }
            }
            .share(replay: 1)

        // A stone tap launches that section's drill.
        input
            .stoneTapped
            .flatMapLatest { [self] stone -> Observable<RoadStone> in
                return self.launchDrill(for: stone)
                    .asObservable()
                    .catch { _ in .empty() }
            }
            .subscribe(onNext: { [self] stone in
                self.navigator.openSection(stone)
            })
            .disposed(by: disposeBag)

        let avatarStyle = Observable
            .merge(
                input.firstLoadTrigger.map { Storage.resolvedAvatarStyle },
                input.viewWillAppear.map { Storage.resolvedAvatarStyle },
                NotificationCenter.default.rx
                    .notification(.RoadToEsquireAvatarStyleChanged)
                    .map { _ in Storage.resolvedAvatarStyle }
            )
            .distinctUntilChanged()
            .asDriver(onErrorJustReturn: Storage.resolvedAvatarStyle)

        let needsAvatarPicker = Observable
            .merge(input.firstLoadTrigger.mapToVoid(),
                    input.viewWillAppear.mapToVoid())
            .map { Storage.avatarStyle == nil }
            .distinctUntilChanged()
            .asDriver(onErrorJustReturn: false)

        return Output(progress: reload.asDriver(onErrorJustReturn: RoadProgression.makeRoad(sections: [],
                                                                                            completedSectionIDs: [],
                                                                                            track: RoadTrack.current)),
                      avatarStyle: avatarStyle,
                      needsAvatarPicker: needsAvatarPicker,
                      error: errorTracker.asDriver())
    }

    // MARK: - Fetching

    /// Fetch the road.
    private func fetchRoad() -> Observable<RoadProgress> {
        return RoadProgressLoader(useCase: useCase, track: track)
            .load()
            .asObservable()
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
    }

    // MARK: - Launching

    /// Fetch the section's full detail so the drill can be launched.
    private func launchDrill(for stone: RoadStone) -> Single<RoadStone> {
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        return useCase
            .getSectionByID(id: stone.sectionID)
            .map { detail in
                RoadProgression.recordCompletion(of: stone,
                                                 grade: RoadProgression.grade(from: detail.lastResult),
                                                 stonesPerZone: track.stonesPerLevel)
                return stone
            }
    }
}

// MARK: - Helpers

extension RoadProgression {
    /// The grade from a section's `last_result`, as a fraction (0...1).
    static func grade(from lastResult: LastResultM?) -> Double? {
        guard let lastResult,
              let correct = lastResult.correct,
              let total = lastResult.total,
              total > 0 else { return nil }
        return Double(correct) / Double(total)
    }

    /// Record that the student has just passed a section.
    ///
    /// The celebration fires when the newly completed stone is the
    /// LAST of its zone — i.e. the student has finished a whole level
    /// and earned the next rank.  How many stones a level holds
    /// depends on the track (8 / 3 / 1).
    static func recordCompletion(of stone: RoadStone,
                                 grade: Double?,
                                 stonesPerZone: Int = RoadProgress.stonesPerZone) {
        guard let grade, grade >= passingThreshold else { return }
        // The last stone of a LEVEL is the one that earns the next
        // rank.  How many stones a level holds depends on the track:
        // 8 for the standard track, 3 for the Baby Bar, 1 for NextGen.
        guard stonesPerZone > 0, stone.order % stonesPerZone == 0 else { return }
        Storage.pendingRoadZoneCelebration = stone.zoneIndex
    }
}
