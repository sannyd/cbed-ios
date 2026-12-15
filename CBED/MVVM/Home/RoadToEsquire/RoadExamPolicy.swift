//
//  RoadExamPolicy.swift
//  CBED
//
//  V261215 — the exam dates, and what happens to a paid plan once
//  its exam has been sat.
//
//  WHY THIS FILE EXISTS
//
//  The exam-date maths was duplicated in three places with three
//  different answers:
///
///    * `ScoreboardViewController` counted down to the LAST Tuesday
///      of the month,
///    * `NotificationScheduler` did the same thing again, and
///    * the BACKEND set `user.membership` to the 28th/30th of the
///      month, which is neither.
///
///  So this file is the single source of truth for:
///
///    * WHICH DATE an exam sits on.  The Bar Exam is the LAST
///      Tuesday of its month; the California Baby Bar (FYLSX) is the
///      FOURTH Tuesday of June / October.
///
///    * WHETHER a paid plan has EXPIRED.  A student keeps their plan
///      until the exam they bought it for has been sat, and after
///      that they drop back to Free.
///
///    * WHETHER the account is a TUTOR.  A tutor never expires --
//      their access rolls from one Bar Exam to the next instead.
//

import Foundation

// MARK: - Exam date

/// The exams the app knows about, and when they are sat.
enum RoadExam {
    /// The California Bar Exam: the LAST Tuesday of July.
    case july
    /// The Uniform Bar Exam: the LAST Tuesday of February.
    case february
    /// The California Baby Bar (FYLSX): the FOURTH Tuesday of June.
    case babyBarJune
    /// The California Baby Bar (FYLSX): the FOURTH Tuesday of October.
    case babyBarOctober

    /// The month this exam is sat in.
    var month: Int {
        switch self {
        case .july:           return 7
        case .february:       return 2
        case .babyBarJune:    return 6
        case .babyBarOctober: return 10
        }
    }

    /// Which TUESDAY of the month the exam is sat on.
    ///
    /// The Bar Exam is on the LAST Tuesday; the Baby Bar is on the
    /// FOURTH.  They are different rules, which is why the old
    /// shared "last Tuesday" helper could not be reused for both.
    var isLastTuesday: Bool {
        switch self {
        case .july, .february:     return true
        case .babyBarJune, .babyBarOctober: return false
        }
    }

    /// The human name of the exam.
    var name: String {
        switch self {
        case .july:           return "July Bar Exam"
        case .february:       return "February Bar Exam"
        case .babyBarJune:    return "June Baby Bar"
        case .babyBarOctober: return "October Baby Bar"
        }
    }

    /// The exam a membership plan is FOR.
    ///
    /// A plan names the exam it covers.  `nil` for Free, which covers
    /// no exam at all.
    static func forPlan(_ plan: MemberPlan) -> RoadExam? {
        switch plan {
        case .proBarJul:      return .july
        case .proBarFeb:      return .february
        case .babybarJun:     return .babyBarJune
        case .babybarOct:     return .babyBarOctober
        case .free:           return nil
        }
    }

    /// The exam a membership plan is FOR, for a guest's in-app
    /// purchase.
    static func forPurchase(_ purchase: InAppPurchaseMonth) -> RoadExam? {
        switch purchase {
        case .ProBarJul:  return .july
        case .ProBarFeb:  return .february
        case .BabyBarJun: return .babyBarJune
        case .BabyBarOct: return .babyBarOctober
        }
    }

    /// The exam date in a given year.
    func date(inYear year: Int, calendar: Calendar = RoadExamPolicy.calendar) -> Date? {
        if isLastTuesday {
            return lastTuesday(ofMonth: month, year: year, calendar: calendar)
        }
        return nthTuesday(ofMonth: month, year: year, ordinal: 4, calendar: calendar)
    }

    /// The NEXT time this exam is sat, on or after `referenceDate`.
    ///
    /// Once the exam has passed, it rolls into the following year.
    func nextDate(after referenceDate: Date = Date(),
                  calendar: Calendar = RoadExamPolicy.calendar) -> Date? {
        let year = calendar.component(.year, from: referenceDate)
        for candidate in [year, year + 1] {
            guard let date = date(inYear: candidate, calendar: calendar) else { continue }
            if date >= referenceDate { return date }
        }
        return nil
    }

    /// The MOST RECENT time this exam was sat, on or before
    /// `referenceDate`.
    ///
    /// This is what an expiry check needs: "has the exam already
    /// happened?"
    func mostRecentDate(before referenceDate: Date = Date(),
                        calendar: Calendar = RoadExamPolicy.calendar) -> Date? {
        let year = calendar.component(.year, from: referenceDate)
        for candidate in [year, year - 1] {
            guard let date = date(inYear: candidate, calendar: calendar) else { continue }
            if date <= referenceDate { return date }
        }
        return nil
    }

    // MARK: Tuesday helpers

    /// The LAST Tuesday of a month.
    func lastTuesday(ofMonth month: Int, year: Int, calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month + 1
        components.day = 0
        guard let lastDayOfMonth = calendar.date(from: components) else { return nil }

        var date = lastDayOfMonth
        while calendar.component(.weekday, from: date) != RoadExamPolicy.tuesdayWeekday {
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: date) else { return nil }
            date = previousDay
        }
        return RoadExamPolicy.startOfDay(date, calendar: calendar)
    }

    /// The Nth Tuesday of a month, e.g. the 4th Tuesday of June.
    func nthTuesday(ofMonth month: Int, year: Int, ordinal ordinalToFind: Int, calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        guard var date = calendar.date(from: components) else { return nil }

        var tuesdays = 0
        for _ in 0..<31 {
            if calendar.component(.weekday, from: date) == RoadExamPolicy.tuesdayWeekday {
                tuesdays += 1
                if tuesdays == ordinalToFind {
                    return RoadExamPolicy.startOfDay(date, calendar: calendar)
                }
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = nextDay
        }
        return nil
    }
}

// MARK: - Policy

/// The rules for when a paid plan expires, and for tutors.
enum RoadExamPolicy {

    /// The shared calendar.
    ///
    /// Gregorian with the device's timezone, because the exam dates
    /// are the dates the student sees on the wall.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// `Calendar`'s weekday for a Tuesday.
    static let tuesdayWeekday = 3

    /// Midnight on the given day.
    static func startOfDay(_ date: Date, calendar: Calendar = RoadExamPolicy.calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = 0
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }

    /// The days from today until the exam, or nil when there is no
    /// exam.
    static func daysUntilExam(_ exam: RoadExam,
                        referenceDate: Date = Date()) -> Int? {
        guard let examDate = exam.nextDate(after: referenceDate) else { return nil }
        let startOfToday = RoadExamPolicy.startOfDay(referenceDate)!
        let startOfExam = RoadExamPolicy.startOfDay(examDate)!
        let days = RoadExamPolicy.calendar.dateComponents([.day],
                                                           from: startOfToday,
                                                           to: startOfExam).day
        return max(days ?? 0, 0)
    }

    /// The date a student's plan runs out.
    ///
    /// A student buys a plan for ONE exam cycle.  The backend
    /// encodes which one in `membership`: it sets it to the 28th or
    /// 30th of that exam's month, rolling forward a year when the
    /// month has already passed.  So a student who buys the July
    /// plan in December 2026 has `membership = 2027-07-30` and is
    /// sitting for the JULY 2027 exam.
    ///
    /// That matters, because "the most recent July exam" would be
    /// July 2026 -- already gone -- and would expire them a whole
    /// year early.  So the plan's expiry is the exam in the month
    /// the SERVER says, not the most recent exam of that name.
    ///
    /// - Returns: the date the plan expires, or nil when it does not
    ///   expire (Free, or no server date to go on).
    static func expiryDate(plan: MemberPlan,
                    membershipExpiry: Date? = nil,
                    referenceDate: Date = Date(),
                    calendar: Calendar = RoadExamPolicy.calendar) -> Date? {
        guard let exam = RoadExam.forPlan(plan) else { return nil }
        guard let expiry = membershipExpiry else { return nil }

        let serverMonth = calendar.component(.month, from: expiry)
        let serverYear = calendar.component(.year, from: expiry)

        if serverMonth == exam.month {
            // A purchase-backed row: the expiry is that cycle's exam.
            return exam.date(inYear: serverYear, calendar: calendar)
        }

        // A LEGACY row, where `membership` is the signup default
        // rather than a purchase date.
        //
        // `membership` is a `DateTimeField(default=timezone.now)`, so
        // every account that has NOT bought a plan carries the day it
        // was CREATED -- in an arbitrary month, usually not the
        // exam's month.
        //
        // The old rule read those rows as "the server's own date is
        // the expiry", which expired them the day after they signed
        // up.  The real October Baby Bar account on the backend
        // (`sanny.do@gmail.com`, `membership = 2023-03-18`) was
        // therefore read as EXPIRED and the app showed it as `.free`
        // -- a paying student with no access and no explanation.
        //
        // So a `membership` date that is NOT in the exam's month is
        // treated as the SIGNUP DATE, not as an expiry.  The plan
        // then runs to the NEXT occurrence of its own exam, which is
        // what a student who bought it is actually sitting.
        //
        // The reference is NOW, not the signup date: the row does not
        // say when they bought the plan, and the only date that
        // answers "which exam are they sitting?" is the one coming
        // up.  Anchoring on the signup date would have expired the
        // October Baby Bar account in October 2023.
        guard let next = exam.nextDate(after: referenceDate, calendar: calendar) else {
            return exam.date(inYear: serverYear, calendar: calendar)
        }
        return next
    }

    /// Whether a paid plan has EXPIRED.
    ///
    /// A student keeps their plan until the exam they bought it for
    /// has been sat.  After that they drop back to Free.
    ///
    /// - Parameters:
    ///   - plan: the student's plan.
    ///   - isTutor: whether the account is a tutor.
    ///   - membershipExpiry: the server's `membership` date.
    ///   - referenceDate: "now".
    static func hasExpired(plan: MemberPlan,
                    isTutor: Bool = false,
                    membershipExpiry: Date? = nil,
                    referenceDate: Date = Date()) -> Bool {
        // A tutor NEVER expires.  Their access rolls from one Bar
        // Exam to the next instead (see `nextExam(forTutor:)`).
        if isTutor { return false }

        // Free has nothing to expire.
        guard let expiry = expiryDate(plan: plan,
                                      membershipExpiry: membershipExpiry,
                                      referenceDate: referenceDate) else {
            return false
        }

        // The plan is over once its day has passed.  On the day
        // itself the student is still sitting the exam.
        let startOfToday = RoadExamPolicy.startOfDay(referenceDate)!
        let startOfExpiry = RoadExamPolicy.startOfDay(expiry)!
        return startOfToday > startOfExpiry
    }

    /// The exam a TUTOR counts down to.
    ///
    /// A tutor's countdown follows the Bar Exam cycle: they roll from
    /// February to July and back, and they are never downgraded to
    /// Free.
    ///
    /// Once the February Bar Exam has passed, the target is July; once
    /// July has passed, it is the next February.
    static func nextExam(forTutor referenceDate: Date = Date()) -> RoadExam {
        let february = RoadExam.february
        let july = RoadExam.july

        let februaryDate = february.nextDate(after: referenceDate)
        let julyDate = july.nextDate(after: referenceDate)

        switch (februaryDate, julyDate) {
        case let (f?, j?):
            // The earlier upcoming exam wins.
            return f <= j ? .february : .july
        case (.some, .none):
            return .february
        case (.none, .some):
            return .july
        default:
            return .july
        }
    }
}
