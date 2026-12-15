//
//  LevelViewModel.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import RxSwift
import RxCocoa

// MARK: Input + Output
extension LevelViewModel {
    struct Input {
        let firstLoadTrigger: Observable<Void>
        let viewWillAppear: Observable<Void>
        let levelTapped: Observable<LevelM>
        let searchViewTapped: Observable<LevelM>
        let unlockViewTapped: Observable<Void>
    }
    
    struct Output {
        let levels: Driver<[CommonCollectionViewSection<LevelM>]>
        let userProfile: Observable<ProfileInfoM?>
        let isReloading: Driver<Bool>
        let isLoading: Driver<Bool>
        let error: Driver<Error>
    }
}

struct LevelViewModel: ViewModel {
    let useCase: LevelUseCaseType
    let navigator: LevelNavigatorType
    
    private let errorTracker = ErrorTracker()
    private let activityIndicator = ActivityIndicator()
    private let loadindIndicator = ActivityIndicator()
    
    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        let levels = input
            .firstLoadTrigger
            .flatMapLatest(fetchAllLevels)
            .map { items -> [LevelM] in
                if !IsEnableLogin {
                    if let currentMembership = CurrentMembershipType {
                        // V261215 -- a guest whose exam has been sat is
                        // Free, so they lose the paid level list.
                        let plan = MembershipExpiryService.effectivePlan(
                            plan: MembershipExpiryService.plan(for: currentMembership)
                        )
                        switch plan {
                        case .proBarFeb,
                             .proBarJul:
                            return items
                        case .babybarJun,
                             .babybarOct:
                            return items.filter { $0.id != 10 }
                        case .free:
                            let freeIDs: [Int] = Storage.examLocation == .mpre
                                ? [8, 17]
                                : [8]
                            return items.filter { freeIDs.contains($0.id) }
                        }
                    } else {
                        // V11.1: MPRE Drills (17) is restricted to the
                        // .mpre exam location. Show Free Essay (8)
                        // always; show MPRE Drills only when the user
                        // has explicitly selected the MPRE jurisdiction.
                        let freeIDs: [Int] = Storage.examLocation == .mpre
                            ? [8, 17]
                            : [8]
                        return items.filter { freeIDs.contains($0.id) }
                    }
                } else {
                    return items
                }
            }
        
        let userProfile = input
            .viewWillAppear
            .map { _ in Storage.profileInfo }
        
        let filterLevel = input
            .viewWillAppear
            .withLatestFrom(levels)
            .map { filteredHomeLevels(from: $0) }

        input
            .levelTapped
            .withLatestFrom(Observable.combineLatest(input.levelTapped, levels))
            .asDriverOnErrorJustComplete()
            .drive(onNext: { level, levels in
                if level.id == 19 { // MEE MCQ Drill Nested Level
                    navigator.pushToNestedLevel(levels: filterNestedLevels(levels), parentLevel: level)
                } else {
                    navigator.pushToSectionsVC(level: level)
                }
            })
            .disposed(by: disposeBag)
        
        input
            .searchViewTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: navigator.pushToSearchVC(level:))
            .disposed(by: disposeBag)
        
        input
            .unlockViewTapped
            .asDriverOnErrorJustComplete()
            .drive(onNext: navigator.pushToInAppPurchaseVC)
            .disposed(by: disposeBag)
        
        let levelsOutput = Driver.merge(levels.map { filteredHomeLevels(from: $0) }.asDriver(onErrorJustReturn: []),
                                        filterLevel.asDriver(onErrorJustReturn: []))
            .map { [CommonCollectionViewSection(items: $0)] }
        return Output(levels: levelsOutput,
                      userProfile: userProfile,
                      isReloading: activityIndicator.asDriver(),
                      isLoading: loadindIndicator.asDriver(),
                      error: errorTracker.asDriver())
    }
    
    func fetchAllLevels() -> Observable<[LevelM]> {
        return self.useCase
            .getAllLevels()
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
            .catch { _ in
                return .never()
            }
    }
    
    private func filterNestedLevels(_ levels: [LevelM]) -> [LevelM] {
        let ids = [21, 22, 23, 24, 25, 26, 27, 28] // Agency Partnerships Corps Conflicts Fam-Law Trusts Wills Sec-Trans
        return levels.filter { ids.contains($0.id) }
    }

    /// Whether the student is a Baby Bar student, as the view model
    /// decides it.
    ///
    /// V261215 -- a test seam.  The harness needs to assert the
    /// CA-Essay rule against the LIVE view model -- not only against
    /// the pure filter -- so this exposes the same decision the Home
    /// screen makes.
    var isBabyBarStudentForTest: Bool { isBabyBarStudent }

    private func filteredHomeLevels(from levels: [LevelM]) -> [LevelM] {
        LevelViewModel.filterHomeLevels(from: levels,
                                        isBabyBarStudent: isBabyBarStudent,
                                        canShowMixedMBESets: canShowMixedMBESets,
                                        allowedIDs: Storage.examLocation.allowLevelIDs)
    }

    /// The pure level-list filter.
    ///
    /// V261215 -- the CA Essay Drills (9) are for the California
    /// Bar, so a Baby Bar student never sees them.  The Baby Bar
    /// (FYLSX) is 3 MBE subjects and essays; there is no California
    /// essay component in it at all.
    ///
    /// The level list is built from the BACKEND's list, and the
    /// California exam location's `allowLevelIDs` still contains 9,
    /// so it has to be removed here.
    ///
    /// It is `static` and takes its inputs as arguments so the
    /// runtime harness can assert the rule directly, rather than
    /// inferring it from a rendered screen.
    static func filterHomeLevels(from levels: [LevelM],
                                  isBabyBarStudent: Bool,
                                  canShowMixedMBESets: Bool,
                                  allowedIDs: [Int]) -> [LevelM] {
        var filteredLevels = levels.filter { allowedIDs.contains($0.id) }

        if !canShowMixedMBESets {
            filteredLevels.removeAll { $0.id == 40 }
        }

        if isBabyBarStudent {
            filteredLevels.removeAll { $0.id == 9 }
        }
        
        if allowedIDs.contains(40), canShowMixedMBESets, !filteredLevels.contains(where: { $0.id == 40 }) {
            filteredLevels.insert(LevelM(id: 40, name: "Mixed MBE Sets"),
                                  at: filteredLevels.firstIndex(where: { $0.id == 5 }).map { $0 + 1 } ?? filteredLevels.count)
        }
        
        return filteredLevels
    }

    /// Whether the student is on the California Baby Bar.
    ///
    /// Logged in, it is their membership plan; a guest, it is the
    /// in-app purchase they made.  Both are checked, because the
    /// guest path has no `Storage.profileInfo` at all.
    private var isBabyBarStudent: Bool {
        LevelViewModel.isBabyBarStudentForTest
    }

    /// Whether the student is on the California Baby Bar.
    ///
    /// Logged in, it is their membership plan; a guest, it is the
    /// in-app purchase they made.  Both are checked, because the
    /// guest path has no `Storage.profileInfo` at all.
    ///
    /// V261215 -- the EFFECTIVE plan: a Baby Bar student whose exam
    /// has been sat is Free, and a Free student is not a Baby Bar
    /// student.
    ///
    /// It is `static` so the runtime harness can assert the rule
    /// directly against the live app state.
    static var isBabyBarStudentForTest: Bool {
        if IsEnableLogin {
            guard let profile = Storage.profileInfo else { return false }
            switch MembershipExpiryService.effectivePlan(plan: profile.memberPlan,
                                                         isTutor: profile.isTutor || profile.isEmailZoom) {
            case .babybarJun, .babybarOct:
                return true
            default:
                return false
            }
        }
        switch CurrentMembershipType {
        case .BabyBarJun, .BabyBarOct:
            return true
        default:
            return false
        }
    }

    private var canShowMixedMBESets: Bool {
        if IsEnableLogin {
            guard let profile = Storage.profileInfo else { return false }
            switch MembershipExpiryService.effectivePlan(plan: profile.memberPlan,
                                                         isTutor: profile.isTutor || profile.isEmailZoom) {
            case .proBarFeb, .proBarJul:
                return true
            default:
                return false
            }
        }

        switch CurrentMembershipType {
        case .ProBarFeb, .ProBarJul:
            return true
        default:
            return false
        }
    }

    private func fetchSectionDetailByID(id: Int) -> Observable<SectionDetailM> {
        return self.useCase
            .getSectionByID(id: id)
            .trackError(errorTracker)
            .trackActivity(loadindIndicator)
            .catch { _ in
                return .never()
            }
    }
}
