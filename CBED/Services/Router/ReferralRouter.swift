//
//  ReferralRouter.swift
//  CBED
//
//  V261216 -- the viral referral loop's endpoint.
//

import Foundation
import Alamofire

enum ReferralRouter {
    /// Claim the referral.
    case claimReferral(params: Parameters)
}

// MARK: - TargetType: Moya compatible
extension ReferralRouter: URLRequestConvertible {
    var baseURL: URL {
        let apiUrl = Environment.apiUrl

        guard let url = URL(string: apiUrl) else { fatalError("Cannot configure Base URL")}
        return url
    }

    var path: String {
        switch self {
        case .claimReferral:
            return ReferralConstants.claimPath
        }
    }

    var method: HTTPMethod {
        switch self {
        case .claimReferral:
            return .post
        }
    }

    func asURLRequest() throws -> URLRequest {
        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.method = method

        switch self {
        case .claimReferral(let params):
            let encoding = Alamofire.JSONEncoding.default
            request = try encoding.encode(request, with: params)
        }

        return request
    }
}
