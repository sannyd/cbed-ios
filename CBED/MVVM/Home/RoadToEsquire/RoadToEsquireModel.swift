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

    /// V261216 -- the "Managing Partner" style.
    ///
    /// It is NOT in `allCases`: the three styles above are the
    /// student's CHOICE about how they are drawn, and they are always
    /// offered.  The Managing Partner is an ACHIEVEMENT -- it is only
    /// available once the student has referred at least one person
    /// through the referral loop -- so it is offered through
    /// `availableStyles(isUnlocked:)` and never through `allCases`.
    ///
    /// Keeping it out of `allCases` matters: every screen that
    /// iterates `allCases` to build its style picker would otherwise
    /// offer a locked style to everyone.
    case managingPartner

    /// The styles that are always available.
    ///
    /// They are the student's choice about how they are drawn, and
    /// they are offered to every student from the first launch.
    static var publicStyles: [AvatarStyle] {
        [.feminine, .masculine, .neutral]
    }

    /// The styles the student may choose from.
    ///
    /// - Parameter isUnlocked: whether the student has earned the
    ///   Managing Partner, which the backend reports as
    ///   `has_mentor_badge` / `successful_referrals >= 1`.
    static func availableStyles(isUnlocked: Bool) -> [AvatarStyle] {
        guard isUnlocked else { return publicStyles }
        return publicStyles + [.managingPartner]
    }

    /// Whether this style is locked behind the referral loop.
    var isLockedStyle: Bool { self == .managingPartner }

    var displayName: String {
        switch self {
        case .feminine: return "Feminine"
        case .masculine: return "Masculine"
        case .neutral:   return "Neutral"
        case .managingPartner: return "Managing Partner"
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
    ///
    /// The counts and the subject names come from the TRACK, because
    /// "16 MBE sections complete" is wrong for a Baby Bar student
    /// (who finishes 6 sections at that rank) and for a NextGen
    /// student (who finishes 2 levels).
    func gear(for track: RoadTrack) -> [String] {
        let perLevel = track.stonesPerLevel
        let total = track.totalStones
        let subjects: String
        switch track {
        case .standardBar:
            subjects = "Contracts, Torts & Criminal Law drills"
        case .babyBar:
            subjects = "Contracts, Criminal Law & Torts drills"
        case .nextGenUBE:
            subjects = "One Choice MCQ drills"
        }
        // The NextGen track's stones are whole LEVELS, not subject
        // sections, so its milestones are counted in levels.
        let isLevels = track == .nextGenUBE
        let unit = isLevels ? "level" : "MBE section"

        /// "16 MBE sections complete" / "2 levels complete".
        func plural(_ n: Int) -> String {
            "\(n) \(unit)\(n == 1 ? "" : "s") complete"
        }

        // A rank is EARNED by finishing that many levels, so the
        // cumulative count is the rank's index times the levels' size.
        //
        // Rank 3 (Law Graduate) is earned by finishing 2 levels = 16
        // stones on the standard track, 6 on the Baby Bar and 2 levels
        // on the NextGen UBE.
        func done(_ levels: Int) -> String {
            plural(levels * perLevel)
        }

        // The thing a level unlocks: on the MBE tracks a level adds
        // SUBJECT sections, on the NextGen track it adds a LEVEL.
        let unlockUnit = isLevels ? "level" : "MBE subject"

        switch self {
        case .firstYearStudent:
            return ["Casebook & first-year notes",
                    subjects,
                    isLevels
                        ? "Your first level complete"
                        : "Your first \(perLevel) MBE sections complete"]
        case .summerAssociate:
            return ["Summer associate pay stub",
                    "Clerk's file folder",
                    "\(perLevel) more \(unlockUnit)\(perLevel == 1 ? "" : "s") unlocked"]
        case .lawGraduate:
            return ["Diploma folder",
                    "Bar prep binder",
                    done(2)]
        case .barCandidate:
            return ["Bar card application",
                    "Practice exam folders",
                    done(3)]
        case .barExaminee:
            return ["Strategies & tactics outline",
                    "MBE study schedule",
                    done(4)]
        case .swornInAttorney:
            return ["Certificate of good standing",
                    "Sworn-in robe",
                    done(5)]
        case .esquire:
            return ["Making a meaningful impact in the legal world",
                    "Featured in interviews shaping legal reform",
                    "All \(total) \(unit)\(total == 1 ? "" : "s") complete"]
        }
    }

    /// The gear this rank unlocks, for the standard track.
    ///
    /// Kept so the existing call sites keep working; the showcase
    /// passes the student's real track.
    var gear: [String] { gear(for: .standardBar) }

    /// The asset name for this rank in the given style.
    ///
    /// e.g. `avatar_feminine_bar_examinee`
    ///
    /// The slug comes from the rank's CASE, never from `title`.  The
    /// title is a user-facing string and it changes (Rank 7 was
    /// "Esquire" and is now "Powerhouse Attorney"), but the asset
    /// FILENAMES do not.  Deriving the slug from the title broke the
    /// artwork the moment the title changed.
    /// The rank's asset slug, e.g. "1l_student".
    var rankSlug: String {
        switch self {
        case .firstYearStudent: return "1l_student"
        case .summerAssociate:  return "summer_associate"
        case .lawGraduate:       return "law_graduate"
        case .barCandidate:      return "bar_candidate"
        case .barExaminee:       return "bar_examinee"
        case .swornInAttorney:   return "sworn_in_attorney"
        case .esquire:           return "esquire"
        }
    }

    func assetName(style: AvatarStyle) -> String {
        // V261216 -- the Managing Partner has its own asset family.
        //
        // It is not a rank: it is the SAME rank silhouette wrapped in
        // a gold aura, so the asset is named
        // `avatar_managing_partner_<rank>`.
        if style == .managingPartner {
            return "avatar_managing_partner_\(rankSlug)"
        }
        return "avatar_\(style.rawValue)_\(rankSlug)"
    }

    func image(style: AvatarStyle) -> UIImage? {
        UIImage(named: assetName(style: style))
    }
}

// MARK: - Milestone

/// One milestone along a track's road.
///
/// A milestone is what a level's header calls itself and what the
/// student's sprite looks like.  On the Standard Bar and the NextGen
/// UBE there are exactly 7 milestones, one per level, and they map
/// one-to-one onto `RoadRank`.
///
/// The California Baby Bar is different: it has 7 LEVELS but only 4
/// TITLES, because the Baby Bar ends at "Rising 2L" -- the student
/// passes the FYLSX and moves on to 2L/3L/4L study rather than
/// becoming an attorney.  So a milestone carries its own title and
/// its own artwork rank, and the two are separate concepts.
struct RoadMilestone: Equatable {
    /// The title shown on the level's header badge and in the
    /// showcase, e.g. "Rising 2L".
    let title: String
    /// The artwork shown for this milestone.
    ///
    /// On the Baby Bar the milestones SHARE sprites: "1L Scholar"
    /// uses the Rank 1 sprite and "FYLSX Candidate" / "Rising 2L"
    /// use the Rank 2 sprite.
    let rank: RoadRank
    /// The milestone's position among the track's milestones, 1-based.
    let ordinal: Int
    /// The gear this milestone unlocks.
    let gear: [String]

    /// The track this milestone belongs to.
    let track: RoadTrack
}

// MARK: - Track

/// Which BAR the student is sitting.
///
/// The road is always 7 levels of N stones, but N depends on the
/// track the student is actually studying:
///
///   * `.standardBar` — the MBE Level Drills bank: 7 levels x 8
///     MBE subject sections = 56 stones.
///   * `.babyBar` — the California Baby Bar (FYLSX): 7 levels x 3
///     MBE subjects (Contracts, Criminal Law, Torts) = 21 stones.
///   * `.nextGenUBE` — the NextGen UBE: 7 levels x 1 "One Choice"
///     multiple-choice level = 7 stones. There are no subject
///     sections at all, so each stone is a whole level.
///
/// The track decides the stone count, the per-level stone count, the
/// backend level id the road is read from, and which sections count
/// as a stone.  Everything else in the feature reads those from here
/// rather than hard-coding 56 and 8.
enum RoadTrack: CaseIterable {
    /// Standard Bar (California / UBE): the MBE Level Drills bank.
    case standardBar
    /// California Baby Bar (FYLSX): Contracts, Criminal Law, Torts.
    case babyBar
    /// NextGen UBE: one "One Choice" MCQ level per level.
    case nextGenUBE

    /// The backend level id the road's sections are read from.
    var levelID: Int {
        switch self {
        case .standardBar: return RoadZone.mbeLevelID
        case .babyBar:     return RoadZone.babyBarLevelID
        case .nextGenUBE:  return RoadZone.nextGenOneChoiceLevelID
        }
    }

    /// How many stones each of the 7 levels holds.
    var stonesPerLevel: Int {
        switch self {
        case .standardBar: return 8
        case .babyBar:     return 3
        case .nextGenUBE:  return 1
        }
    }

    /// The total number of stones on the road.
    var totalStones: Int {
        RoadZone.levelCount * stonesPerLevel
    }

    /// The feature's title.
    ///
    /// The Baby Bar is NOT a road to becoming an attorney: the
    /// student passes the FYLSX and moves on to 2L/3L/4L study.  So
    /// the Baby Bar's road is a "Road to Rising 2L / 2E", while the
    /// Standard Bar and the NextGen UBE keep the "Road to Esquire".
    ///
    /// The Baby Bar's LAST milestone is "Rising 2L / 2E", so the road
    /// is named after the rank it actually ends on.
    var featureTitle: String {
        switch self {
        case .babyBar: return "Road to Rising 2L / 2E"
        case .standardBar, .nextGenUBE: return "Road to Esquire"
        }
    }

    /// The feature's title in CAPS, for the showcase's eyebrow.
    var featureTitleUppercased: String {
        featureTitle.uppercased()
    }

    /// The backend level's name, for the exam screen.
    var levelName: String {
        switch self {
        case .standardBar: return "MBE Level Drills"
        case .babyBar:     return "MBE Level Drills"
        case .nextGenUBE:  return "NG 1-Choice MCQ"
        }
    }

    /// The MBE subjects the Baby Bar covers.
    ///
    /// The Baby Bar (FYLSX) tests Contracts, Criminal Law and Torts.
    /// The MBE Level Drills bank names them "Contracts", "Crim Law"
    /// and "Torts".
    static let babyBarSubjects = ["Contracts", "Crim Law", "Torts"]

    /// The milestones along this track's road.
    ///
    /// The Standard Bar and the NextGen UBE have 7 milestones, one
    /// per level, matching the 7 `RoadRank`s exactly.
    ///
    /// The Baby Bar has only 4, because it ends at "Rising 2L" -- the
    /// student passes the FYLSX and moves on to 2L/3L/4L study rather
    /// than becoming an attorney.  Its 7 LEVELS map onto those 4
    /// milestones:
    ///
    ///     levels 1-2  ->  1L Student       (Rank 1 sprite)
    ///     levels 3-4  ->  1L Scholar       (Rank 1 sprite)
    ///     levels 5-6  ->  FYLSX Candidate  (Rank 2 sprite)
    ///     level  7    ->  Rising 2L        (Rank 2 sprite)
    var milestones: [RoadMilestone] {
        // Cached, so the milestones are STABLE instances.  They are
        // compared with `==` in several places (the unlock set, the
        // showcase's paging), and rebuilding the array on every read
        // would allocate a fresh copy each time.
        if let cached = RoadTrack.milestoneCache[self] { return cached }
        let built = buildMilestones()
        RoadTrack.milestoneCache[self] = built
        return built
    }

    /// The cache backing `milestones`.
    private static var milestoneCache: [RoadTrack: [RoadMilestone]] = [:]

    private func buildMilestones() -> [RoadMilestone] {
        switch self {
        case .standardBar, .nextGenUBE:
            // One milestone per rank, one level per rank.
            return RoadRank.allCases.map { rank in
                RoadMilestone(title: rank.title,
                              rank: rank,
                              ordinal: rank.ordinal,
                              gear: rank.gear(for: self),
                              track: self)
            }
        case .babyBar:
            return [
                RoadMilestone(title: "1L Student",
                              rank: .firstYearStudent,
                              ordinal: 1,
                              gear: ["Casebook & first-year notes",
                                     "Contracts, Criminal Law & Torts drills",
                                     "Your first 3 Baby Bar sections complete"],
                              track: self),
                RoadMilestone(title: "1L Scholar",
                              rank: .firstYearStudent,
                              ordinal: 2,
                              gear: ["Scholar's mentor letter",
                                     "Contracts and Torts case notes",
                                     "6 Baby Bar sections complete"],
                              track: self),
                RoadMilestone(title: "FYLSX Candidate",
                              rank: .summerAssociate,
                              ordinal: 3,
                              gear: ["FYLSX application binder",
                                     "Practice exam folders",
                                     "12 Baby Bar sections complete"],
                              track: self),
                RoadMilestone(title: "Rising 2L / 2E",
                              rank: .summerAssociate,
                              ordinal: 4,
                              gear: ["Passed the Baby Bar (FYLSX)",
                                     "Cleared for 2L / 2E (E2) upper-division study",
                                     "All 21 Baby Bar sections complete"],
                              track: self)
            ]
        }
    }

    /// The levels each milestone covers.
    ///
    /// The Standard Bar and the NextGen UBE have one level per
    /// milestone.  The Baby Bar covers 2 levels with each of its first
    /// three milestones and 1 level with the last.
    var levelsPerMilestone: [Int] {
        switch self {
        case .standardBar, .nextGenUBE:
            return Array(repeating: 1, count: RoadZone.levelCount)
        case .babyBar:
            return [2, 2, 2, 1]
        }
    }

    /// The milestone that covers a given level (1...7).
    func milestone(forLevel level: Int) -> RoadMilestone {
        var cursor = 1
        for (index, count) in levelsPerMilestone.enumerated() {
            if level <= cursor + count - 1 {
                return milestones[index]
            }
            cursor += count
        }
        return milestones[milestones.count - 1]
    }

    /// The milestone the student has reached, given their progress.
    ///
    /// It is the milestone of the LEVEL the student is working in --
    /// the same rule the Standard Bar's earned rank used: finishing N
    /// levels puts the student at milestone N+1, because they are now
    /// working in level N+1.
    ///
    /// On the Baby Bar that puts them at "1L Scholar" once they start
    /// level 3 (stones 7-9), at "FYLSX Candidate" when they start
    /// level 5, and at "Rising 2L" when they start level 7.
    func earnedMilestone(completedCount: Int) -> RoadMilestone {
        let perLevel = max(1, stonesPerLevel)
        let currentLevel = min(completedCount / perLevel + 1, RoadZone.levelCount)
        return milestone(forLevel: currentLevel)
    }

    /// Whether a section belongs to this track.
    ///
    /// The Baby Bar reads its 21 stones out of the SAME MBE Level
    /// Drills bank as the standard track, so the sections have to be
    /// filtered down to the three FYLSX subjects.  The standard track
    /// takes the whole bank, and NextGen has its own level id, so
    /// nothing is filtered there.
    func includes(sectionName: String?) -> Bool {
        guard let sectionName else { return false }
        switch self {
        case .standardBar, .nextGenUBE:
            return true
        case .babyBar:
            return RoadTrack.babyBarSubjects.contains { subject in
                sectionName.contains(subject)
            }
        }
    }

    /// The track the student is on RIGHT NOW.
    ///
    /// A NextGen student never sits the Baby Bar, and a Baby Bar
    /// student never sits the NextGen UBE, so the two are mutually
    /// exclusive.  The Baby Bar is identified by the student's
    /// membership plan (they bought a Baby Bar package), and the
    /// NextGen by the same rule the Scoreboard uses:
    /// `ScoreboardViewModel.isUserNextgenNow`.
    static var current: RoadTrack {
        if ScoreboardViewModel.isUserNextgenNow {
            return .nextGenUBE
        }
        if isBabyBarMember {
            return .babyBar
        }
        return .standardBar
    }

    /// Whether the student holds a Baby Bar package.
    private static var isBabyBarMember: Bool {
        if IsEnableLogin {
            guard let plan = Storage.profileInfo?.memberPlan else { return false }
            return plan == .babybarJun || plan == .babybarOct
        }
        guard let membership = CurrentMembershipType else { return false }
        return membership == .BabyBarJun || membership == .BabyBarOct
    }
}

// MARK: - Zone

/// One of the seven zones (levels) on the road.
struct RoadZone {
    let index: Int          // 0...6
    let level: Int          // 1...7
    let rank: RoadRank      // the ARTWORK for this zone
    /// The milestone this zone shows.
    ///
    /// On the Standard Bar and the NextGen UBE this is 1:1 with
    /// `rank`.  On the Baby Bar the seven levels carry FOUR
    /// milestones, so the title shown on the header comes from here
    /// rather than from `rank.title`.
    let milestone: RoadMilestone
    let stones: [RoadStone] // `RoadTrack.stonesPerLevel` of them
}

extension RoadZone {
    /// The backend level id for the MBE Level Drills bank.
    static let mbeLevelID = 5
    /// The backend level id for the Baby Bar's MBE subjects.
    ///
    /// The Baby Bar has no bank of its own: its Contracts, Criminal
    /// Law and Torts sections live in the SAME MBE Level Drills bank
    /// (level 5) and are filtered by subject name.
    static let babyBarLevelID = 5
    /// The backend level id for the NextGen UBE's One Choice MCQ set.
    ///
    /// This one IS its own bank: "NG 1-Choice MCQ", 7 sections, one
    /// per level.
    static let nextGenOneChoiceLevelID = 29
    /// How many levels the road has, on every track.
    static let levelCount = 7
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
    /// The milestone this stone's zone shows.
    ///
    /// Filled in by the progression, because it depends on the track
    /// (the Baby Bar's 7 levels carry only 4 milestones).
    var milestone: RoadMilestone?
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
    /// The stones, in order.  56 on the standard track, 21 on the
    /// Baby Bar, 7 on the NextGen UBE.
    let stones: [RoadStone]
    /// The 7 zones.
    let zones: [RoadZone]
    /// The track this road was built for.
    let track: RoadTrack
    /// How many stones are completed (0...`track.totalStones`).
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

    /// The milestone of the ZONE the student is currently working in.
    ///
    /// This is the TITLE the banner shows.  On the Standard Bar it is
    /// the same as the rank's title, but on the Baby Bar the levels
    /// carry four distinct titles ("1L Student", "1L Scholar",
    /// "FYLSX Candidate", "Rising 2L").
    var currentZoneMilestone: RoadMilestone {
        guard let active = activeStone,
              let milestone = active.milestone else {
            return earnedMilestone
        }
        return milestone
    }

    /// The milestone the student has earned.
    ///
    /// A milestone is earned once the student has finished the last
    /// level it covers.  On the Baby Bar that means "Rising 2L" at
    /// 21/21, not "Powerhouse Attorney".
    var earnedMilestone: RoadMilestone {
        track.earnedMilestone(completedCount: completedCount)
    }

    /// The milestone the student is working toward.
    var targetMilestone: RoadMilestone {
        let earned = earnedMilestone
        guard let index = track.milestones.firstIndex(of: earned),
              index + 1 < track.milestones.count else {
            return earned
        }
        return track.milestones[index + 1]
    }

    /// The number of stones on the STANDARD track.
    ///
    /// Prefer `progress.track.totalStones` — it is the real total for
    /// the track the student is on (56 / 21 / 7).  This constant is
    /// only the standard track's value.
    static let totalStones = 56
    /// The number of stones in a standard-track zone.
    static let stonesPerZone = 8

    /// V261215 — the zero state.
    ///
    /// The banner must render BEFORE the `/sections/?level=5` request
    /// comes back, and it must still render if that request FAILS. An
    /// empty road gives the banner a valid `0/56` progress, the first
    /// rank, and a valid active stone, so the view never has to guard
    /// against a missing progress object.
    ///
    /// It is a COMPUTED PROPERTY, not a `static let`, because the
    /// track it names depends on WHO IS SIGNED IN.  As a `static let`
    /// it was built once -- on first access -- and then cached for
    /// the life of the process.  If the first access happened before
    /// the profile was loaded, the cached value carried the STANDARD
    /// track, so the banner read "Road to Esquire / 0/56" for a Baby
    /// Bar student and the map rendered 56 stones instead of 21.
    static var empty: RoadProgress {
        RoadProgress(stones: [],
                     zones: [],
                     track: RoadTrack.current,
                     completedCount: 0,
                     earnedRank: .firstYearStudent,
                     targetRank: .firstYearStudent)
    }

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

    /// Whether a milestone is unlocked for the student.
    ///
    /// A milestone is unlocked once the student has finished the last
    /// level it covers, and also while they are WORKING IN one of its
    /// levels -- the level they are studying right now is not locked.
    ///
    /// On the Baby Bar the milestones cover MORE THAN ONE level, so
    /// this cannot be answered by looking at a single zone the way
    /// `isZoneUnlocked` does.
    func isMilestoneUnlocked(_ milestone: RoadMilestone) -> Bool {
        let covered = zones.filter { $0.milestone == milestone }
        guard !covered.isEmpty else { return false }
        if covered.allSatisfy({ $0.stones.allSatisfy { $0.isCompleted } }) {
            return true
        }
        return covered.contains { zone in
            zone.stones.contains { $0.isActive }
        }
    }

    /// Every milestone the student has unlocked, in order.
    ///
    /// This is the SET the character showcase reads, so a milestone's
    /// unlocked state comes from the student's PROGRESS and never
    /// from whichever milestone the showcase was opened on.
    var unlockedMilestones: [RoadMilestone] {
        track.milestones.filter { isMilestoneUnlocked($0) }
    }

    /// The total number of stones on THIS road.
    ///
    /// 56 for the standard track, 21 for the Baby Bar, 7 for the
    /// NextGen UBE.
    var totalStones: Int { track.totalStones }

    /// The number of stones in each zone on THIS road.
    var stonesPerZone: Int { track.stonesPerLevel }

    var progressFraction: CGFloat {
        guard totalStones > 0 else { return 0 }
        return CGFloat(completedCount) / CGFloat(totalStones)
    }

    /// Whether the whole road is done.
    var isComplete: Bool { completedCount >= totalStones }

    /// Whether the student just finished a whole zone, i.e. the stone
    /// they completed was the 8th of its zone.
    ///
    /// `newlyCompletedOrder` is the `order` of the section they just
    /// passed; it is `nil` when nothing new was completed.
    func didCompleteZone(newlyCompletedOrder: Int?) -> Bool {
        guard let order = newlyCompletedOrder else { return false }
        return order % stonesPerZone == 0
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
                         track: RoadTrack = .standardBar,
                         totalSections: Int? = nil) -> RoadProgress {
        // The Baby Bar reads its 21 stones out of the MBE Level
        // Drills bank, so the bank has to be filtered down to the
        // three FYLSX subjects BEFORE it is ordered and truncated.
        //
        // The filter has to happen here rather than at the call site
        // because the section `order` is the bank's own order (1...56),
        // and the road's stone numbering has to be the order WITHIN
        // the filtered set.
        let trackSections = sections.filter { track.includes(sectionName: $0.name) }

        let limit = totalSections ?? track.totalStones

        let ordered = trackSections
            .sorted { $0.order < $1.order }
            .prefix(limit)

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
            completedCount = limit
        }

        let activeOrder = min(completedCount + 1, limit)

        let milestones = track.milestones

        let stones: [RoadStone] = ordered.enumerated().map { index, section in
            let order = index + 1
            let isCompleted = completedSectionIDs.contains(section.id)
                || order <= completedCount
            // The road's final state has NO incomplete stone, so nothing
            // would be active and the map would pulse nothing. The last
            // stone stays the active one so the student can still see
            // (and re-run) the section that completed the road.
            let isActive = isCompleted
                ? (completedCount >= limit && order == limit)
                : (order == activeOrder)
            // The NextGen stones are whole LEVELS, not subject
            // sections, so their title says so.  The MBE tracks keep
            // the section's own name ("Level 1 - Torts"), which is
            // what the student sees when they open the drill.
            let name: String
            if track == .nextGenUBE {
                name = "Level \(order) - One Choice"
            } else {
                name = section.name ?? "Section \(order)"
            }

            let zoneIndex = (order - 1) / track.stonesPerLevel
            return RoadStone(order: order,
                             sectionID: section.id,
                             name: name,
                             zoneIndex: zoneIndex,
                             milestone: track.milestone(forLevel: zoneIndex + 1),
                             isCompleted: isCompleted,
                             isActive: isActive)
        }

        let zones: [RoadZone] = (0..<RoadZone.levelCount).map { zoneIndex in
            let zoneStones = stones.filter { $0.zoneIndex == zoneIndex }
            return RoadZone(index: zoneIndex,
                            level: zoneIndex + 1,
                            rank: RoadRank(rawValue: zoneIndex) ?? .firstYearStudent,
                            milestone: track.milestone(forLevel: zoneIndex + 1),
                            stones: zoneStones)
        }

        // The earned MILESTONE.
        //
        // On the Standard Bar and the NextGen UBE a milestone is one
        // level, so this is the same as the old earned-rank maths.
        // On the Baby Bar the milestones span 2 levels each (except
        // the last, which spans 1), so the milestone is earned when
        // the student has finished the last level it covers.
        let earnedMilestone = track.earnedMilestone(completedCount: completedCount)

        // The ARTWORK rank of the earned milestone.  On the Baby Bar
        // several milestones share a rank, so this is not the same as
        // the milestone's index.
        let earnedRank = earnedMilestone.rank

        // The student is working toward the NEXT milestone, except
        // when the road is finished.
        let allMilestones = track.milestones
        let earnedIndex = allMilestones.firstIndex(of: earnedMilestone) ?? 0
        let targetIndex = min(earnedIndex + 1, allMilestones.count - 1)
        let targetRank = allMilestones[targetIndex].rank

        return RoadProgress(stones: stones,
                            zones: zones,
                            track: track,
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
    private let track: RoadTrack

    /// - Parameters:
    ///   - useCase: the sections API.
    ///   - track: which bar the student is sitting.  It decides the
    ///     backend level id, the stone count and which sections count
    ///     as a stone.
    init(useCase: SectionsUseCaseType, track: RoadTrack = .standardBar) {
        self.useCase = useCase
        self.track = track
    }

    /// The backend level id the road is read from.
    var levelID: Int { track.levelID }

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
            .flatMap { [self] response -> Single<RoadProgress> in
                let facts = response.results.map { result -> RoadSectionFact in
                    RoadSectionFact(id: result.id,
                                    name: result.name,
                                    order: result.order ?? Int.max,
                                    isAvailable: result.isAvailable ?? false,
                                    grade: nil)
                }

                // The Baby Bar's stones are a SUBSET of the bank, so
                // the availability count has to be taken over the
                // track's own sections, not the whole bank.
                let trackFacts = facts.filter { self.track.includes(sectionName: $0.name) }
                let availableCount = trackFacts.filter { $0.isAvailable }.count
                let total = self.track.totalStones

                // Only when the student has unlocked ALL of the
                // track's stones does the count need the final
                // section's own result: the pointer cannot advance
                // past the last one, so `availableCount` stays at the
                // total whether or not they have passed the last one.
                guard availableCount >= total,
                      let last = trackFacts.sorted(by: { $0.order < $1.order }).last else {
                    return .just(RoadProgression.makeRoad(sections: facts,
                                                         completedSectionIDs: [],
                                                         track: self.track))
                }

                return self.useCase
                    .getSectionByID(id: last.id)
                    .map { detail -> RoadProgress in
                        let grade = RoadProgression.grade(from: detail.lastResult)
                        let passed = (grade ?? 0) >= RoadProgression.passingThreshold
                        return RoadProgression.makeRoad(sections: facts,
                                                        completedSectionIDs: passed ? [last.id] : [],
                                                        track: track)
                    }
                    .catch { _ in
                        .just(RoadProgression.makeRoad(sections: facts,
                                                       completedSectionIDs: [],
                                                       track: self.track))
                    }
            }
    }
}
