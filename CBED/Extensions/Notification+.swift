//
//  Notification+.swift
//  CBED
//
//  Created by Jimmy Hoang on 8/23/21.
//

import Foundation

extension Notification.Name {
    static let PurchaseSuccessful = Notification.Name(rawValue: "PurchaseSuccessful")
    static let AppFontSizeDidChange = Notification.Name(rawValue: "AppFontSizeDidChange")
    /// V261215 — posted when the student changes their "Road to
    /// Esquire" avatar style, so the banner and the map screen both
    /// re-render without needing to be recreated.
    static let RoadToEsquireAvatarStyleChanged = Notification.Name(rawValue: "RoadToEsquireAvatarStyleChanged")
    /// V261216 — posted when the signed-in student's profile arrives,
    /// so a pending challenge drill can be launched.  A guest who
    /// tapped a challenge link and then signed in would otherwise
    /// never get the drill, because the first launch attempt had no
    /// token to fetch the section with.
    static let referralProfileReady = Notification.Name(rawValue: "referralProfileReady")
}
