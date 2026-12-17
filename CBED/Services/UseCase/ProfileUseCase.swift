//
//  UserUseCase.swift
//  CBED
//
//  Created by Jimmy Hoang on 16/07/2021.
//

import RxSwift
import Alamofire

protocol ProfileUseCase {
    func getProfileInfo() -> Single<ProfileInfoM>
    func updateProfileInfo(request: UpdateProfileRequestM,
                           imageData: Data?) -> Single<ProfileInfoM>
    /// V261216 -- claim a referral.
    ///
    /// It is on this protocol rather than a new one because the claim
    /// is a PROFILE-shaped call: it attaches a referrer to the signed
    /// in student and changes their referral state.
    func claimReferral(body: ReferralClaimRequestM) -> Single<ReferralClaimResponseM>
}

extension ProfileUseCase {
    /// Fetch the student's profile.
    ///
    /// V261213 — in guest mode ("alternative config" / "Newcomer") there
    /// is no signed-in user, so this request would be refused by
    /// `JWTAccessTokenAdapter` before it reached the network. The
    /// refusal surfaced as the false "There appears to be no internet
    /// connectivity" alert.
    ///
    /// The profile is now fetched ONLY when there is a token to send.
    /// Without one the cached profile is used (the guest screen shows
    /// "Newcomer"), so no request is made and no error is produced.
    func getProfileInfo() -> Single<ProfileInfoM> {
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        return APIClient
            .shared
            .request(ProfileRouter.getProfileInfo)
    }
    
    func updateProfileInfo(request: UpdateProfileRequestM,
                           imageData: Data?) -> Single<ProfileInfoM> {
        guard let params = request.toParams() else {
            return .error(CustomError.CannotGetParams)
        }

        // V261213 — a guest ("alternative config" / "Newcomer") has no
        // account to write to, so this request would be refused before it
        // reached the network and surface as the false "There appears to
        // be no internet connectivity" alert.
        //
        // The local copy of the setting is already updated by the
        // controller before the push, so skipping the write leaves the
        // UI correct.
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        let multipartFormData = MultipartFormData()
        
        if let imageData = imageData {
            multipartFormData.append(imageData, withName: "avatar", fileName: "avatar.jpg", mimeType: "image/jpg")
        }
        
        for (key, value) in params {
            if value is Int {
                multipartFormData.append("\(value)".data(using: .utf8)!, withName: key)
            } else {
                multipartFormData.append((value as! String).data(using: .utf8)!, withName: key)
            }
        }
        
        return APIClient
            .shared
            .upload(multipartFormData: multipartFormData,
                    urlConvertible: ProfileRouter.updateProfileInfo)
    }

    /// V261216 -- claim the referral.
    ///
    /// A guest has no account to attach the referrer to, so the claim
    /// is refused before it reaches the network and surfaces as a
    /// clean failure rather than a false "no internet" alert.
    func claimReferral(body: ReferralClaimRequestM) -> Single<ReferralClaimResponseM> {
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        var params = Parameters()
        params["code"] = body.code
        if let sectionId = body.section_id {
            params["section_id"] = sectionId
        }
        if let score = body.score {
            params["score"] = score
        }

        return APIClient
            .shared
            .request(ReferralRouter.claimReferral(params: params))
    }
}
