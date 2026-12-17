//
//  Storage+.swift
//  CantecCentral
//
//  Created by Jimmy Hoang on 2/25/21.
//

import Foundation
import UIKit

enum AppTheme: Int, CaseIterable {
    case system
    case light
    case dark
    
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system:
            return .unspecified
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}

enum AppFontSize: Int, CaseIterable {
    case small
    case medium
    case large
    case extraLarge
    
    var title: String {
        switch self {
        case .small:
            return "Small"
        case .medium:
            return "Medium"
        case .large:
            return "Large"
        case .extraLarge:
            return "Extra Large"
        }
    }
    
    var scale: CGFloat {
        switch self {
        case .small:
            return 0.9
        case .medium:
            return 1.0
        case .large:
            return 1.15
        case .extraLarge:
            return 1.3
        }
    }
}

extension Storage {
    static var appFontSize: AppFontSize {
        get {
            guard let rawValue = UserDefaults.standard.object(forKey: StorageKey.appFontSize.rawValue) as? Int,
                  let fontSize = AppFontSize(rawValue: rawValue) else {
                return .medium
            }
            return fontSize
        }
        set {
            UserDefaults.standard.setValue(newValue.rawValue, forKey: StorageKey.appFontSize.rawValue)
        }
    }
    
    static var appTheme: AppTheme {
        get {
            guard let rawValue = UserDefaults.standard.object(forKey: StorageKey.appTheme.rawValue) as? Int,
                  let theme = AppTheme(rawValue: rawValue) else {
                return .system
            }
            return theme
        }
        set {
            UserDefaults.standard.setValue(newValue.rawValue, forKey: StorageKey.appTheme.rawValue)
        }
    }
    
    static var isEnableFaceID: Bool {
        get {
            if UserDefaults.standard.object(forKey: StorageKey.isEnableFaceID.rawValue) == nil {
                return false
            } else {
                return UserDefaults.standard.bool(forKey: StorageKey.isEnableFaceID.rawValue)
            }
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.isEnableFaceID.rawValue)
        }
    }

    static var isButtonSoundEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: StorageKey.isButtonSoundEnabled.rawValue) == nil {
                return true
            } else {
                return UserDefaults.standard.bool(forKey: StorageKey.isButtonSoundEnabled.rawValue)
            }
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.isButtonSoundEnabled.rawValue)
        }
    }

    /// V261213: the "Background music" switch.
    ///
    /// Defaults to `false` -- background music is opt-in, so the app never
    /// starts making noise behind the student's back.
    static var isBackgroundMusicEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: StorageKey.isBackgroundMusicEnabled.rawValue) == nil {
                return false
            } else {
                return UserDefaults.standard.bool(forKey: StorageKey.isBackgroundMusicEnabled.rawValue)
            }
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.isBackgroundMusicEnabled.rawValue)
        }
    }

    /// V261213: the background-music track the student picked.
    ///
    /// Defaults to `.arcadeHype` -- the most upbeat loop, and the one
    /// that best matches "I am here to work". A stored value that no
    /// longer maps to a known track (e.g. after a future release drops
    /// a track) falls back to the default rather than leaving the app
    /// with no music at all.
    static var selectedBGMTrack: AudioFeedbackManager.BGMTrack {
        get {
            let key = StorageKey.selectedBGMTrack.rawValue
            guard let raw = UserDefaults.standard.string(forKey: key),
                  let track = AudioFeedbackManager.BGMTrack(rawValue: raw) else {
                return .arcadeHype
            }
            return track
        }
        set {
            UserDefaults.standard.setValue(newValue.rawValue,
                                           forKey: StorageKey.selectedBGMTrack.rawValue)
        }
    }

    /// V261213: the level id whose unlock celebration is still pending.
    ///
    /// The backend advances the student's section pointer only when a
    /// section is graded >= 90%. The iOS app cannot see that transition
    /// directly (the pointer lives on the server), so the exam records
    /// the pending celebration here and the LEVEL screens fire it the
    /// next time the student looks at them -- which is where the newly
    /// unlocked content actually becomes visible.
    ///
    /// Stored as a raw Int in UserDefaults.
    static var pendingLevelUpLevelID: Int? {
        get {
            let value = UserDefaults.standard.object(forKey: StorageKey.pendingLevelUpLevelID.rawValue)
            return value as? Int
        }
        set {
            if let newValue {
                UserDefaults.standard.setValue(newValue, forKey: StorageKey.pendingLevelUpLevelID.rawValue)
            } else {
                UserDefaults.standard.removeObject(forKey: StorageKey.pendingLevelUpLevelID.rawValue)
            }
        }
    }

    /// V261215 — the student's chosen "Road to Esquire" avatar
    /// silhouette (feminine / masculine / neutral).
    ///
    /// Stored as a raw String in UserDefaults. `nil` means the student
    /// has NOT chosen yet — which is what drives the first-visit
    /// picker. Once chosen it is always set, so the getter never
    /// returns nil and the rest of the app can rely on a concrete
    /// style.
    static var avatarStyle: AvatarStyle? {
        get {
            let value = UserDefaults.standard.object(forKey: StorageKey.avatarStyle.rawValue)
            guard let raw = value as? String else { return nil }
            return AvatarStyle(rawValue: raw)
        }
        set {
            if let newValue {
                UserDefaults.standard.setValue(newValue.rawValue,
                                              forKey: StorageKey.avatarStyle.rawValue)
            } else {
                UserDefaults.standard.removeObject(forKey: StorageKey.avatarStyle.rawValue)
            }
        }
    }

    /// The chosen avatar style, defaulting to `.neutral` when the
    /// student has not picked one yet.
    ///
    /// V261216 -- a LOCKED style (the "Managing Partner") falls back
    /// to `.neutral` when the student has not earned it.  The style
    /// can only have been stored by a student who had earned it, but
    /// the check keeps the invariant local: a locked style is never
    /// rendered for a student who does not have it.
    static var resolvedAvatarStyle: AvatarStyle {
        let style = avatarStyle ?? .neutral
        if style.isLockedStyle && !ReferralRewards.hasManagingPartnerUnlocked {
            return .neutral
        }
        return style
    }

    /// V261215 — the zone index the student has just finished, pending
    /// the level-up fanfare.
    ///
    /// The exam records this when a student passes the 8th (last)
    /// section of a zone. The map screen fires the confetti and fanfare
    /// the next time it appears — which is where the newly earned rank
    /// is visible.
    ///
    /// Stored as a raw Int in UserDefaults.
    static var pendingRoadZoneCelebration: Int? {
        get {
            let value = UserDefaults.standard.object(forKey: StorageKey.pendingRoadZoneCelebration.rawValue)
            return value as? Int
        }
        set {
            if let newValue {
                UserDefaults.standard.setValue(newValue, forKey: StorageKey.pendingRoadZoneCelebration.rawValue)
            } else {
                UserDefaults.standard.removeObject(forKey: StorageKey.pendingRoadZoneCelebration.rawValue)
            }
        }
    }

    static var isNotificationTestingEnabled: Bool {
        get {
            return UserDefaults.standard.bool(forKey: StorageKey.isNotificationTestingEnabled.rawValue)
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.isNotificationTestingEnabled.rawValue)
        }
    }

    static var isAppIconTestingEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: StorageKey.isAppIconTestingEnabled.rawValue)
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.isAppIconTestingEnabled.rawValue)
        }
    }

    static var faceIDExpireDate: Date? {
        get {
            return UserDefaults.standard.object(forKey: StorageKey.faceIDExpireDate.rawValue) as? Date
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.faceIDExpireDate.rawValue)
        }
    }

    static var lastOpenedAt: Date? {
        get {
            return UserDefaults.standard.object(forKey: StorageKey.lastOpenedAt.rawValue) as? Date
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: StorageKey.lastOpenedAt.rawValue)
        }
    }
    
    static var accessToken: String? {
        get {
            guard let data = Storage.get(key: StorageKey.accessToken.rawValue, storageType: .userDefault),
                  let valueString = String(data: data, encoding: .utf8) else {
                return nil
            }
            return valueString
        }
        set {
            guard let data = newValue?.data(using: .utf8, allowLossyConversion: false) else {
                return
            }
            Storage.set(value: data, forKey: StorageKey.accessToken.rawValue, storageType: .userDefault)
        }
    }
    
    static var currentLevel: String? {
        get {
            guard let data = UserDefaults(suiteName: "group.com.cbed.share")?.data(forKey: StorageKey.currentLevel.rawValue),
                  let valueString = String(data: data, encoding: .utf8) else {
                return nil
            }
            return valueString
        }
        set {
            guard let data = newValue?.data(using: .utf8, allowLossyConversion: false) else {
                return
            }
            UserDefaults(suiteName: "group.com.cbed.share")?.set(data, forKey: StorageKey.currentLevel.rawValue)
        }
    }
    
    static var refreshToken: String? {
        get {
            guard let data = Storage.get(key: StorageKey.refreshToken.rawValue, storageType: .userDefault),
                  let valueString = String(data: data, encoding: .utf8) else {
                return nil
            }
            return valueString
        }
        set {
            guard let data = newValue?.data(using: .utf8, allowLossyConversion: false) else {
                return
            }
            Storage.set(value: data, forKey: StorageKey.refreshToken.rawValue, storageType: .userDefault)
        }
    }
    
    static var examLocation: ExamLocation {
        get {
            guard let data = Storage.get(key: StorageKey.examLocation.rawValue, storageType: .userDefault),
                  let valueString = String(data: data, encoding: .utf8),
                  let location = ExamLocation(rawValue: valueString) else {
                return ExamLocation.defaultLocation
            }
            guard location.isSelectable else {
                return ExamLocation.defaultLocation
            }
            return location
        }
        set {
            let selectableLocation = newValue.isSelectable ? newValue : ExamLocation.defaultLocation
            guard let data = selectableLocation.rawValue.data(using: .utf8, allowLossyConversion: false) else {
                return
            }
            Storage.set(value: data, forKey: StorageKey.examLocation.rawValue, storageType: .userDefault)
        }
    }

    /// V261213.1 — the exam location the student has EXPLICITLY chosen,
    /// or `nil` when they have never picked one.
    ///
    /// `examLocation` above collapses "never chosen" and "chose the
    /// default (MPRE)" into the same value, because an unset key falls
    /// back to `ExamLocation.defaultLocation`. That distinction matters
    /// when deciding whether a stale server-side `is_nextgen` flag
    /// should still be honoured: a student who never touched the picker
    /// must keep the server's cohort, but a student who deliberately
    /// picked MPRE has left the NextGen cohort and must not be held in
    /// it by a latched flag.
    ///
    /// Reads the raw stored value, so it reports exactly what the
    /// student picked.
    static var explicitExamLocation: ExamLocation? {
        guard let data = Storage.get(key: StorageKey.examLocation.rawValue, storageType: .userDefault),
              let valueString = String(data: data, encoding: .utf8),
              let location = ExamLocation(rawValue: valueString),
              location.isSelectable else {
            return nil
        }
        return location
    }
    
    /// The signed-in student's profile.
    ///
    /// V261215 -- the SETTER applies the post-exam expiry, so a
    /// server profile refresh can never resurrect an expired paid
    /// plan.
    ///
    /// The backend owns `member_plan`, and `/api/profile/update_info/`
    /// does NOT accept a plan field, so the server keeps reporting
    /// the plan the student bought even after their exam has been
    /// sat.  Every write of a freshly-fetched profile therefore
    /// re-applies the expiry rule, which is what
    /// `MembershipExpiryService` owns.
    ///
    /// Applying it HERE -- in the single setter every caller goes
    /// through -- covers all nine write sites at once: the App
    /// bootstrap, the Exam screen, the in-app purchase flow, Login,
    /// Settings, and the Update Profile screen.  A per-caller call
    /// would be one more place to forget.
    ///
    /// A TUTOR is never downgraded: their access rolls from one Bar
    /// Exam to the next instead of expiring.
    static var profileInfo: ProfileInfoM? {
        get {
            let userDefaults = UserDefaults.standard
            do {
                let user = try userDefaults.getObject(forKey: StorageKey.profileInfo.rawValue, castTo: ProfileInfoM.self)
                return user
            } catch {
                print(error.localizedDescription)
            }
            return nil
        }
        set {
            let userDefaults = UserDefaults.standard
            do {
                let resolved = newValue.map { MembershipExpiryService.resolveExpiry(for: $0) }
                try userDefaults.setObject(resolved, forKey: StorageKey.profileInfo.rawValue)
            } catch {
                Log.e(error.localizedDescription)
            }
        }
    }

    /// The date a guest bought their plan.
    ///
    /// V261215 -- a guest's membership has no server-side expiry
    /// date, so the purchase date is stored locally and used to work
    /// out which exam cycle the plan covers.
    static var guestPurchaseDate: Date? {
        get {
            guard let data = Storage.get(key: StorageKey.guestPurchaseDate.rawValue,
                                         storageType: .userDefault),
                  let value = String(data: data, encoding: .utf8) else {
                return nil
            }
            return ISO8601DateFormatter().date(from: value)
        }
        set {
            guard let newValue else {
                Storage.remove(key: StorageKey.guestPurchaseDate.rawValue, storageType: .userDefault)
                return
            }
            Storage.set(value: ISO8601DateFormatter().string(from: newValue).data(using: .utf8),
                        forKey: StorageKey.guestPurchaseDate.rawValue,
                        storageType: .userDefault)
        }
    }

    static var notificationSchedule: NotificationScheduler.ScheduleSettings? {
        get {
            let userDefaults = UserDefaults.standard
            do {
                return try userDefaults.getObject(forKey: StorageKey.notificationSchedule.rawValue,
                                                  castTo: NotificationScheduler.ScheduleSettings.self)
            } catch {
                return nil
            }
        }
        set {
            let userDefaults = UserDefaults.standard
            do {
                try userDefaults.setObject(newValue, forKey: StorageKey.notificationSchedule.rawValue)
            } catch {
                Log.e(error.localizedDescription)
            }
        }
    }
}
