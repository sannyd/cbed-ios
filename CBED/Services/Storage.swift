//
//  Storage.swift
//  CantecCentral
//
//  Created by Jimmy Hoang on 2/25/21.
//

import Foundation
import KeychainSwift

enum StorageKey: String {
    case accessToken
    case refreshToken
    case profileInfo
    case isEnableFaceID
    case isButtonSoundEnabled
    case isBackgroundMusicEnabled
    case selectedBGMTrack
    case pendingLevelUpLevelID
    case isNotificationTestingEnabled
    case isAppIconTestingEnabled
    case faceIDExpireDate
    case examLocation
    case currentLevel
    case appTheme
    case appFontSize
    case lastOpenedAt
    case notificationSchedule
    case avatarStyle
    case pendingRoadZoneCelebration
    /// V261215 -- the date a GUEST bought their plan.
    ///
    /// A guest has no server-side `membership` date, so the app
    /// stores the purchase date locally and derives the expiry the
    /// same way the backend does for a signed-in student: the exam in
    /// that month.
    case guestPurchaseDate
}

enum StorageType {
    case userDefault
    case keychain
}

protocol StorageProtocol {
    static func set(value: Data?, forKey key: String, storageType type: StorageType)
    static func get(key: String, storageType type: StorageType) -> Data?
    static func remove(key: String, storageType type: StorageType)
    static func removeAll()
}

struct Storage: StorageProtocol {
    static func set(value: Data?, forKey key: String, storageType type: StorageType) {
        guard let value = value else {
            return
        }
        switch type {
        case .userDefault:
            UserDefaults.standard.set(value, forKey: key)
        case .keychain:
            KeychainSwift().set(value, forKey: key)
        }
    }
    
    static func get(key: String, storageType type: StorageType) -> Data? {
        switch type {
        case .userDefault:
            return UserDefaults.standard.value(forKey: key) as? Data
        case .keychain:
            return KeychainSwift().getData(key)
        }
    }
    
    static func remove(key: String, storageType type: StorageType) {
        switch type {
        case .userDefault:
            UserDefaults.standard.setValue(nil, forKey: key)
        case .keychain:
            KeychainSwift().delete(key)
        }
    }
    
    static func removeAll() {
        let savedTheme = Storage.appTheme
        let savedFontSize = Storage.appFontSize
        let isButtonSoundEnabled = Storage.isButtonSoundEnabled
        // V261213 — preserve the new audio / celebration state across a
        // storage wipe, the same way the theme and sound settings are.
        let isBackgroundMusicEnabled = Storage.isBackgroundMusicEnabled
        let selectedBGMTrack = Storage.selectedBGMTrack
        let pendingLevelUpLevelID = Storage.pendingLevelUpLevelID
        let dictionary = UserDefaults.standard.dictionaryRepresentation()
        dictionary.keys.forEach { key in
            UserDefaults.standard.removeObject(forKey: key)
        }
        Storage.appTheme = savedTheme
        Storage.appFontSize = savedFontSize
        Storage.isButtonSoundEnabled = isButtonSoundEnabled
        Storage.isBackgroundMusicEnabled = isBackgroundMusicEnabled
        Storage.selectedBGMTrack = selectedBGMTrack
        Storage.pendingLevelUpLevelID = pendingLevelUpLevelID
    }
}
