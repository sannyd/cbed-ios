
//
//  TokenAdapter.swift
//  CantecCentral
//
//  Created by Jimmy Hoang on 3/12/21.
//

import Alamofire
import RxSwift

var isRefreshing: Bool = false

/// V261213 — the error the app raises when a request is made while the
/// student has no usable access token.
///
/// WHY THIS EXISTS
///
/// `JWTAccessTokenAdapter.adapt` used to fail the request with a bare
/// `NSError(domain: "401", code: 401)`. That error carries no
/// recognisable shape, so `UIViewController.errorBinding` fell through
/// to its generic `else` branch and told the student
/// "There appears to be no internet connectivity" — while they were
/// online, and while the request never even left the device.
///
/// That is the false offline alert. It fires under the
/// "alternative config" guest ("Newcomer") state because that state
/// has no signed-in user, so `Storage.accessToken` is nil and the
/// adapter rejects every authenticated endpoint before the network is
/// touched.
///
/// The fix has two halves:
///   1. This typed error, so the UI can tell "you are not signed in"
///      apart from "the network is down".
///   2. `APIClient` / the guest-mode call sites SKIP the requests that
///      need a token, so they never produce an error at all.
enum AuthError: Error {
    /// No access token is stored, so the request cannot be authorised.
    case notAuthenticated
}

/// Whether the app currently has an access token it can send.
///
/// `true` for a signed-in student AND for the shared guest account
/// (the app stores a static token for the "Newcomer" state).
var hasAccessToken: Bool {
    Storage.accessToken != nil
}

final class JWTAccessTokenAdapter: RequestInterceptor {
    typealias JWT = String
    private let retryLimit = 3
    private let disposeBag = DisposeBag()
    private let lock = NSRecursiveLock()
    private typealias RefreshCompletion = (_ succeeded: Bool, _ accessToken: String?) -> Void
    private typealias RequestRetryCompletion = (RetryResult) -> Void
    private var requestsToRetry: [RequestRetryCompletion] = []

    func adapt(_ urlRequest: URLRequest, for session: Session, completion: @escaping (Swift.Result<URLRequest, Error>) -> Void) {
        var urlRequest = urlRequest
        let isRequireBearer = urlRequest.url?.absoluteString.contains("auth") ?? false
        let isDeactivate = urlRequest.url?.absoluteString.contains("deactivate") ?? false
        if !isRequireBearer {
            if let accessToken = Storage.accessToken {
                urlRequest.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
            } else {
                // V261213 — fail with the TYPED error, and RETURN.
                //
                // Two bugs lived here:
                //
                // 1. The error was a bare `NSError(domain: "401")`, which
                //    `UIViewController.errorBinding` could not classify, so
                //    it fell into the generic branch and showed the FALSE
                //    "There appears to be no internet connectivity" alert
                //    to a student who was online. The request never even
                //    reached the network.
                //
                // 2. `completion` was called TWICE — once with `.failure`
                //    here, and again with `.success(urlRequest)` below.
                //    Alamofire's `Session.perform` bridge only reads the
                //    first result, so the second call was a silent
                //    double-completion: it raced the failure path and
                //    could deliver a request with no Authorization header
                //    to the server.
                //
                // The `return` fixes the double-completion; the typed
                // error fixes the message.
                completion(.failure(AuthError.notAuthenticated))
                return
            }
        }
        
        if isDeactivate {
            if let accessToken = Storage.accessToken {
                urlRequest.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
            }
        }
        
        completion(.success(urlRequest))
    }
    
    func retry(_ request: Request, for session: Session, dueTo error: Error, completion: @escaping (RetryResult) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        
        guard let response = request.task?.response as? HTTPURLResponse,
              response.statusCode == 401 || response.statusCode == 403 else {
            /// The request did not fail due to a 401 Unauthorized response.
            /// Return the original error and don't retry the request.
            return completion(.doNotRetry)
        }
        
        guard !(request.task?.response?.url?.absoluteString.contains("/auth/refresh") ?? true) else {
            DispatchQueue.main.async {
                self.showSingoutDialog()
            }
          
            return completion(.doNotRetry)
        }
        
        guard Storage.refreshToken != nil else {
            completion(.doNotRetryWithError(error))
            return
        }
        
        requestsToRetry.append(completion)
        
        refreshToken { [weak self] refreshResponse in
            guard let strongSelf = self else { return }
            if !refreshResponse {
                strongSelf.requestsToRetry.forEach { $0(.doNotRetry) }
                strongSelf.requestsToRetry.removeAll()
                
                DispatchQueue.main.async {
                    strongSelf.showSingoutDialog()
                }
            }
            
            strongSelf.lock.lock() ; defer { strongSelf.lock.unlock() }
  
            strongSelf.requestsToRetry.forEach { $0(.retry) }
            strongSelf.requestsToRetry.removeAll()
        }
    }
    
    func refreshToken(completion: @escaping (_ isSuccess: Bool) -> Void) {
            guard let refreshToken = Storage.refreshToken, !isRefreshing else {
                return
            }
            isRefreshing = true
            let parameters = ["refresh": refreshToken]
            AF.request("https://api.barexamdrills.com/api/auth/token-refresh/", method: .post, parameters: parameters, encoding: JSONEncoding.default).responseJSON { response in
                Log.d(response)
                if let error = response.error {
                    Log.e(error)
                    isRefreshing = false
                    completion(false)
                }
    
                if let data = response.data, let token = (try? JSONSerialization.jsonObject(with: data, options: [])
                    as? [String: Any])?["access"] as? String {
                    isRefreshing = false
                    Storage.accessToken = token
                    print("\nRefresh token completed successfully. New token is: \(token)\n")
                    completion(true)
                } else {
                    isRefreshing = false
                    completion(false)
                }
            }
        }
    
    private func showSingoutDialog() {
        UIAlertHelper.showAlertController(title: "Error",
                                          message: "Your session has expired. Please sign in again￼",
                                          cancel: "Sign Out",
                                          others: nil) { (_, _) in
            let appDelegate = UIApplication.shared.delegate as! AppDelegate
            appDelegate.logout()
        }
    }
}
