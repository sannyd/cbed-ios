import RxSwift
import RxCocoa

// MARK: - Per-tab buckets (V261209)

/// The per-TAB row sets returned by the backend, bundled into one value
/// so they can travel through a single `BehaviorRelay`.
///
/// Each bucket is OPTIONAL:
///   - `nil` -> the backend does not expose this key (older than
///              V261209) -> the chip falls back to the exam-cycle cohort.
///   - `[]`  -> the backend exposes the key and the cohort is genuinely
///              empty -> the chip renders an empty list. Falling back
///              here would put every legacy MBE student on the NG
///              1-Choice / NG 2-Choice tabs.
///
/// IMPORTANT (V261209 fix): these buckets are GLOBAL cohorts, not
/// per-exam-cycle cohorts. They are a FALLBACK and a cross-check, never
/// a replacement for the selected top-row cycle cohort. Using them
/// directly is what caused the regression where tapping MBE / Essays /
/// M/PTs under the "July" cycle replaced the July cohort with a global
/// bucket, leaking Email & Zoom students into July.
///
/// The rule the client applies is always:
///     selected cycle cohort  INTERSECT  chip rule
/// where the chip rule is expressed in terms of the `is_nextgen` flag
/// that every row already carries.
struct PerTabBuckets {
    let mbe: [ScoreM]?
    let essays: [ScoreM]?
    let mpt: [ScoreM]?
    let ng1Choice: [ScoreM]?
    let ng2Choice: [ScoreM]?
    let counseling: [ScoreM]?
    let drafting: [ScoreM]?
    let spt: [ScoreM]?
    let lrpt: [ScoreM]?

    /// True when the backend speaks the V261209+ protocol, i.e. it sends
    /// the per-tab buckets AND the `is_nextgen` flag on every row.
    ///
    /// This matters because the two cases look identical on the wire
    /// otherwise: "the backend is too old to know about NextGen" and
    /// "the backend knows and the cohort is genuinely empty" both show
    /// up as no NextGen users. A modern backend must render the empty
    /// list; an old backend must keep the pre-V261209 behaviour, where
    /// every chip simply showed the whole selected cycle cohort.
    let isModernBackend: Bool

    /// The "backend does not expose any per-tab bucket" state.
    static let none = PerTabBuckets(mbe: nil, essays: nil, mpt: nil,
                                     ng1Choice: nil, ng2Choice: nil,
                                     counseling: nil, drafting: nil,
                                     spt: nil, lrpt: nil,
                                     isModernBackend: false)
}

// MARK: - Filter enums

/// Exam cycle / member-plan tab at the top of the scoreboard. The five
/// segments in the storyboard map to the cases here. As of V11.1 the
/// leftmost (and default-selected) chip is Email & Zoom; the visual
/// order in the storyboard is now:
///   .emailZoom   - leftmost (segment index 0, default-selected)
///   .july        - segment index 1
///   .feb         - segment index 2
///   .babyBarJun  - segment index 3
///   .babyBarOct  - segment index 4
enum ExamCycle {
    case july
    case feb
    case babyBarJun
    case babyBarOct
    case emailZoom
}

/// Within-cohort subject filter. The chips scroll horizontally below the
/// exam-cycle segmented control. The previously-shipped `.all` case has
/// been removed; `.mbe` is now the default (left-most chip after the
/// legacy "All" was deleted).
enum SectionFilter {
    case mbe
    case essays
    case mpt
    case ng1Choice
    case ng2Choice
    case iqsCounseling
    case iqsDrafting
    case spt
    case lrpt

    /// Human-readable label, used both as the row prefix shown after a
    /// chip selection and as a debugging tag. Matches the title set in
    /// the storyboard's chip button so the labels don't drift.
    var label: String {
        switch self {
        case .mbe:           return "MBE"
        case .essays:        return "Essays"
        case .mpt:           return "M/PTs"
        case .ng1Choice:     return "NG 1-Choice"
        case .ng2Choice:     return "NG 2-Choice"
        case .iqsCounseling: return "IQS Counseling"
        case .iqsDrafting:   return "IQS Drafting"
        case .spt:           return "SPT"
        case .lrpt:          return "LRPT"
        }
    }

    /// V11.1: chips that only make sense for students enrolled in the
    /// grading services (Email & Zoom package or Tutors-managed cohort).
    /// These chips are HIDDEN from the section chip row when the active
    /// exam cycle is a standard one (July / Feb / Baby Bar Jun / Oct)
    /// because general students don't have essays/MPTs graded and the
    /// leaderboard rows would all show count = 0.
    var isGradingOnly: Bool {
        switch self {
        case .essays, .mpt: return true
        default:            return false
        }
    }

    /// V261213.1 — chips that belong to the NextGen curriculum only.
    ///
    /// A NextGen student has no MBE chip (they never took the legacy
    /// MBE track), and a standard-jurisdiction student has no NextGen
    /// chips. This is the property that lets the Scoreboard move the
    /// active filter BACK to MBE when a student leaves NextGen, instead
    /// of leaving the list filtered by a chip that is no longer
    /// visible — which rendered the leaderboard EMPTY.
    ///
    /// NOTE: `.essays` and `.mpt` are NOT NextGen-only. They are
    /// grading-only and are governed by `isGradingOnly`; a student who
    /// leaves NextGen may still legitimately have an active grading
    /// filter.
    var isNextGenOnly: Bool {
        switch self {
        case .ng1Choice, .ng2Choice, .iqsCounseling,
             .iqsDrafting, .spt, .lrpt:
            return true
        default:
            return false
        }
    }
}

// MARK: - Input + Output

extension ScoreboardViewModel {
    struct Input {
        let firstLoadTrigger: Observable<Void>
        let viewWillAppear: Observable<Void>
        let examCycleTrigger: Observable<ExamCycle>
        let sectionFilterTrigger: Observable<SectionFilter>
        let tutorsTrigger: Observable<Void>
        /// V11.1: emitted `true` when the Tutors sheet is presented and
        /// `false` when it is dismissed. Drives whether the Essays and
        /// M/PTs grading-only chips are visible in the section chip row.
        let tutorsSheetVisibility: Observable<Bool>
    }

    struct Output {
        let data: Observable<[CommonCollectionViewSection<ScoreM>]>
        let userProfile: Observable<ProfileInfoM?>
        let isLoading: Observable<Bool>
        let error: Observable<Error>
        let tutorsTrigger: Observable<[ScoreM]>
        /// V11.1: ordered list of SectionFilter cases that should be
        /// visible in the section chip row for the current
        /// (examCycle, tutorsVisibility) tuple. The ViewController
        /// iterates this list to show/hide chips and to scroll the
        /// active chip into view.
        let availableSections: Observable<[SectionFilter]>
        /// 2026-12-09 — True when the logged-in user is on the NextGen
        /// curriculum. True when EITHER the server's derived `is_nextgen`
        /// flag is set OR the exam location is "NextGen" (the local
        /// Settings choice, which is also what the client pushes to the
        /// server).
        ///
        /// Drives the Scoreboard pill decluttering: a NextGen student
        /// does not get the Baby Bar cycles (they never sit those exams)
        /// and does not get the MBE chip (they never took the legacy MBE
        /// track); NG 1-Choice is selected instead.
        let isCurrentUserNextgen: Observable<Bool>
        /// V11.1: the currently-active section filter. Reflects the
        /// sectionFilter BehaviorRelay, which is auto-reset to MBE
        /// when the active filter becomes grading-only during a cycle
        /// change. The ViewController subscribes to keep the chip row
        /// styling in sync even when the reset happens internally.
        let selectedSection: Observable<SectionFilter>
    }
}

struct ScoreboardViewModel: ViewModel {
    let useCase: ScoreboardUseCaseType
    let navigator: ScoreboardNavigatorType

    private let errorTracker = ErrorTracker()
    private let activityIndicator = ActivityIndicator()

    /// V261213.1 — the ONE definition of "is this student NextGen?".
    ///
    /// Both the view model (for the chip rows and the data filter) and
    /// the view controller (for the chip `isHidden` state) read this,
    /// so the two layers can never disagree about the cohort.
    ///
    /// THE RULE
    ///
    ///   - If the student has EXPLICITLY picked a jurisdiction in
    ///     Settings, that choice is the source of truth:
    ///       "NextGen"    -> they ARE NextGen
    ///       anything else -> they are NOT NextGen
    ///   - If the student has NEVER touched the picker, the server's
    ///     derived `is_nextgen` flag decides, because the server may
    ///     flag a student as NextGen for reasons the local picker
    ///     cannot express.
    ///
    /// WHY NOT A PLAIN `||`
    ///
    /// The old expression was `serverSaysNextgen || locationSaysNextgen`.
    /// Once the server flag was `true` it could never go back to
    /// `false`, because:
    ///
    ///   1. `SettingViewModel.pushExamLocation` discarded the server's
    ///      response (`.map { _ in () }`), so the cached
    ///      `Storage.profileInfo?.isNextgen` never changed; and
    ///   2. the `||` made the stale `true` authoritative forever.
    ///
    /// So a student who switched "Exam location" from "NextGen" back
    /// to "California" stayed locked in the reduced NextGen Scoreboard
    /// layout until they force-quit the app.
    ///
    /// This mirrors the backend, where `is_nextgen` is STRICTLY DERIVED
    /// from `exam_location` (verified against the live API: a
    /// "California" PATCH to `/api/profile/update_info/` returns
    /// `is_nextgen=false`, and a follow-up GET agrees). The client must
    /// not latch the flag either.
    static var isUserNextgenNow: Bool {
        if let explicitLocation = Storage.explicitExamLocation {
            return explicitLocation == .nextGen
        }
        return Storage.profileInfo?.isNextgen ?? false
    }

    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        // The API returns five cohorts. Tutors are exposed via Output.tutorsTrigger
        // (independent of any filter selection) so the Tutors sheet can show them
        // regardless of which exam cycle / section the user is currently viewing.
        //
        // The "data" output is driven by (examCycle × sectionFilter):
        //   - examCycle picks which cohort (proBarJul / proBarFeb / babyBarJun / babyBarOct)
        //   - sectionFilter picks the within-cohort slice (mbé / essays / mpt / all / NextGen)

        let proBarJulData = BehaviorRelay<[ScoreM]>(value: [])
        let proBarFebData = BehaviorRelay<[ScoreM]>(value: [])
        let babyBarJunData = BehaviorRelay<[ScoreM]>(value: [])
        let babyBarOctData = BehaviorRelay<[ScoreM]>(value: [])
        // New in V11.1: Email & Zoom cohort. Excluded from member-plan
        // buckets server-side, so no risk of duplication. The Tutors modal
        // pulls its data from `tutorsRelay` below, which is a separate
        // cohort entirely (`is_tutor_for_bed=True`).
        let emailZoomData = BehaviorRelay<[ScoreM]>(value: [])

        // V261209 — per-TAB row sets from the backend.
        //
        // The backend builds these from the `User.is_nextgen` flag:
        //   mbe       - legacy MBE students (NextGen users excluded)
        //   essays    - everyone (NextGen students log integrated
        //               questions as essays)
        //   mpt       - everyone (NextGen students still take perf tests)
        //   ng1Choice - NextGen users only
        //   ng2Choice - NextGen users only
        //
        // These are EMPTY when the backend is older than V261209. The
        // `applySectionFilter` helper detects that and falls back to the
        // exam-cycle cohort, so the screen keeps working either way.
        //
        // They travel together in ONE relay because RxSwift's
        // `combineLatest` only has overloads up to 8 sources, and this
        // pipeline already spends 7 of them on the exam cycle, the
        // section filter and the 5 exam-cycle cohorts.
        let perTabData = BehaviorRelay<PerTabBuckets>(value: .none)

        // Default to `.emailZoom` — the spec asks for Email & Zoom to
        // be the first chip and the default-selected cycle on launch.
        // Both relays start at the same default so neither view nor
        // view-model has to special-case the initial render.
        let examCycle = BehaviorRelay<ExamCycle>(value: .emailZoom)
        // Default to MBE now that `.all` is gone — the user explicitly asked
        // for "the first selected chip must default to MBE".
        // 2026-12-09 — is the logged-in user on the NextGen curriculum?
        //
        // V261213.1 — the rule now lives in ONE place,
        // `ScoreboardViewModel.isUserNextgenNow`, which the view
        // controller reads too. See that property for why a plain `||`
        // of the server flag and the local choice latched the student
        // into the NextGen layout.
        let isCurrentUserNextgen = input
            .viewWillAppear
            .map { _ -> Bool in
                ScoreboardViewModel.isUserNextgenNow
            }
            .distinctUntilChanged()

        // The default chip depends on the cohort. A legacy MBE student
        // starts on MBE; a NextGen student starts on NG 1-Choice, because
        // MBE is not one of their subjects and the MBE chip is hidden
        // for them.
        //
        // The cohort is read synchronously here (it is cached in
        // `Storage`) so the FIRST render already has the right default.
        // The reactive `isCurrentUserNextgen` stream below keeps it
        // correct if the profile arrives later.
        //
        // V261213.1 — use the shared rule rather than a local `||`.
        // The old `serverFlag || (location == .nextGen)` latched the
        // student into the NextGen layout after they switched back to
        // a standard jurisdiction, because the stale server flag could
        // never be overridden.
        let isNextgenAtLaunch = ScoreboardViewModel.isUserNextgenNow

        let sectionFilter = BehaviorRelay<SectionFilter>(
            value: isNextgenAtLaunch ? .ng1Choice : .mbe)
        // V11.1: whether the Tutors sheet is currently presented. Drives
        // whether grading-only chips (Essays, M/PTs) are visible.
        let isTutorsSheetVisible = BehaviorRelay<Bool>(value: false)

        input.examCycleTrigger
            .bind(to: examCycle)
            .disposed(by: disposeBag)

        input.sectionFilterTrigger
            .bind(to: sectionFilter)
            .disposed(by: disposeBag)

        input.tutorsSheetVisibility
            .bind(to: isTutorsSheetVisible)
            .disposed(by: disposeBag)

        let userProfile = input
            .viewWillAppear
            .map { _ in Storage.profileInfo }

        let tutorsRelay = BehaviorRelay<[ScoreM]>(value: [])

        input.firstLoadTrigger
            .flatMapLatest { [useCase] _ in
                useCase.getScoreboard()
                    .trackError(errorTracker)
                    .trackActivity(activityIndicator)
                    .catchAndReturn(ScoreboardResponseM.empty)
            }
            .subscribe(onNext: { response in
                proBarJulData.accept(response.proBarJuly.sorted(by: sectionSort))
                proBarFebData.accept(response.proBarFeb.sorted(by: sectionSort))
                babyBarJunData.accept(response.babyBarJune.sorted(by: sectionSort))
                babyBarOctData.accept(response.babyBarOct.sorted(by: sectionSort))
                emailZoomData.accept(response.emailZoom)
                tutorsRelay.accept(response.tutor)
                // V261209: per-tab buckets. `perTabBucket(_:)` returns nil
                // when the backend does not expose that key, and an EMPTY
                // array when it exposes the key with no members. That
                // difference drives the fallback in `applySectionFilter`.
                perTabData.accept(PerTabBuckets(
                    mbe: response.perTabBucket("mbe"),
                    essays: response.perTabBucket("essays"),
                    mpt: response.perTabBucket("mpt"),
                    ng1Choice: response.perTabBucket("ng_1_choice"),
                    ng2Choice: response.perTabBucket("ng_2_choice"),
                    counseling: response.perTabBucket("counseling"),
                    drafting: response.perTabBucket("drafting"),
                    spt: response.perTabBucket("spt"),
                    lrpt: response.perTabBucket("lrpt"),
                    isModernBackend: response.hasPerTabBuckets
                ))
            })
            .disposed(by: disposeBag)

        // Combine cohort × section filter into the displayed list.
        //
        // V11.1 critical fix: the cohort relays (proBarJulData,
        // proBarFebData, babyBarJunData, babyBarOctData, emailZoomData)
        // MUST be included as combineLatest sources — otherwise the
        // data stream never re-emits when the API response populates
        // them on first launch. The closure that maps `cycle` →
        // `cohort.value` only runs when `combineLatest` fires; if the
        // cohort relays aren't observed, an updated cohort is read
        // inside the closure but `combineLatest` never re-runs the
        // closure, so the collection view stays empty until the user
        // triggers a cycle / section chip change.
        // V261209: the five per-tab relays are now combineLatest SOURCES
        // as well. Same reason as the cohort relays (see the note above):
        // their values are read inside the closure, so they must be
        // observed or the data stream never re-emits when they arrive.
        let data = Observable
            .combineLatest(
                examCycle,
                sectionFilter,
                proBarJulData,
                proBarFebData,
                babyBarJunData,
                babyBarOctData,
                emailZoomData,
                perTabData
            )
            .map { cycle, filter, jul, feb, bbj, bbo, ez, tabs -> [ScoreM] in
                let cohort: [ScoreM]
                switch cycle {
                case .july:        cohort = jul
                case .feb:         cohort = feb
                case .babyBarJun:  cohort = bbj
                case .babyBarOct:  cohort = bbo
                case .emailZoom:   cohort = ez
                }
                return applySectionFilter(
                    filter,
                    to: cohort,
                    mbeTab: tabs.mbe,
                    essaysTab: tabs.essays,
                    mptTab: tabs.mpt,
                    ng1ChoiceTab: tabs.ng1Choice,
                    ng2ChoiceTab: tabs.ng2Choice,
                    counselingTab: tabs.counseling,
                    draftingTab: tabs.drafting,
                    sptTab: tabs.spt,
                    lrptTab: tabs.lrpt,
                    isModernBackend: tabs.isModernBackend
                )
            }
            .map { [CommonCollectionViewSection(items: $0)] }

        // V11.1: derive the ordered list of section chips that should be
        // visible given the active exam cycle + Tutors sheet visibility.
        // The Tutors sheet is treated as "eligible for grading" — when
        // it's up, the Essays / M/PTs chips become visible so a Tutors
        // user can pivot to grading filters while reviewing a student.
        //
        // V11.1.1: Baby Bar candidates (Jun / Oct) only get access to
        // MBE drills — they don't take the NextGen curriculum and don't
        // get Essays / M/PTs graded by tutors. So when the active cycle
        // is either Baby Bar bucket, only the MBE chip is exposed.
        let availableSections = Observable
            .combineLatest(examCycle, isTutorsSheetVisible, isCurrentUserNextgen)
            .map { cycle, tutorsVisible, isNextgen -> [SectionFilter] in
                if cycle == .babyBarJun || cycle == .babyBarOct {
                    return [.mbe]
                }
                // 2026-12-09: a NextGen student never took the legacy MBE
                // track, so the MBE chip is hidden for them and the
                // NextGen pills take its place.
                let legacy: [SectionFilter] = isNextgen ? [] : [.mbe]
                if cycle == .emailZoom || tutorsVisible {
                    return legacy + [.essays, .mpt, .ng1Choice, .ng2Choice,
                                      .iqsDrafting, .iqsCounseling, .spt, .lrpt]
                }
                return legacy + [.ng1Choice, .ng2Choice,
                                 .iqsDrafting, .iqsCounseling, .spt, .lrpt]
            }
            .distinctUntilChanged { $0.map { $0.label } == $1.map { $0.label } }

        // V11.1: if the user is on a grading-only chip (Essays / M/PTs)
        // and then switches to a standard exam cycle, auto-reset back
        // to MBE so the data stream doesn't filter by an invisible chip.
        //
        // V11.1.1: also auto-reset to MBE when the user lands on either
        // Baby Bar cycle, since those only expose MBE. Without this guard,
        // tapping "Baby Bar Jun" while sitting on, say, ".ng1Choice" would
        // briefly leave the row empty (data stream filters by a hidden
        // chip and the UI shows no active chip). With the reset, the
        // row immediately renders MBE-active.
        Observable
            .combineLatest(examCycle, isTutorsSheetVisible, sectionFilter,
                           isCurrentUserNextgen)
            .subscribe(onNext: { cycle, tutorsVisible, filter, isNextgen in
                let isBabyBar = (cycle == .babyBarJun || cycle == .babyBarOct)
                if isBabyBar && filter != .mbe {
                    sectionFilter.accept(.mbe)
                    return
                }
                let eligible = (cycle == .emailZoom) || tutorsVisible
                if !eligible && filter.isGradingOnly {
                    sectionFilter.accept(.mbe)
                    return
                }
                // 2026-12-09: a NextGen student has no MBE chip, so if
                // MBE is active when we learn they are NextGen, move
                // them to NG 1-Choice. Otherwise the data stream would
                // filter by a chip that is not visible.
                if isNextgen && filter == .mbe {
                    sectionFilter.accept(.ng1Choice)
                    return
                }
                // V261213.1 — the MIRROR of the rule above: a student who
                // LEAVES NextGen (picks a standard jurisdiction) must
                // come back to the MBE chip, because the NextGen chips
                // are the ones that go away for them.
                //
                // Without this the active filter stayed on `.ng1Choice`
                // (or another NextGen-only chip) after the switch, so
                // the data stream filtered by a chip that is no longer
                // visible and the list came back EMPTY -- the second
                // half of the "stuck in the NextGen layout" bug.
                if !isNextgen && filter != .mbe && filter.isNextGenOnly {
                    sectionFilter.accept(.mbe)
                }
            })
            .disposed(by: disposeBag)

        // Fire tutorsTrigger each time the user taps the Tutors button.
        let tutorsTriggerStream = input.tutorsTrigger
            .withLatestFrom(tutorsRelay)

        return Output(
            data: data,
            userProfile: userProfile.asObservable(),
            isLoading: activityIndicator.asObservable(),
            error: errorTracker.asObservable(),
            tutorsTrigger: tutorsTriggerStream,
            availableSections: availableSections,
            isCurrentUserNextgen: isCurrentUserNextgen,
            selectedSection: sectionFilter.asObservable()
        )
    }

    // MARK: - Helpers

    /// Place users with `lastSectionName` set at the top of the leaderboard.
    private let sectionSort: (ScoreM, ScoreM) -> Bool = { a, b in
        (a.lastSectionName != nil && b.lastSectionName == nil)
    }

    /// Apply a within-cohort SectionFilter. The API response only carries
    /// `lastSectionName` per user (e.g. "Level 7 - Property"), so a strict
    /// section-tag filter is approximate — we use it as a hint to scope
    /// the leaderboard view. With `.all`, the full cohort is returned.
    ///
    /// Each non-`.all` filter now also populates `ScoreM.displayText` so
    /// the cell can render the right-side label with a context prefix
    /// (e.g. "MBE: Level 7 - Property"). For `.all`, `displayText` stays
    /// nil and the cell falls back to `lastSectionName` with the level
    /// color helper — the original ship behavior.
    private func applySectionFilter(_ filter: SectionFilter, to cohort: [ScoreM]) -> [ScoreM] {
        applySectionFilter(filter, to: cohort, mbeTab: nil, essaysTab: nil,
                           mptTab: nil, ng1ChoiceTab: nil, ng2ChoiceTab: nil,
                           counselingTab: nil, draftingTab: nil,
                           sptTab: nil, lrptTab: nil, isModernBackend: false)
    }

    /// V261209 — the chip rule, applied ON TOP of the selected exam-cycle
    /// cohort.
    ///
    /// THE RULE (never anything else):
    ///
    ///     rows = selected cycle cohort  INTERSECT  chip rule
    ///
    /// The top row of the scoreboard picks the COHORT (Email & Zoom,
    /// July, Feb, Baby Bar Jun, Baby Bar Oct). The second row picks the
    /// SUBJECT (MBE, Essays, M/PTs, and the six NextGen pills). The
    /// subject never replaces the cohort — it only narrows it.
    ///
    /// Chip rules:
    ///
    ///   MBE          -> cohort MINUS is_nextgen users. A NextGen student
    ///                  never took the legacy MBE track, so an MBE level
    ///                  on their row is meaningless.
    ///   Essays       -> the whole cohort. NextGen students log their
    ///                  integrated questions as essays.
    ///   M/PTs        -> the whole cohort. NextGen students still complete
    ///                  performance tests.
    ///   NG 1-Choice  -> ONLY is_nextgen users.
    ///   NG 2-Choice  -> ONLY is_nextgen users.
    ///   IQS Counseling -> ONLY is_nextgen users.
    ///   IQS Drafting   -> ONLY is_nextgen users.
    ///   SPT            -> ONLY is_nextgen users.
    ///   LRPT           -> ONLY is_nextgen users.
    ///
    /// The six NextGen pills are NextGen-only by construction: legacy MBE
    /// students do not take the NextGen curriculum, so they would only
    /// clutter those leaderboards.
    ///
    /// WHY THIS IS AN INTERSECTION AND NOT A BUCKET LOOKUP:
    /// the backend's per-tab buckets are GLOBAL cohorts. Looking a bucket
    /// up directly REPLACED the selected cycle cohort with a global one,
    /// which is exactly the regression where tapping MBE / Essays / M/PTs
    /// under "July" leaked Email & Zoom students into July. Intersecting
    /// with the selected cohort cannot leak, by construction.
    ///
    /// WHY THE `is_nextgen` FLAG AND NOT THE BACKEND BUCKETS:
    /// every row already carries `is_nextgen`, so the rule can be applied
    /// without a second network request and without waiting for a bucket
    /// to arrive. The backend buckets remain as the FALLBACK for a
    /// backend older than V261209 (see `perTabBucket` below).
    private func applySectionFilter(
        _ filter: SectionFilter,
        to cohort: [ScoreM],
        mbeTab: [ScoreM]?,
        essaysTab: [ScoreM]?,
        mptTab: [ScoreM]?,
        ng1ChoiceTab: [ScoreM]?,
        ng2ChoiceTab: [ScoreM]?,
        counselingTab: [ScoreM]?,
        draftingTab: [ScoreM]?,
        sptTab: [ScoreM]?,
        lrptTab: [ScoreM]?,
        isModernBackend: Bool
    ) -> [ScoreM] {
        // 1. Narrow the selected cycle cohort by the chip's NextGen rule.
        //
        // `.mbe` drops NextGen users; `.essays` and `.mpt` keep everyone;
        // the six NextGen pills keep ONLY NextGen users.
        let nextgenOnly: Bool
        let excludeNextgen: Bool

        switch filter {
        case .mbe:
            nextgenOnly = false
            excludeNextgen = true
        case .essays, .mpt:
            nextgenOnly = false
            excludeNextgen = false
        case .ng1Choice, .ng2Choice, .iqsCounseling, .iqsDrafting, .spt, .lrpt:
            nextgenOnly = true
            excludeNextgen = false
        }

        var rows: [ScoreM]
        if nextgenOnly {
            rows = cohort.filter { $0.isNextgen }
        } else if excludeNextgen {
            rows = cohort.filter { !$0.isNextgen }
        } else {
            rows = cohort
        }

        // 2. BACKWARD COMPATIBILITY with a pre-V261209 backend.
        //
        //    An old backend does not send `is_nextgen` on its rows, so
        //    every row decodes with `isNextgen == false`. Applying the
        //    NextGen rule to it would hide every NextGen student from
        //    the MBE chip and show nobody at all on the NextGen pills.
        //
        //    So: when the backend is NOT modern, the chip rule is not
        //    applied at all and the row set is the selected cycle cohort
        //    exactly as it was before V261209. That is the pre-V261209
        //    behaviour and it is safe, because the old backend also has
        //    no NextGen concept to violate.
        //
        //    When the backend IS modern, the chip rule above already
        //    produced the correct answer. A modern backend that returns
        //    an empty cohort means "this cohort has no members" and must
        //    render as an empty list.
        //
        //    The backend's per-tab buckets are GLOBAL cohorts and are
        //    deliberately NOT used to refill an empty result. Substituting
        //    a global bucket here is exactly what leaked Email & Zoom
        //    students into July, and it would leak the NextGen student
        //    into every cycle's NextGen pills.
        if !isModernBackend {
            rows = cohort
        }

        // 3. Apply the per-chip display text (right-hand label).
        return applyDisplayText(for: filter, to: rows)
    }

    /// V261209 — the per-chip right-hand label.
    ///
    /// Split out of `applySectionFilter` so the row SELECTION (which is
    /// the cohort intersection) and the row LABEL (which is per chip)
    /// stay independent.
    private func applyDisplayText(for filter: SectionFilter, to rows: [ScoreM]) -> [ScoreM] {
        switch filter {
        case .mbe:
            // MBE section: the scoring API returns `lastSectionName` like
            // "Level 7 - Property", which is exactly the user's MBE level.
            return rows
                .map { score -> ScoreM in
                    var copy = score
                    copy.isEssay = false
                    copy.isMpt = false
                    // V11.1: prefix stripped — the chip itself already names
                    // the filter, so showing "MBE: Level 7 - Property" was
                    // redundant. Display only the level text.
                    copy.displayText = score.lastSectionName ?? "Not started"
                    return copy
                }
        case .essays:
            return rows
                .map { score -> ScoreM in
                    var copy = score
                    copy.isEssay = true
                    copy.isMpt = false
                    copy.displayText = nil
                    return copy
                }
                .sorted { $0.essaysCount > $1.essaysCount }
        case .mpt:
            return rows
                .map { score -> ScoreM in
                    var copy = score
                    copy.isEssay = false
                    copy.isMpt = true
                    copy.displayText = nil
                    return copy
                }
                .sorted { $0.mptCount > $1.mptCount }
        case .ng1Choice:
            // V11.1: backend now exposes the resolved Section.name via
            // `current_ng_mcq_1_choice_section_name` (e.g. "Level 1 - 1 Choice MCQ").
            // Prefer that so each row shows the actual NextGen curriculum
            // title instead of falling back to the user's MBE level.
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentNgMcq1ChoiceSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        case .ng2Choice:
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentNgMcq2ChoiceSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        case .iqsCounseling:
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentCounselingSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        case .iqsDrafting:
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentDraftingSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        case .spt:
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentNgSptSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        case .lrpt:
            return rows.map { score -> ScoreM in
                var copy = score
                copy.isEssay = false
                copy.isMpt = false
                copy.displayText = score.currentNgLrptSectionName
                    ?? score.lastSectionName
                    ?? "Not started"
                return copy
            }
        }
    }

    // V11.1: legacy local hint generator. The backend now resolves
    // section names directly (`current_<section>_name`), so this is
    // kept only as a defensive fallback for users whose FK row points
    // at a section the iOS app cannot otherwise name (shouldn't happen
    // in practice — Section.title and Section.name are populated).
    private static func nextGenSectionHint(for id: Int?, prefix: String) -> String? {
        guard let id = id else { return nil }
        let suffix = id % 100
        guard suffix >= 1 else { return nil }
        let padded = suffix < 10 ? "0\(suffix)" : "\(suffix)"
        return "\(prefix) \(padded)"
    }
}

// MARK: - Empty placeholder

extension ScoreboardResponseM {
    static var empty: ScoreboardResponseM {
        ScoreboardResponseM(
            babyBarJune: [],
            babyBarOct: [],
            proBarFeb: [],
            proBarJuly: [],
            emailZoom: [],
            tutor: []
        )
    }
}
