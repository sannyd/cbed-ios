//
//  MembershipExpiryService.swift
//  CBED
//
//  V261215 — expire a paid plan once its exam has been sat.
//
//  THE RULE
//
//  A student buys a plan for a specific exam (July, February, Baby
//  Bar June, Baby Bar October).  When that exam has been sat, the
//  plan is over and the student drops back to Free.
//
//  A TUTOR is different: their access is not tied to one exam, so
//  they never drop to Free.  Their countdown rolls from one Bar Exam
//  to the next instead.
//
//  WHY IT IS THE CLIENT
//
//  The backend owns `member_plan`, and `/api/profile/update_info/`
//  does NOT accept a plan field -- it is not in
//  `UserUpdateInfoSerializer.Meta.fields`, so a PATCH silently
//  ignores it.  The backend sets `membership` (the expiry date) only
//  at purchase time, to the 28th/30th of the exam month, and never
//  reverts the plan afterwards.
//
//  So the client applies the rule to its OWN view of the plan: the
//  cached `Storage.profileInfo` and, for a guest, the in-app
//  purchase.  The server is the source of truth for what the student
//  BOUGHT; the client is the source of truth for whether that
//  purchase has been USED UP.
//
//  The expired state is written back into `Storage.profileInfo` so
//  every screen that asks "is this student paid?" -- the Home level
//  list, the banner, the Settings membership line -- agrees, and
//  asks the same question.
//

import Foundation

/// Applies the post-exam expiry to the student's own view of their
/// plan.
enum MembershipExpiryService {

    /// The result of an expiry check.
    enum Outcome {
        /// The plan is still valid.
        case active
        /// The plan has expired and the student is now Free.
        case expired
    }

    /// Whether the student should be treated as Free right now.
    ///
    /// - Parameters:
    ///   - plan: the student's current plan.
    ///   - isTutor: whether the account is a tutor or Email & Zoom.
    ///   - membershipExpiry: the server's `membership` date, when
    ///     there is one.
    ///   - referenceDate: "now".
    static func isExpired(plan: MemberPlan,
                           isTutor: Bool = false,
                           membershipExpiry: Date? = nil,
                           referenceDate: Date = Date()) -> Bool {
        RoadExamPolicy.hasExpired(plan: plan,
                                    isTutor: isTutor,
                                    membershipExpiry: membershipExpiry,
                                    referenceDate: referenceDate)
    }

    /// The plan the student should be treated as having.
    ///
    /// This is the single place the expiry is applied, so every
    /// screen asks the same question.
    ///
    /// A tutor's plan is NEVER downgraded -- only a STUDENT's plan
    /// expires.
    static func effectivePlan(plan: MemberPlan,
                              isTutor: Bool = false,
                              membershipExpiry: Date? = nil,
                              referenceDate: Date = Date()) -> MemberPlan {
        guard !isTutor else { return plan }
        guard isExpired(plan: plan,
                        isTutor: isTutor,
                        membershipExpiry: membershipExpiry,
                        referenceDate: referenceDate) else {
            return plan
        }
        return .free
    }

    /// The plan the student should be treated as having, read from
    /// the app's own state.
    ///
    /// Logged in, it is the cached profile's plan and the server's
    /// `membership` date; a guest, it is the in-app purchase they
    /// made.
    static func effectivePlan(referenceDate: Date = Date()) -> MemberPlan {
        if IsEnableLogin {
            guard let profile = Storage.profileInfo else { return .free }
            let expiry = parseServerDate(profile.membership)
            return effectivePlan(plan: profile.memberPlan,
                                 isTutor: profile.isTutor || profile.isEmailZoom,
                                 membershipExpiry: expiry,
                                 referenceDate: referenceDate)
        }
        guard let purchase = CurrentMembershipType else { return .free }
        let plan = plan(for: purchase)

        // A guest has no server-side `membership` date, so the app
        // uses the LOCAL purchase date.  The rule is the same as the
        // backend's for a signed-in student: the plan covers the
        // exam in that month, and expires once it has been sat.
        //
        // A guest who bought the July plan in December 2026 is
        // sitting for the JULY 2027 exam, so the expiry is that
        // exam -- not the July exam that has already gone.
        let purchaseDate = Storage.guestPurchaseDate
        let expiry: Date?
        if let purchaseDate {
            var components = RoadExamPolicy.calendar.dateComponents([.year, .month], from: purchaseDate)
            components.day = 1
            let month = components.month ?? 0
            let year = components.year ?? 0
            // The exam in the purchase month; if that month's exam
            // has already gone, it is the same exam next year.
            let exam = RoadExam.forPurchase(purchase)
            expiry = exam.flatMap { examDate in
                var year = year
                if let thisYear = examDate.date(inYear: year),
                   let today = RoadExamPolicy.startOfDay(referenceDate),
                   let examDay = RoadExamPolicy.startOfDay(thisYear),
                   today > examDay {
                    year += 1
                }
                return examDate.date(inYear: year)
            }
        } else {
            // No stored purchase date (an old install).  Fall back
            // to the next occurrence of the exam.
            expiry = RoadExam.forPurchase(purchase)?.nextDate(after: referenceDate)
        }

        return effectivePlan(plan: plan,
                             isTutor: false,
                             membershipExpiry: expiry,
                             referenceDate: referenceDate)
    }

    /// The `MemberPlan` for a guest's in-app purchase.
    static func plan(for purchase: InAppPurchaseMonth) -> MemberPlan {
        switch purchase {
        case .ProBarFeb:  return .proBarFeb
        case .ProBarJul:  return .proBarJul
        case .BabyBarJun: return .babybarJun
        case .BabyBarOct: return .babybarOct
        }
    }

    /// Apply the expiry to a freshly-fetched profile.
    ///
    /// This is the PURE version: it takes a profile and returns the
    /// profile the app should actually store.  It is what
    /// `Storage.profileInfo`'s setter calls, so a server refresh can
    /// never resurrect an expired paid plan.
    ///
    /// It must NOT write to `Storage` itself -- that would recurse
    /// back through the setter.
    static func resolveExpiry(for profile: ProfileInfoM,
                              referenceDate: Date = Date()) -> ProfileInfoM {
        // A tutor is never downgraded: their access rolls from one
        // Bar Exam to the next instead of expiring.
        guard !profile.isTutor, !profile.isEmailZoom else { return profile }
        guard profile.memberPlan != .free else { return profile }

        let expiry = parseServerDate(profile.membership)
        guard isExpired(plan: profile.memberPlan,
                        isTutor: false,
                        membershipExpiry: expiry,
                        referenceDate: referenceDate) else {
            return profile
        }
        return profile.withMemberPlan(.free)
    }

    /// Apply the expiry to the app's cached state.
    ///
    /// Called when the app becomes active.  The setter already
    /// re-applies the expiry on every profile write, so this is a
    /// belt-and-braces check for the case where the app has been
    /// backgrounded across the exam date without any profile
    /// refresh happening.
    ///
    /// - Returns: whether the plan expired on this call.
    @discardableResult
    static func applyExpiryIfNeeded(referenceDate: Date = Date()) -> Bool {
        guard IsEnableLogin else { return false }
        guard let profile = Storage.profileInfo else { return false }

        let resolved = resolveExpiry(for: profile, referenceDate: referenceDate)
        guard resolved.memberPlan != profile.memberPlan else { return false }

        // The plan has expired: the student is Free from here on.
        Storage.profileInfo = resolved
        return true
    }

    /// Parse the server's `membership` date.
    ///
    /// The backend serialises it as an ISO-8601 timestamp with a
    /// timezone offset, e.g. "2021-08-22T09:10:30.899239-07:00".
    /// `ISO8601DateFormatter` does not read that fractional-second
    /// form by default, so the offset is parsed explicitly.
    static func parseServerDate(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }

        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) { return date }

        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }

        // Fall back to the first 19 characters, "2021-08-22T09:10:30",
        // which every backend timestamp starts with.
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        formatter.timeZone = TimeZone.current
        return formatter.date(from: String(raw.prefix(19)))
    }

    /// The countdown a tutor should be shown.
    ///
    /// Tutors never expire; their countdown rolls from the February
    /// Bar Exam to the July one and back.
    static func tutorCountdownExam(referenceDate: Date = Date()) -> RoadExam {
        RoadExamPolicy.nextExam(forTutor: referenceDate)
    }
}

extension ProfileInfoM {
    /// A copy of the profile with a different membership plan.
    ///
    /// Used by the expiry service, which cannot change the plan on
    /// the server (the endpoint does not accept it) but must make the
    /// app's own view of the plan consistent.
    func withMemberPlan(_ plan: MemberPlan) -> ProfileInfoM {
        ProfileInfoM(id: id,
                     email: email,
                     avatar: avatar,
                     name: name,
                     state: state,
                     memberPlan: plan,
                     memberPlanSimple: memberPlanSimple,
                     membership: membership,
                     lastSectionName: lastSectionName,
                     points: points,
                     phone: phone,
                     essayCount: essayCount,
                     mptCount: mptCount,
                     isTutor: isTutor,
                     isEmailZoom: isEmailZoom,
                     currentMixedMbeSection: currentMixedMbeSection,
                     currentDraftingSectionId: currentDraftingSectionId,
                     currentCounselingSectionId: currentCounselingSectionId,
                     currentNgSptSectionId: currentNgSptSectionId,
                     currentNgLrptSectionId: currentNgLrptSectionId,
                     currentNgMcq1ChoiceSectionId: currentNgMcq1ChoiceSectionId,
                     currentNgMcq2ChoiceSectionId: currentNgMcq2ChoiceSectionId,
                     currentDraftingSectionName: currentDraftingSectionName,
                     currentCounselingSectionName: currentCounselingSectionName,
                     currentNgSptSectionName: currentNgSptSectionName,
                     currentNgLrptSectionName: currentNgLrptSectionName,
                     currentNgMcq1ChoiceSectionName: currentNgMcq1ChoiceSectionName,
                     currentNgMcq2ChoiceSectionName: currentNgMcq2ChoiceSectionName)
    }
}
