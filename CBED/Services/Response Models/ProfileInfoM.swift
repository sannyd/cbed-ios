//
//  ProfileInfoM.swift
//  CBED
//
//  Created by Jimmy Hoang on 16/07/2021.
//

import Foundation

enum MemberPlan: String, Codable {
    case free = "free"
    case proBarFeb = "com.barexamdrills.app.probarfeb"
    case proBarJul = "com.barexamdrills.app.probarjuly"
    case babybarJun = "com.barexamdrills.app.babybarjune"
    case babybarOct = "com.barexamdrills.app.babybaroct"

    // MARK: - Decoding

    /// Every string the backend is known to send for a plan.
    ///
    /// The Django side (`cbed/transactions/enums.py`) defines the
    /// canonical values as the App Store product ids:
    ///
    ///     com.barexamdrills.app.probarfeb
    ///     com.barexamdrills.app.probarjuly
    ///     com.barexamdrills.app.babybarjune
    ///     com.barexamdrills.app.babybaroct
    ///     free
    ///
    /// But `member_plan` is a plain `CharField`, and the App Store
    /// product id it is written from comes out of the RECEIPT, so
    /// the field has also carried the short forms.  The June and
    /// October SKUs were both renamed at least once, and the
    /// historical rows still hold the older ids.
    ///
    /// Decoding any of those variants used to fall through to
    /// `?? .free` in `ProfileInfoM.init(from:)`, which silently
    /// turned a PAID Baby Bar student into a Free one -- no error,
    /// no log, just a student who suddenly cannot see the content
    /// they bought.
    ///
    /// So the decoder accepts every variant below, case-insensitively,
    /// and normalises it to the canonical case.
    private static let aliases: [String: MemberPlan] = [
        // The Baby Bar June SKUs.
        "com.barexamdrills.app.babybarjune": .babybarJun,
        "com.barexamdrills.app.babybarjun": .babybarJun,
        "babybarjune": .babybarJun,
        "babybarjun": .babybarJun,
        "com.barexamdrills.app.baby_bar_june": .babybarJun,
        "com.barexamdrills.app.babybar_june": .babybarJun,
        // The Baby Bar October SKUs.
        "com.barexamdrills.app.babybaroct": .babybarOct,
        "com.barexamdrills.app.babybaroctober": .babybarOct,
        "com.barexamdrills.app.babybarocto": .babybarOct,
        "babybaroct": .babybarOct,
        "babybaroctober": .babybarOct,
        "com.barexamdrills.app.baby_bar_oct": .babybarOct,
        "com.barexamdrills.app.baby_bar_october": .babybarOct,
        "com.barexamdrills.app.babybar_oct": .babybarOct,
        "com.barexamdrills.app.babybar_october": .babybarOct,
        // The Bar Exam SKUs, in case they were renamed too.
        "com.barexamdrills.app.probarfeb": .proBarFeb,
        "com.barexamdrills.app.probarfebruary": .proBarFeb,
        "probarfeb": .proBarFeb,
        "probarfebruary": .proBarFeb,
        "com.barexamdrills.app.probarjuly": .proBarJul,
        "com.barexamdrills.app.probarjul": .proBarJul,
        "probarjuly": .proBarJul,
        "probarjul": .proBarJul,
        // The free plan and the backend's own test SKU.
        "free": .free,
        "com.barexamdrills.app.unlockall": .free,
    ]

    /// A plan from any of the backend's strings.
    ///
    /// Returns nil for a string the app does not know, so the CALLER
    /// decides what to do -- see `ProfileInfoM.init(from:)`.
    init?(backendValue raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = MemberPlan(rawValue: key) { self = exact; return }
        if let alias = MemberPlan.aliases[key] { self = alias; return }
        // Last resort: match on the SKU's distinguishing suffix, so a
        // bundle-id change upstream cannot silently drop a paid
        // student to Free.
        if key.contains("babybar") {
            if key.contains("oct") { self = .babybarOct; return }
            if key.contains("jun") { self = .babybarJun; return }
        }
        if key.contains("probar") || key.contains("pro_bar") {
            if key.contains("feb") { self = .proBarFeb; return }
            if key.contains("jul") { self = .proBarJul; return }
        }
        if key.contains("unlockall") { self = .free; return }
        return nil
    }

    /// Decoding a plan from the wire.
    ///
    /// This is the path the app actually uses, so it accepts every
    /// backend variant and NEVER throws -- an unrecognised string
    /// decodes to `.free` here rather than failing the WHOLE
    /// profile payload.
    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = MemberPlan(backendValue: raw) ?? .free
    }

    var stringValue: String {
        switch self {
        case .free:
            return "No Membership"
        case .proBarFeb:
            return "Bar Exam - Feb"
        case .proBarJul:
            return "Bar Exam - July"
        case .babybarJun:
            return "Baby Bar - June"
        case .babybarOct:
            return "Baby Bar - Oct"
        }
    }
}

struct ProfileInfoM: Codable {
    let id: Int?
    let email: String
    let avatar: String?
    let name: String
    let state: String
    let memberPlan: MemberPlan
    let memberPlanSimple: Int
    let membership: String
    let lastSectionName: String?
    let points: Int
    let phone: String?
    let essayCount: Int
    let mptCount: Int
    let isTutor: Bool
    /// Email & Zoom cohort flag. Mirrors `is_tutor` on the user model
    /// (Vanessa is currently the only user with `is_tutor=True`). Used
    /// by Settings to decide whether to show the count editor.
    let isEmailZoom: Bool
    /// 2026-12-09 — the server-side copy of the Settings screen's
    /// "Exam location" (e.g. "NextGen", "MPRE", "California"). The
    /// backend auto-syncs the NextGen cohort flag from it, so the
    /// Scoreboard can tell a NextGen student from a legacy MBE student
    /// without asking the user to fill in any legacy profile field.
    let examLocation: String?
    /// 2026-12-09 — the DERIVED NextGen cohort flag. True when the
    /// exam location is "NextGen" OR the backend's own `is_nextgen`
    /// flag is set. Defaults to false so an older backend (which sends
    /// neither field) still decodes cleanly.
    let isNextgen: Bool
    let currentMixedMbeSection: Int?
    let currentDraftingSectionId: Int?
    let currentCounselingSectionId: Int?
    let currentNgSptSectionId: Int?
    let currentNgLrptSectionId: Int?
    let currentNgMcq1ChoiceSectionId: Int?
    let currentNgMcq2ChoiceSectionId: Int?
    // Resolved section names (mirror of the per-section FK ids above).
    // Returned by `/api/users/me` via the backend `UserInfoSerializer`,
    // resolved server-side from the related Section row. Currently used
    // by Settings to display the user's current IQS / NG module title.
    let currentDraftingSectionName: String?
    let currentCounselingSectionName: String?
    let currentNgSptSectionName: String?
    let currentNgLrptSectionName: String?
    let currentNgMcq1ChoiceSectionName: String?
    let currentNgMcq2ChoiceSectionName: String?
    /// V261216 -- the viral referral loop.
    ///
    /// `referralCode` is the student's OWN 8-character shareable code.
    /// It goes into every share link, so a friend who taps it is
    /// attributed to this student.
    ///
    /// `successfulReferrals` is how many people they have brought in,
    /// and `hasMentorBadge` is whether that is at least one -- it
    /// unlocks the gold "Managing Partner" aura style and puts a gold
    /// MENTOR badge on their scoreboard row.
    ///
    /// All three are optional: an older backend sends none of them, and
    /// the defensive decoder turns a missing key into nil rather than
    /// throwing.
    let referralCode: String?
    let successfulReferrals: Int?
    let hasMentorBadge: Bool?

    enum CodingKeys: String, CodingKey {
        case id = "id"
        case email = "email"
        case avatar = "avatar"
        case name = "name"
        case state = "state"
        case memberPlan = "member_plan"
        case memberPlanSimple = "member_plan_simple"
        case membership = "membership"
        case lastSectionName = "last_section_name"
        case points = "points"
        case phone = "phone_number"
        case essayCount = "essay_count"
        case mptCount = "mpt_count"
        case isTutor = "is_tutor"
        case isEmailZoom = "is_email_zoom"
        case examLocation = "exam_location"
        case isNextgen = "is_nextgen"
        case currentMixedMbeSection = "current_mixed_mbe_section"
        case currentDraftingSectionId = "current_drafting_section"
        case currentCounselingSectionId = "current_counseling_section"
        case currentNgSptSectionId = "current_ng_spt_section"
        case currentNgLrptSectionId = "current_ng_lrpt_section"
        case currentNgMcq1ChoiceSectionId = "current_ng_mcq_1_choice_section"
        case currentNgMcq2ChoiceSectionId = "current_ng_mcq_2_choice_section"
        case currentDraftingSectionName = "current_drafting_section_name"
        case currentCounselingSectionName = "current_counseling_section_name"
        case currentNgSptSectionName = "current_ng_spt_section_name"
        case currentNgLrptSectionName = "current_ng_lrpt_section_name"
        case currentNgMcq1ChoiceSectionName = "current_ng_mcq_1_choice_section_name"
        case currentNgMcq2ChoiceSectionName = "current_ng_mcq_2_choice_section_name"
        case referralCode = "referral_code"
        case successfulReferrals = "successful_referrals"
        case hasMentorBadge = "has_mentor_badge"
    }

    /// Defensive decoder: every field uses `decodeIfPresent` so a missing
    /// or null field never crashes the JSON pipeline. This matters in
    /// practice because:
    /// - the Settings tab triggers a re-fetch of this struct
    /// - older or alternate endpoints may omit some fields
    /// - 3 fields (`isEmailZoom`, `essayCount`, `mptCount`) were added to
    ///   the wire and previously threw `DecodingError.keyNotFound` when
    ///   absent — that's the source of the Settings-tab fatal crash.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        id          = try c.decodeIfPresent(Int.self,    forKey: .id)
        email       = (try c.decodeIfPresent(String.self, forKey: .email))    ?? ""
        avatar      = try c.decodeIfPresent(String.self, forKey: .avatar)
        name        = (try c.decodeIfPresent(String.self, forKey: .name))     ?? ""
        state       = (try c.decodeIfPresent(String.self, forKey: .state))    ?? ""
        // MemberPlan decoding.
        //
        // V261215 -- the plan is read as a RAW STRING first, so an
        // unrecognised value can be LOGGED rather than silently
        // swallowed.
        //
        // The old line was:
        //
        //     memberPlan = (try c.decodeIfPresent(MemberPlan.self,
        //                 forKey: .memberPlan)) ?? .free
        //
        // which turned ANY string the decoder did not recognise into
        // `.free` with no trace.  A paid Baby Bar student whose
        // `member_plan` came back in a variant spelling simply
        // became Free -- no error, no log, just a student who
        // suddenly cannot see what they paid for.
        //
        // `MemberPlan(backendValue:)` now accepts every variant the
        // backend has ever sent (see its alias table), so this path
        // is only reached for a genuinely unknown SKU -- which is
        // logged, because it means the backend and the app have
        // diverged and a paying student is at stake.
        if let rawPlan = try c.decodeIfPresent(String.self, forKey: .memberPlan) {
            if let plan = MemberPlan(backendValue: rawPlan) {
                memberPlan = plan
            } else {
                Log.e("MemberPlan: unknown backend member_plan '\(rawPlan)' - falling back to .free")
                memberPlan = .free
            }
        } else {
            memberPlan = .free
        }
        memberPlanSimple = (try c.decodeIfPresent(Int.self,    forKey: .memberPlanSimple)) ?? 0
        membership  = (try c.decodeIfPresent(String.self, forKey: .membership)) ?? ""
        lastSectionName = try c.decodeIfPresent(String.self, forKey: .lastSectionName)
        points      = (try c.decodeIfPresent(Int.self,     forKey: .points))  ?? 0
        phone       = try c.decodeIfPresent(String.self, forKey: .phone)
        essayCount  = (try c.decodeIfPresent(Int.self,     forKey: .essayCount))  ?? 0
        mptCount    = (try c.decodeIfPresent(Int.self,     forKey: .mptCount))    ?? 0
        isTutor     = (try c.decodeIfPresent(Bool.self,    forKey: .isTutor))     ?? false
        isEmailZoom = (try c.decodeIfPresent(Bool.self, forKey: .isEmailZoom)) ?? false
        // 2026-12-09: both default safely so an older backend that
        // sends neither field still decodes.
        examLocation = try c.decodeIfPresent(String.self, forKey: .examLocation)
        isNextgen    = (try c.decodeIfPresent(Bool.self, forKey: .isNextgen)) ?? false
        currentMixedMbeSection       = try c.decodeIfPresent(Int.self, forKey: .currentMixedMbeSection)
        currentDraftingSectionId     = try c.decodeIfPresent(Int.self, forKey: .currentDraftingSectionId)
        currentCounselingSectionId   = try c.decodeIfPresent(Int.self, forKey: .currentCounselingSectionId)
        currentNgSptSectionId        = try c.decodeIfPresent(Int.self, forKey: .currentNgSptSectionId)
        currentNgLrptSectionId       = try c.decodeIfPresent(Int.self, forKey: .currentNgLrptSectionId)
        currentNgMcq1ChoiceSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgMcq1ChoiceSectionId)
        currentNgMcq2ChoiceSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgMcq2ChoiceSectionId)
        currentDraftingSectionName       = try c.decodeIfPresent(String.self, forKey: .currentDraftingSectionName)
        currentCounselingSectionName     = try c.decodeIfPresent(String.self, forKey: .currentCounselingSectionName)
        currentNgSptSectionName          = try c.decodeIfPresent(String.self, forKey: .currentNgSptSectionName)
        currentNgLrptSectionName         = try c.decodeIfPresent(String.self, forKey: .currentNgLrptSectionName)
        currentNgMcq1ChoiceSectionName   = try c.decodeIfPresent(String.self, forKey: .currentNgMcq1ChoiceSectionName)
        currentNgMcq2ChoiceSectionName   = try c.decodeIfPresent(String.self, forKey: .currentNgMcq2ChoiceSectionName)
        // V261216 -- the viral referral loop.  All three default to nil
        // so an older backend (which sends none of them) still decodes.
        referralCode        = try c.decodeIfPresent(String.self, forKey: .referralCode)
        successfulReferrals = try c.decodeIfPresent(Int.self,    forKey: .successfulReferrals)
        hasMentorBadge      = (try c.decodeIfPresent(Bool.self,   forKey: .hasMentorBadge)) ?? false
    }

    /// Convenience initializer for in-memory placeholders (used by
    /// `AppViewModel`'s fallback when profile info isn't loaded yet).
    init(id: Int? = nil,
         email: String = "",
         avatar: String? = nil,
         name: String = "",
         state: String = "",
         memberPlan: MemberPlan = .free,
         memberPlanSimple: Int = 0,
         membership: String = "",
         lastSectionName: String? = nil,
         points: Int = 0,
         phone: String? = nil,
         essayCount: Int = 0,
         mptCount: Int = 0,
         isTutor: Bool = false,
         isEmailZoom: Bool = false,
         examLocation: String? = nil,
         isNextgen: Bool = false,
         currentMixedMbeSection: Int? = nil,
         currentDraftingSectionId: Int? = nil,
         currentCounselingSectionId: Int? = nil,
         currentNgSptSectionId: Int? = nil,
         currentNgLrptSectionId: Int? = nil,
         currentNgMcq1ChoiceSectionId: Int? = nil,
         currentNgMcq2ChoiceSectionId: Int? = nil,
         currentDraftingSectionName: String? = nil,
         currentCounselingSectionName: String? = nil,
         currentNgSptSectionName: String? = nil,
         currentNgLrptSectionName: String? = nil,
         currentNgMcq1ChoiceSectionName: String? = nil,
         currentNgMcq2ChoiceSectionName: String? = nil,
         referralCode: String? = nil,
         successfulReferrals: Int? = nil,
         hasMentorBadge: Bool? = nil) {
        self.id = id
        self.email = email
        self.avatar = avatar
        self.name = name
        self.state = state
        self.memberPlan = memberPlan
        self.memberPlanSimple = memberPlanSimple
        self.membership = membership
        self.lastSectionName = lastSectionName
        self.points = points
        self.phone = phone
        self.essayCount = essayCount
        self.mptCount = mptCount
        self.isTutor = isTutor
        self.isEmailZoom = isEmailZoom
        self.examLocation = examLocation
        self.isNextgen = isNextgen
        self.currentMixedMbeSection = currentMixedMbeSection
        self.currentDraftingSectionId = currentDraftingSectionId
        self.currentCounselingSectionId = currentCounselingSectionId
        self.currentNgSptSectionId = currentNgSptSectionId
        self.currentNgLrptSectionId = currentNgLrptSectionId
        self.currentNgMcq1ChoiceSectionId = currentNgMcq1ChoiceSectionId
        self.currentNgMcq2ChoiceSectionId = currentNgMcq2ChoiceSectionId
        self.currentDraftingSectionName = currentDraftingSectionName
        self.currentCounselingSectionName = currentCounselingSectionName
        self.currentNgSptSectionName = currentNgSptSectionName
        self.currentNgLrptSectionName = currentNgLrptSectionName
        self.currentNgMcq1ChoiceSectionName = currentNgMcq1ChoiceSectionName
        self.currentNgMcq2ChoiceSectionName = currentNgMcq2ChoiceSectionName
        self.referralCode = referralCode
        self.successfulReferrals = successfulReferrals
        self.hasMentorBadge = hasMentorBadge
    }
}
