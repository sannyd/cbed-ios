//
//  ReferralService.swift
//  CBED
//
//  V261216 -- the iOS half of the viral referral loop.
//
//  This file holds everything the referral loop needs that is NOT a
//  screen:
//
//    * the constants (the host, the challenge path, the claim path)
//    * the share-link builder
//    * the persisted "I arrived through a referral" state
//    * the claim call
//
//  The flow, end to end:
//
//    1. A student shares a link built by `ReferralService.shareLink`.
//       It carries their referral code, the section the drill came
//       from and the score they got.
//    2. A friend taps it.  The link opens the challenge page on
//       `api.barexamdrills.com`, which shows an OpenGraph card and
//       sends them to the App Store -- or, if they already have the
//       app, straight into the challenge drill.
//    3. The app is launched with `/challenge/<code>`.  `SceneDelegate`
//       catches it and stores the code in `UserDefaults`.
//    4. The student signs in and finishes the 10-question drill.
//    5. The app POSTs `/api/referrals/claim/`, which attaches the
//       referrer and increments their `successful_referrals`.
//
//  Step 5 is deliberately AFTER the drill: a referral only counts
//  once the new student has actually done something, which is what
//  makes it hard to game.
//

import Foundation
import RxSwift
import Alamofire

// MARK: - Constants

enum ReferralConstants {

    /// The host that serves the challenge page and the AASA file.
    ///
    /// It is the API host, because that is the host the backend
    /// actually controls.  The marketing site is a Squarespace
    /// install whose DNS cannot be pointed here, so it cannot serve
    /// the challenge page.
    static let host = "api.barexamdrills.com"

    /// The challenge page's path.
    static let challengePath = "/challenge/"

    /// The app's own URL scheme, used for the link inside the app.
    static let scheme = "barexamdrills"

    /// The claim endpoint, relative to the API root.
    static let claimPath = "/referrals/claim"

    /// The App Store link, used as the fallback when the student has
    /// no referral code yet.
    static let appStoreURL = "https://apps.apple.com/us/app/bar-exam-drills/id1466447387"

    /// The campaign token recorded on the purchase.
    ///
    /// It is what makes the purchase attributable in the backend's
    /// own `transactions_transaction.campaign` column.
    static let campaign = "referral"

    /// The campaign token recorded when the student arrived through a
    /// referral link.
    static let referralCampaign = "referral"
}

// MARK: - The persisted referral state

/// The referral state that survives an app launch.
///
/// It is stored in `UserDefaults` rather than in `Storage`, because it
/// is a short-lived, single-value handoff: the app is launched by a
/// link, it catches the link, and it uses the code later, once the
/// student has signed in and finished the drill.
enum ReferralState {

    /// The `UserDefaults` key for the referral code.
    static let codeKey = "referral_ref_code"

    /// The `UserDefaults` key for the section the challenge drill
    /// came from.
    static let sectionKey = "referral_section_id"

    /// The `UserDefaults` key for the score on the challenge drill.
    static let scoreKey = "referral_score"

    /// The referral code the student arrived with, if any.
    static var code: String? {
        get { UserDefaults.standard.string(forKey: codeKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: codeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: codeKey)
            }
        }
    }

    /// The section id the challenge drill came from, if any.
    static var sectionId: Int? {
        get {
            guard let raw = UserDefaults.standard.object(forKey: sectionKey) as? Int else { return nil }
            return raw
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: sectionKey)
            } else {
                UserDefaults.standard.removeObject(forKey: sectionKey)
            }
        }
    }

    /// The score on the challenge drill, if any.
    static var score: Int? {
        get {
            guard let raw = UserDefaults.standard.object(forKey: scoreKey) as? Int else { return nil }
            return raw
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: scoreKey)
            } else {
                UserDefaults.standard.removeObject(forKey: scoreKey)
            }
        }
    }

    /// The `UserDefaults` key for the "the drill has been launched"
    /// flag.
    private static let launchedKey = "referral_drill_launched"

    /// Whether the challenge drill has already been launched for this
    /// referral.
    ///
    /// V261217 -- this stops a re-launch loop.
    ///
    /// The drill is launched from several places (the Home screen's
    /// `viewDidAppear`, the `SceneDelegate` on a warm launch, the
    /// profile-ready notification).  If the student backs out of the
    /// drill without finishing it, the referral code is still
    /// pending, and the next `viewDidAppear` would launch the drill
    /// all over again -- and again on every return to Home.
    ///
    /// The flag makes the drill a ONE-TIME launch per referral.  It is
    /// cleared along with the rest of the state when the referral is
    /// claimed.
    static var hasLaunchedDrill: Bool {
        get { UserDefaults.standard.bool(forKey: launchedKey) }
        set { UserDefaults.standard.set(newValue, forKey: launchedKey) }
    }

    /// Forget everything.
    ///
    /// It is called once the referral has been claimed, so a second
    /// drill does not try to claim the same code again.
    static func clear() {
        code = nil
        sectionId = nil
        score = nil
        hasLaunchedDrill = false
    }
}

// MARK: - The referrer's rewards

/// The rewards the referral loop earns.
enum ReferralRewards {

    /// The `UserDefaults` key for the persisted unlock.
    private static let unlockKey = "referral_managing_partner_unlocked"

    /// Whether the student has earned the "Managing Partner" avatar
    /// style.
    ///
    /// It is unlocked at ONE successful referral -- the backend's own
    /// `has_mentor_badge` flag, which is `successful_referrals >= 1`.
    ///
    /// The unlock is PERSISTED as well as read from the profile.
    /// `successful_referrals` only ever goes up, so once earned the
    /// style is earned for good -- but the profile is not loaded
    /// during the first moments of the app, and a student who has
    /// earned the style must not see it flicker back to Neutral while
    /// their profile loads.
    static var hasManagingPartnerUnlocked: Bool {
        if Storage.profileInfo?.hasMentorBadge == true {
            UserDefaults.standard.set(true, forKey: unlockKey)
            return true
        }
        return UserDefaults.standard.bool(forKey: unlockKey)
    }

    /// Whether a scoreboard row should carry the gold MENTOR badge.
    ///
    /// It is the row's own flag, so a leaderboard row is badged from
    /// the leaderboard payload and the student's own row is badged
    /// from the profile.
    static func hasMentorBadge(for entry: ScoreM) -> Bool {
        entry.hasMentorBadge
    }
}

// MARK: - The link builder

enum ReferralService {

    /// The share link for a student with a referral code.
    ///
    /// It points at the challenge page on the API host, and carries
    /// the section and the score so the friend lands in the SAME
    /// drill the sharer just finished.
    ///
    /// It returns nil when the student has no referral code -- which
    /// happens for a guest who has not signed in, and for a student
    /// on an older backend.  The caller then shares the plain App
    /// Store link instead.
    static func shareLink(referralCode: String?,
                          sectionId: Int?,
                          score: Int?) -> URL? {
        guard let referralCode, !referralCode.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = ReferralConstants.host
        components.path = ReferralConstants.challengePath + referralCode

        var items = [URLQueryItem(name: "pt", value: "referral"),
                     URLQueryItem(name: "ct", value: referralCode)]
        if let sectionId {
            items.append(URLQueryItem(name: "section", value: String(sectionId)))
        }
        if let score {
            items.append(URLQueryItem(name: "score", value: String(score)))
        }
        components.queryItems = items

        return components.url
    }

    /// The link the app opens for a challenge, when the student
    /// already has the app.
    ///
    /// It carries the code, the section and the score, so the app can
    /// launch straight into the right drill.
    static func appLink(referralCode: String,
                        sectionId: Int?,
                        score: Int?) -> URL? {
        var components = URLComponents()
        components.scheme = ReferralConstants.scheme
        components.host = "challenge"
        components.path = "/\(referralCode)"

        var items: [URLQueryItem] = []
        if let sectionId {
            items.append(URLQueryItem(name: "section", value: String(sectionId)))
        }
        if let score {
            items.append(URLQueryItem(name: "score", value: String(score)))
        }
        if !items.isEmpty { components.queryItems = items }

        return components.url
    }

    /// The referral code and section from an incoming URL.
    ///
    /// It handles BOTH shapes:
    ///
    ///   * the universal link -- `https://api.barexamdrills.com/challenge/CODE/?section=1`
    ///   * the app's own scheme -- `barexamdrills://challenge/CODE/?section=1`
    ///
    /// and returns nil for anything that is not a challenge link, so
    /// an unrelated deep link is simply ignored.
    static func parse(_ url: URL) -> (code: String, sectionId: Int?, score: Int?)? {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let components else { return nil }

        // The path is `/challenge/<code>` for both shapes.
        let parts = components.path.split(separator: "/").map(String.init)
        guard let codeIndex = parts.firstIndex(of: "challenge"), codeIndex + 1 < parts.count else {
            return nil
        }
        let code = parts[codeIndex + 1].uppercased()
        guard !code.isEmpty else { return nil }

        var sectionId: Int?
        var score: Int?
        for item in components.queryItems ?? [] {
            switch item.name {
            case "section":
                sectionId = Int(item.value ?? "")
            case "score":
                score = Int(item.value ?? "")
            default:
                break
            }
        }
        return (code, sectionId, score)
    }
}

// MARK: - The claim

/// The claim request.
struct ReferralClaimRequestM: Encodable {
    let code: String
    let section_id: Int?
    let score: Int?
}

/// The claim response.
struct ReferralClaimResponseM: Decodable {
    let claimed: Bool
    let already_counted: Bool?
    let referrer_code: String?
    let successful_referrals: Int?
    let has_mentor_badge: Bool?
}

/// The referral loop's network calls.
struct ReferralServiceAPI {
    let useCase: ProfileUseCase

    /// Claim the referral.
    ///
    /// It returns a failure -- rather than crashing -- when the
    /// student is not signed in, so a guest's drill still finishes
    /// normally.
    func claim(code: String,
               sectionId: Int?,
               score: Int?) -> Single<ReferralClaimResponseM> {
        let body = ReferralClaimRequestM(code: code, section_id: sectionId, score: score)
        return useCase.claimReferral(body: body)
    }
}
