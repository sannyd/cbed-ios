//
//  RoadToEsquireModel.swift
//  CBED
//
//  V261215 — the "Road to Esquire" progression model.
//
//  The road is the MBE Level Drills bank (`level_id = 5`): 56 sections,
//  ordered 1...56, which the backend groups into 7 levels of 8 subject
//  sections each:
//
//      zone 1  -> Level 1  (Torts, Contracts, Crim Law, Crim Pro,
//                          Con Law, Civ Pro, Evidence, Property)
//      zone 2  -> Level 2
//      ...
//      zone 7  -> Level 7
//
//  COMPLETION
//
//  The backend advances a student's section pointer only when a section
//  is graded >= 90%, and the section list's `is_available` flag is
//  computed as `section.order <= user.current_mbe_section.order`. So the
//  set of AVAILABLE sections is the set the student has already earned
//  access to.
//
//  The one section that is available but not yet completed is the
//  student's CURRENT section — the one they are working on right now.
//  So:
//
//      completedCount = max(0, availableCount - 1)
//
//  except for the very last section: once section 56 itself is passed
//  the pointer cannot advance past it, so `availableCount` stays at 56
//  while the student has actually completed all 56. The backend's own
//  result for that section tells us the difference.
//
//  This all reads from the EXISTING `/sections/?level=5` response and
//  the EXISTING per-section `last_result`. No backend change is needed.
//

import UIKit
import RxSwift

// MARK: - Avatar style

/// The student's chosen avatar silhouette.
///
/// Purely cosmetic: it changes which of the 21 generated silhouettes is
/// shown. It never changes any grade, unlock, or progression rule.
enum AvatarStyle: String, CaseIterable {
    case feminine
    case masculine
    case neutral

    var displayName: String {
        switch self {
        case .feminine: return "Feminine"
        case .masculine: return "Masculine"
        case .neutral:   return "Neutral"
        }
    }
}

// MARK: - Rank

/// The seven ranks along the road.
///
/// A rank is earned by completing a whole ZONE (8 sections). The rank
/// shown is the one the student has EARNED; the avatar shown on the
/// next (active) stone is the rank they are WORKING TOWARD.
enum RoadRank: Int, CaseIterable {
    case firstYearStudent = 0
    case summerAssociate
    case lawGraduate
    case barCandidate
    case barExaminee
    case swornInAttorney
    case esquire

    var title: String {
        switch self {
        case .firstYearStudent: return "1L Student"
        case .summerAssociate:  return "Summer Associate"
        case .lawGraduate:       return "Law Graduate"
        case .barCandidate:      return "Bar Candidate"
        case .barExaminee:       return "Bar Examinee"
        case .swornInAttorney:   return "Sworn-In Attorney"
        case .esquire:           return "Powerhouse Attorney"
        }
    }

    /// The rank's position along the road, 1...7.
    ///
    /// The raw value is 0-based (it is the zone index), but every
    /// user-facing string says "Rank 1" through "Rank 7".
    var ordinal: Int { rawValue + 1 }

    /// The gear this rank unlocks.
    ///
    /// Shown in the character showcase so the student can see what a
    /// rank is worth before they reach it.
    var gear: [String] {
        switch self {
        case .firstYearStudent:
            return ["Casebook & first-year notes",
                    "Contracts, Torts & Criminal Law drills",
                    "Your first 8 MBE sections complete"]
        case .summerAssociate:
            return ["Summer associate pay stub",
                    "Clerk's file folder",
                    "8 more MBE subjects unlocked"]
        case .lawGraduate:
            return ["Diploma folder",
                    "Bar prep binder",
                    "16 MBE sections complete"]
        case .barCandidate:
            return ["Bar card application",
                    "Practice exam folders",
                    "24 MBE sections complete"]
        case .barExaminee:
            return ["Strategies & tactics outline",
                    "MBE study schedule",
                    "32 MBE sections complete"]
        case .swornInAttorney:
            return ["Certificate of good standing",
                    "Sworn-in robe",
                    "40 MBE sections complete"]
        case .esquire:
            return ["Powerhouse attorney sign",
                    "Bar admission certificate",
                    "All 56 MBE sections complete"]
        }
    }

    /// The asset name for this rank in the given style.
    ///
    /// e.g. `avatar_feminine_bar_examinee`
    ///
    /// The slug comes from the rank's CASE, never from `title`.  The
    /// title is a user-facing string and it changes (Rank 7 was
    /// "Esquire" and is now "Powerhouse Attorney"), but the asset
    /// FILENAMES do not.  Deriving the slug from the title broke the
    /// artwork the moment the title changed.
    func assetName(style: AvatarStyle) -> String {
        let slug: String
        switch self {
        case .firstYearStudent: slug = "1l_student"
        case .summerAssociate:  slug = "summer_associate"
        case .lawGraduate:       slug = "law_graduate"
        case .barCandidate:      slug = "bar_candidate"
        case .barExaminee:       slug = "bar_examinee"
        case .swornInAttorney:   slug = "sworn_in_attorney"
        case .esquire:           slug = "esquire"
        }
        return "avatar_\(style.rawValue)_\(slug)"
    }

    func image(style: AvatarStyle) -> UIImage? {
        UIImage(named: assetName(style: style))
    }
}

// MARK: - Zone

/// One of the seven 8-section zones.
struct RoadZone {
    let index: Int          // 0...6
    let level: Int          // 1...7
    let rank: RoadRank      // the rank earned by completing this zone
    let stones: [RoadStone] // exactly 8
}

extension RoadZone {
    /// The backend level id for the MBE Level Drills bank.
    static let mbeLevelID = 5
}

// MARK: - Stone

/// One stepping-stone on the path.
struct RoadStone {
    /// 1...56 — the section's `order` in the MBE Level Drills bank.
    let order: Int
    /// The backend section id, used to launch the drill.
    let sectionID: Int
    /// The section's display name, e.g. "Level 1 - Torts".
    let name: String
    /// The zone this stone belongs to (0...6).
    let zoneIndex: Int
    /// The rank this stone's ZONE belongs to.
    ///
    /// Stones 1...8 are Rank 1 (1L Student), 9...16 are Rank 2
    /// (Summer Associate), and so on up to 49...56 which are Rank 7
    /// (Powerhouse Attorney). The artwork shown on a stone is the rank
    /// of the ZONE the stone is in, NOT the rank the student has
    /// earned overall.
    var rank: RoadRank {
        RoadRank(rawValue: zoneIndex) ?? .firstYearStudent
    }
    /// Whether the student has completed this stone.
    let isCompleted: Bool
    /// Whether this is the student's current (next) stone.
    let isActive: Bool
    /// Whether the stone is unlocked (available) but not yet completed.
    var isUnlocked: Bool { isCompleted || isActive }
}

// MARK: - Progress

/// The computed state of the road.
struct RoadProgress {
    /// The 56 stones, in order.
    let stones: [RoadStone]
    /// The 7 zones.
    let zones: [RoadZone]
    /// How many stones are completed (0...56).
    let completedCount: Int
    /// The rank the student has earned.
    let earnedRank: RoadRank
    /// The rank the student is working toward.
    let targetRank: RoadRank

    /// The rank of the ZONE the student is currently working in.
    ///
    /// V261215 — the banner used `targetRank`, which is the rank the
    /// student is working TOWARD: one PAST the zone they are in.  At
    /// 1/56 the student is in Level 1 (Rank 1, 1L Student) but the
    /// banner said "Summer Associate" (Rank 2).  The map screen uses
    /// the ZONE's rank, so the banner now does too, and the two
    /// agree.
    var currentZoneRank: RoadRank {
        guard let active = activeStone else { return earnedRank }
        return active.rank
    }

    static let totalStones = 56
    static let stonesPerZone = 8

    /// V261215 — the zero state.
    ///
    /// The banner must render BEFORE the `/sections/?level=5` request
    /// comes back, and it must still render if that request FAILS. An
    /// empty road gives the banner a valid `0/56` progress, the first
    /// rank, and a valid active stone, so the view never has to guard
    /// against a missing progress object.
    static let empty = RoadProgress(stones: [],
                                    zones: [],
                                    completedCount: 0,
                                    earnedRank: .firstYearStudent,
                                    targetRank: .firstYearStudent)

    /// The stone the student is currently on.
    var activeStone: RoadStone? {
        stones.first(where: { $0.isActive })
    }

    /// Whether a zone's rank is unlocked for the student.
    ///
    /// A zone is unlocked when the student has FINISHED it, and also
    /// when they are CURRENTLY WORKING IN it — the level they are
    /// studying right now is not locked. Everything after that stays
    /// locked until they reach it.
    ///
    /// At 1/56 the student is working in Level 1, so Level 1's badge
    /// is unlocked and Levels 2...7 are locked.
    func isZoneUnlocked(_ zone: RoadZone) -> Bool {
        if zone.stones.allSatisfy({ $0.isCompleted }) { return true }
        return zone.stones.contains { $0.isActive }
    }

    /// Whether a rank is unlocked for the student.
    func isRankUnlocked(_ rank: RoadRank) -> Bool {
        guard let zone = zones.first(where: { $0.rank == rank }) else { return false }
        return isZoneUnlocked(zone)
    }

    /// Every rank the student has unlocked.
    ///
    /// This is the SET the character showcase reads, so a rank's
    /// unlocked state comes from the student's PROGRESS and never
    /// from whichever rank the showcase was opened on.
    var unlockedRanks: Set<RoadRank> {
        Set(RoadRank.allCases.filter { isRankUnlocked($0) })
    }

    var progressFraction: CGFloat {
        guard Self.totalStones > 0 else { return 0 }
        return CGFloat(completedCount) / CGFloat(Self.totalStones)
    }

    /// Whether the whole road is done.
    var isComplete: Bool { completedCount >= Self.totalStones }

    /// Whether the student just finished a whole zone, i.e. the stone
    /// they completed was the 8th of its zone.
    ///
    /// `newlyCompletedOrder` is the `order` of the section they just
    /// passed; it is `nil` when nothing new was completed.
    func didCompleteZone(newlyCompletedOrder: Int?) -> Bool {
        guard let order = newlyCompletedOrder else { return false }
        return order % Self.stonesPerZone == 0
    }
}

// MARK: - Progression

/// Builds the road from the data the app already fetches.
enum RoadProgression {

    /// The backend's passing threshold for a section.
    ///
    /// This is the SAME threshold the backend uses to advance the
    /// section pointer (`result.grade >= 90` in `save_result`), so the
    /// app and the server agree on what "completed" means.
    static let passingThreshold = 0.9

    /// Build the road from the MBE Level Drills section list.
    ///
    /// - Parameters:
    ///   - sections: the section rows for `level = 5`, each carrying
    ///     `id`, `name`, `order` and `is_available`.
    ///   - completedSectionIDs: the ids of sections the student has
    ///     already passed (grade >= 90%).
    ///   - totalSections: the number of sections in the bank. Defaults
    ///     to 56.
    static func makeRoad(sections: [RoadSectionFact],
                         completedSectionIDs: Set<Int>,
                         totalSections: Int = RoadProgress.totalStones) -> RoadProgress {
        let ordered = sections
            .sorted { $0.order < $1.order }
            .prefix(totalSections)

        // `availableCount` is the number of sections the backend has
        // unlocked for this student. The last one is the section they
        // are CURRENTLY working on, so it is not yet completed --
        // unless it is the very last section of the bank, in which case
        // the pointer cannot advance past it and the student may have
        // passed it already.
        let availableCount = ordered.filter { $0.isAvailable }.count

        var completedCount = max(0, availableCount - 1)

        // If the FINAL section has been passed, the student has done
        // all of them -- the pointer has nowhere left to advance to.
        if let last = ordered.last,
           last.isAvailable,
           completedSectionIDs.contains(last.id) {
            completedCount = totalSections
        }

        let activeOrder = min(completedCount + 1, totalSections)

        let stones: [RoadStone] = ordered.enumerated().map { index, section in
            let order = index + 1
            let isCompleted = completedSectionIDs.contains(section.id)
                || order <= completedCount
            // The road's final state has NO incomplete stone, so nothing
            // would be active and the map would pulse nothing. The last
            // stone stays the active one so the student can still see
            // (and re-run) the section that completed the road.
            let isActive = isCompleted
                ? (completedCount >= totalSections && order == totalSections)
                : (order == activeOrder)
            return RoadStone(order: order,
                             sectionID: section.id,
                             name: section.name ?? "Section \(order)",
                             zoneIndex: (order - 1) / RoadProgress.stonesPerZone,
                             isCompleted: isCompleted,
                             isActive: isActive)
        }

        let zones: [RoadZone] = (0..<7).map { zoneIndex in
            let zoneStones = stones.filter { $0.zoneIndex == zoneIndex }
            return RoadZone(index: zoneIndex,
                            level: zoneIndex + 1,
                            rank: RoadRank(rawValue: zoneIndex) ?? .firstYearStudent,
                            stones: zoneStones)
        }

        // The earned rank is the number of COMPLETED ZONES.
        //
        // With 8 stones per zone, completing 0 stones earns rank 0
        // (1L Student), completing 8 earns rank 1 (Summer Associate),
        // and so on. `completedCount / 8` is the zone count, which is
        // also the rank index.
        let earnedIndex = min(completedCount / RoadProgress.stonesPerZone,
                              RoadRank.allCases.count - 1)
        let earnedRank = RoadRank(rawValue: earnedIndex) ?? .firstYearStudent

        // The student is working toward the NEXT rank, except when the
        // road is finished.
        let targetIndex = min(earnedIndex + 1, RoadRank.allCases.count - 1)
        let targetRank = RoadRank(rawValue: targetIndex) ?? .esquire

        return RoadProgress(stones: stones,
                            zones: zones,
                            completedCount: completedCount,
                            earnedRank: earnedRank,
                            targetRank: targetRank)
    }
}

// MARK: - Section fact

/// The minimal fact about a section that the road needs.
///
/// This is a local value type so the progression logic does not depend
/// on the network response model.
struct RoadSectionFact {
    let id: Int
    let name: String?
    let order: Int
    let isAvailable: Bool
    /// The student's best grade on this section, if any.
    let grade: Double?
    /// Whether the student has passed this section (grade >= 90%).
    var isPassed: Bool? {
        guard let grade else { return nil }
        return grade >= RoadProgression.passingThreshold
    }
}


// MARK: - Loader

/// Fetches the road from the app's EXISTING endpoints.
///
/// Both the Home banner and the map screen use this, so the two can
/// never disagree about the student's progress.
final class RoadProgressLoader {

    private let useCase: SectionsUseCaseType
    private let levelID: Int

    init(useCase: SectionsUseCaseType, levelID: Int = RoadZone.mbeLevelID) {
        self.useCase = useCase
        self.levelID = levelID
    }

    /// Load the road.
    ///
    /// - Returns: the computed road, or `nil` when the student is not
    ///   signed in (guest mode has no progress to show).
    func load() -> Single<RoadProgress> {
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        let request = SearchSectionRequestM(search: "",
                                            level: "\(levelID)",
                                            limit: 100,
                                            offset: 0)

        return useCase
            .searchSection(request: request)
            .flatMap { response -> Single<RoadProgress> in
                let facts = response.results.map { result -> RoadSectionFact in
                    RoadSectionFact(id: result.id,
                                    name: result.name,
                                    order: result.order ?? Int.max,
                                    isAvailable: result.isAvailable ?? false,
                                    grade: nil)
                }

                let availableCount = facts.filter { $0.isAvailable }.count

                // Only when the student has unlocked ALL 56 does the
                // count need the final section's own result: the
                // pointer cannot advance past section 56, so
                // `availableCount` stays at 56 whether or not they
                // have passed the last one.
                guard availableCount >= RoadProgress.totalStones,
                      let last = facts.sorted(by: { $0.order < $1.order }).last else {
                    return .just(RoadProgression.makeRoad(sections: facts,
                                                         completedSectionIDs: []))
                }

                return self.useCase
                    .getSectionByID(id: last.id)
                    .map { detail -> RoadProgress in
                        let grade = RoadProgression.grade(from: detail.lastResult)
                        let passed = (grade ?? 0) >= RoadProgression.passingThreshold
                        return RoadProgression.makeRoad(sections: facts,
                                                        completedSectionIDs: passed ? [last.id] : [])
                    }
                    .catch { _ in
                        .just(RoadProgression.makeRoad(sections: facts,
                                                       completedSectionIDs: []))
                    }
            }
    }
}
