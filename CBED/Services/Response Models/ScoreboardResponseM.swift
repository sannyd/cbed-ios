import Foundation

struct ScoreboardResponseM: Codable {
    let babyBarJune: [ScoreM]
    let babyBarOct: [ScoreM]
    let proBarFeb: [ScoreM]
    let proBarJuly: [ScoreM]
    /// Email & Zoom cohort. Exposed by the backend under key `email_zoom`
    /// (see `/api/scoreboard-111`). Excluded from member-plan buckets
    /// server-side, so no risk of duplication.
    let emailZoom: [ScoreM]
    let tutor: [ScoreM]

    // V261209 — per-TAB row sets.
    //
    // The six buckets above are keyed by EXAM CYCLE. These five are keyed
    // by TAB (subject chip) instead, and the backend builds them from the
    // `User.is_nextgen` flag:
    //
    //   mbe         - legacy MBE students only (NextGen users excluded)
    //   essays      - everyone
    //   mpt         - everyone
    //   ng1Choice   - NextGen users only
    //   ng2Choice   - NextGen users only
    //
    // These drive the MBE / Essays / M/PTs / NG 1-Choice / NG 2-Choice
    // chips so each leaderboard shows exactly the cohort it should.
    let mbe: [ScoreM]
    let essays: [ScoreM]
    let mpt: [ScoreM]
    let ng1Choice: [ScoreM]
    let ng2Choice: [ScoreM]

    // V261209 — the remaining four NextGen pills. These carry the SAME
    // NextGen-only cohort as `ng1Choice` / `ng2Choice`; they exist so the
    // client can cross-check the cohort it received for each of the six
    // NextGen pills. The client applies the NextGen rule itself (every row
    // carries `is_nextgen`), so these are a fallback, not the mechanism.
    let counseling: [ScoreM]
    let drafting: [ScoreM]
    let spt: [ScoreM]
    let lrpt: [ScoreM]

    /// V261209 — which per-tab buckets were actually PRESENT in the
    /// response payload.
    ///
    /// This distinction matters and is not cosmetic:
    ///   - key absent  -> the backend predates V261209 -> fall back to
    ///                     the exam-cycle cohort for every chip.
    ///   - key present -> the backend speaks V261209 -> the bucket is
    ///                     authoritative, EVEN IF IT IS EMPTY. An empty
    ///                     NG 1-Choice bucket means "no NextGen users",
    ///                     which must render as an empty list, not as
    ///                     the whole cycle.
    ///
    /// `nil` = absent, `[]` = present and empty.
    var perTabBucketsPresent: [String] = []

    enum CodingKeys: String, CodingKey {
        case babyBarJune = "baby_bar_june"
        case babyBarOct = "baby_bar_oct"
        case proBarFeb = "pro_bar_feb"
        case proBarJuly = "pro_bar_july"
        case emailZoom = "email_zoom"
        case tutor = "tutor"
        case mbe = "mbe"
        case essays = "essays"
        case mpt = "mpt"
        case ng1Choice = "ng_1_choice"
        case ng2Choice = "ng_2_choice"
        case counseling = "counseling"
        case drafting = "drafting"
        case spt = "spt"
        case lrpt = "lrpt"
    }

    /// Defensive decoder: every bucket uses `decodeIfPresent` with a
    /// `[]` default so older backends (without `email_zoom` or `tutor`)
    /// never crash the scoreboard view controller on load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        babyBarJune = (try c.decodeIfPresent([ScoreM].self, forKey: .babyBarJune)) ?? []
        babyBarOct  = (try c.decodeIfPresent([ScoreM].self, forKey: .babyBarOct))  ?? []
        proBarFeb   = (try c.decodeIfPresent([ScoreM].self, forKey: .proBarFeb))   ?? []
        proBarJuly  = (try c.decodeIfPresent([ScoreM].self, forKey: .proBarJuly))  ?? []
        emailZoom   = (try c.decodeIfPresent([ScoreM].self, forKey: .emailZoom))   ?? []
        tutor       = (try c.decodeIfPresent([ScoreM].self, forKey: .tutor))       ?? []
        // V261209: per-tab buckets. `decodeIfPresent` with a `[]` default so
        // an older backend that does not expose them yet never crashes the
        // scoreboard — the view model falls back to the cycle buckets.
        mbe         = (try c.decodeIfPresent([ScoreM].self, forKey: .mbe))         ?? []
        essays      = (try c.decodeIfPresent([ScoreM].self, forKey: .essays))      ?? []
        mpt         = (try c.decodeIfPresent([ScoreM].self, forKey: .mpt))         ?? []
        ng1Choice   = (try c.decodeIfPresent([ScoreM].self, forKey: .ng1Choice))   ?? []
        ng2Choice   = (try c.decodeIfPresent([ScoreM].self, forKey: .ng2Choice))   ?? []
        counseling  = (try c.decodeIfPresent([ScoreM].self, forKey: .counseling))  ?? []
        drafting    = (try c.decodeIfPresent([ScoreM].self, forKey: .drafting))    ?? []
        spt         = (try c.decodeIfPresent([ScoreM].self, forKey: .spt))         ?? []
        lrpt        = (try c.decodeIfPresent([ScoreM].self, forKey: .lrpt))        ?? []

        // Record which per-tab keys were actually present in the payload.
        // `contains(_:)` on the keyed container is true even for a key
        // whose value is an empty array, which is exactly the
        // distinction we need.
        var present: [String] = []
        if c.contains(.mbe)       { present.append("mbe") }
        if c.contains(.essays)    { present.append("essays") }
        if c.contains(.mpt)       { present.append("mpt") }
        if c.contains(.ng1Choice) { present.append("ng_1_choice") }
        if c.contains(.ng2Choice) { present.append("ng_2_choice") }
        if c.contains(.counseling) { present.append("counseling") }
        if c.contains(.drafting)   { present.append("drafting") }
        if c.contains(.spt)        { present.append("spt") }
        if c.contains(.lrpt)       { present.append("lrpt") }
        perTabBucketsPresent = present
    }

    /// V261209 — true when the backend exposes the per-tab buckets at all.
    var hasPerTabBuckets: Bool {
        !perTabBucketsPresent.isEmpty
    }

    /// V261209 — the per-tab bucket for a chip, or `nil` when the backend
    /// does not expose that key (so the caller can fall back).
    func perTabBucket(_ key: String) -> [ScoreM]? {
        guard perTabBucketsPresent.contains(key) else { return nil }
        switch key {
        case "mbe":       return mbe
        case "essays":    return essays
        case "mpt":       return mpt
        case "ng_1_choice": return ng1Choice
        case "ng_2_choice": return ng2Choice
        case "counseling": return counseling
        case "drafting":   return drafting
        case "spt":        return spt
        case "lrpt":       return lrpt
        default:          return nil
        }
    }

    /// Memberwise convenience initializer (also used by `.empty`).
    init(babyBarJune: [ScoreM] = [],
         babyBarOct: [ScoreM] = [],
         proBarFeb: [ScoreM] = [],
         proBarJuly: [ScoreM] = [],
         emailZoom: [ScoreM] = [],
         tutor: [ScoreM] = [],
         mbe: [ScoreM] = [],
         essays: [ScoreM] = [],
         mpt: [ScoreM] = [],
         ng1Choice: [ScoreM] = [],
         ng2Choice: [ScoreM] = [],
         counseling: [ScoreM] = [],
         drafting: [ScoreM] = [],
         spt: [ScoreM] = [],
         lrpt: [ScoreM] = []) {
        self.babyBarJune = babyBarJune
        self.babyBarOct = babyBarOct
        self.proBarFeb = proBarFeb
        self.proBarJuly = proBarJuly
        self.emailZoom = emailZoom
        self.tutor = tutor
        self.mbe = mbe
        self.essays = essays
        self.mpt = mpt
        self.ng1Choice = ng1Choice
        self.ng2Choice = ng2Choice
        self.counseling = counseling
        self.drafting = drafting
        self.spt = spt
        self.lrpt = lrpt
    }
}

struct ScoreM: Codable {
    let id: Int
    let name: String?
    let avatar: String?
    let points: Int
    let lastSectionName: String?
    let essaysCount: Int
    let mptCount: Int
    var isEssay: Bool = false
    var isMpt: Bool = false
    /// The text the leaderboard row's right-side label should show for this
    /// entry under the active section filter. Populated by the scoreboard
    /// view model in `applySectionFilter(_:to:)` based on the active chip.
    /// Optional: cells fall back to `lastSectionName` when this is nil.
    /// Decoded from the wire as nil; set in code only.
    var displayText: String? = nil

    // Per-section FK ids, exposed by `/api/scoreboard-111`. Each is the
    // user's currently-assigned section in that NextGen module (e.g.
    // 50004 = IQS Drafting Set 04). Optional because old clients don't
    // emit them, and because some users haven't started that module yet.
    let currentDraftingSectionId: Int?
    let currentCounselingSectionId: Int?
    let currentNgSptSectionId: Int?
    let currentNgLrptSectionId: Int?
    let currentNgMcq1ChoiceSectionId: Int?
    let currentNgMcq2ChoiceSectionId: Int?

    // Resolved section names (e.g. "Drafting Set 04", "Level 1 - 1 Choice MCQ").
    // Returned by the backend as `current_<section>_name`; the backend
    // resolves the FK on the server side so the iOS view model can render
    // the exact curriculum title under each NextGen chip instead of
    // falling back to the user's MBE level title.
    let currentDraftingSectionName: String?
    let currentCounselingSectionName: String?
    let currentNgSptSectionName: String?
    let currentNgLrptSectionName: String?
    let currentNgMcq1ChoiceSectionName: String?
    let currentNgMcq2ChoiceSectionName: String?

    /// True when this user is in the Email & Zoom cohort (Vanessa only,
    /// currently). Mirrors the backend's `is_email_zoom` serializer alias
    /// (`source="is_tutor"` on the user model). Used by Settings to decide
    /// whether to expose the Email & Zoom count editor.
    let isEmailZoom: Bool

    /// V261209 — True when this user belongs to the NextGen curriculum
    /// cohort (`User.is_nextgen` on the backend). The backend uses this
    /// flag to build the per-tab buckets (NG 1-Choice / NG 2-Choice show
    /// NextGen users only; MBE excludes them). Exposed here so the client
    /// can verify the cohort it received and fall back safely.
    let isNextgen: Bool

    /// V261216 -- the viral referral loop.
    ///
    /// `hasMentorBadge` is true when this student has referred at
    /// least one person, and it is what puts the gold MENTOR badge
    /// next to their name on the leaderboard.
    ///
    /// It defaults to false so an older backend (which sends neither
    /// field) still decodes cleanly.
    let hasMentorBadge: Bool

    /// V261216 -- this student's own referral code.
    let referralCode: String?

    /// V261216 -- how many people this student has referred.
    let successfulReferrals: Int

    enum CodingKeys: String, CodingKey {
        case id = "id"
        case name = "name"
        case avatar = "avatar"
        case points = "points"
        case lastSectionName = "last_section_name"
        case essaysCount = "essay_count"
        case mptCount = "mpt_count"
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
        case isEmailZoom = "is_email_zoom"
        case isNextgen = "is_nextgen"
        // V261216 -- the viral referral loop.
        case hasMentorBadge = "has_mentor_badge"
        case referralCode = "referral_code"
        case successfulReferrals = "successful_referrals"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `id` and `points` are required for a leaderboard row, but fall
        // back to safe defaults so a malformed payload still renders
        // (with empty placeholders) instead of crashing the whole list.
        id = (try c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        name = try c.decodeIfPresent(String.self, forKey: .name)
        avatar = try c.decodeIfPresent(String.self, forKey: .avatar)
        points = (try c.decodeIfPresent(Int.self, forKey: .points)) ?? 0
        lastSectionName = try c.decodeIfPresent(String.self, forKey: .lastSectionName)
        essaysCount = (try? c.decode(Int.self, forKey: .essaysCount)) ?? 0
        mptCount = (try? c.decode(Int.self, forKey: .mptCount)) ?? 0
        currentDraftingSectionId = try c.decodeIfPresent(Int.self, forKey: .currentDraftingSectionId)
        currentCounselingSectionId = try c.decodeIfPresent(Int.self, forKey: .currentCounselingSectionId)
        currentNgSptSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgSptSectionId)
        currentNgLrptSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgLrptSectionId)
        currentNgMcq1ChoiceSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgMcq1ChoiceSectionId)
        currentNgMcq2ChoiceSectionId = try c.decodeIfPresent(Int.self, forKey: .currentNgMcq2ChoiceSectionId)
        currentDraftingSectionName = try c.decodeIfPresent(String.self, forKey: .currentDraftingSectionName)
        currentCounselingSectionName = try c.decodeIfPresent(String.self, forKey: .currentCounselingSectionName)
        currentNgSptSectionName = try c.decodeIfPresent(String.self, forKey: .currentNgSptSectionName)
        currentNgLrptSectionName = try c.decodeIfPresent(String.self, forKey: .currentNgLrptSectionName)
        currentNgMcq1ChoiceSectionName = try c.decodeIfPresent(String.self, forKey: .currentNgMcq1ChoiceSectionName)
        currentNgMcq2ChoiceSectionName = try c.decodeIfPresent(String.self, forKey: .currentNgMcq2ChoiceSectionName)
        isEmailZoom = (try? c.decode(Bool.self, forKey: .isEmailZoom)) ?? false
        // V261209: defaults to false so an older backend (without
        // `is_nextgen`) still decodes cleanly.
        isNextgen = (try? c.decode(Bool.self, forKey: .isNextgen)) ?? false
        // V261216 -- the viral referral loop.  Both default safely so an
        // older backend still decodes.
        hasMentorBadge = (try? c.decode(Bool.self, forKey: .hasMentorBadge)) ?? false
        referralCode = try c.decodeIfPresent(String.self, forKey: .referralCode)
        successfulReferrals = (try? c.decode(Int.self, forKey: .successfulReferrals)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(avatar, forKey: .avatar)
        try c.encode(points, forKey: .points)
        try c.encodeIfPresent(lastSectionName, forKey: .lastSectionName)
        try c.encode(essaysCount, forKey: .essaysCount)
        try c.encode(mptCount, forKey: .mptCount)
        try c.encodeIfPresent(currentDraftingSectionId, forKey: .currentDraftingSectionId)
        try c.encodeIfPresent(currentCounselingSectionId, forKey: .currentCounselingSectionId)
        try c.encodeIfPresent(currentNgSptSectionId, forKey: .currentNgSptSectionId)
        try c.encodeIfPresent(currentNgLrptSectionId, forKey: .currentNgLrptSectionId)
        try c.encodeIfPresent(currentNgMcq1ChoiceSectionId, forKey: .currentNgMcq1ChoiceSectionId)
        try c.encodeIfPresent(currentNgMcq2ChoiceSectionId, forKey: .currentNgMcq2ChoiceSectionId)
        try c.encodeIfPresent(currentDraftingSectionName, forKey: .currentDraftingSectionName)
        try c.encodeIfPresent(currentCounselingSectionName, forKey: .currentCounselingSectionName)
        try c.encodeIfPresent(currentNgSptSectionName, forKey: .currentNgSptSectionName)
        try c.encodeIfPresent(currentNgLrptSectionName, forKey: .currentNgLrptSectionName)
        try c.encodeIfPresent(currentNgMcq1ChoiceSectionName, forKey: .currentNgMcq1ChoiceSectionName)
        try c.encodeIfPresent(currentNgMcq2ChoiceSectionName, forKey: .currentNgMcq2ChoiceSectionName)
        try c.encode(isEmailZoom, forKey: .isEmailZoom)
        try c.encode(isNextgen, forKey: .isNextgen)
        // V261216 -- the viral referral loop.
        try c.encode(hasMentorBadge, forKey: .hasMentorBadge)
        try c.encodeIfPresent(referralCode, forKey: .referralCode)
        try c.encode(successfulReferrals, forKey: .successfulReferrals)
    }
}
