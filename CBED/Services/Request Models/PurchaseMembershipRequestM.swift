//
//  PurchaseMembershipRequestM.swift
//  CBED
//
//  Created by Jimmy Hoang on 30/07/2021.
//

import Foundation

struct PurchaseMembershipRequestM: BaseRequestM, Encodable {
    let receiptData: String
    /// V261216 -- the referral loop's attribution.
    ///
    /// `referralCode` is the code of the student who referred the
    /// BUYER, and `campaign` is the campaign the purchase came from.
    /// The backend records both on the transaction, so a purchase can
    /// be attributed even if the referred student never finished the
    /// challenge drill.
    ///
    /// They are optional: an ordinary purchase with no referral sends
    /// neither, and the backend stores a blank.
    let referralCode: String?
    let campaign: String?
    
    enum CodingKeys: String, CodingKey {
        case receiptData = "receipt_data"
        case referralCode = "referral_code"
        case campaign = "campaign"
    }
}
