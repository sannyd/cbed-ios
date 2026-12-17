//
//  AppViewController.swift
//  CBED
//
//  Created by Jimmy Hoang on 23/06/2021.
//

import UIKit
import RxSwift
import RxCocoa
import FirebaseAnalytics

final class AppViewController: UIViewController {
    
    // MARK: - IBOutlets
    
    // MARK: - Properties
    
    var viewModel: AppViewModel!
    var disposeBag = DisposeBag()
    
    private let staticToken = "eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJ0b2tlbl90eXBlIjoiYWNjZXNzIiwiZXhwIjoyMjYwMzY4NjY5LCJqdGkiOiJqa2ZoYjc4NGc5NzI4dWJyaXUyM3k0OTI4dWsiLCJ1c2VyX2lkIjoxN30.2rhFITU6xMC4qJXIip6DaFMNMkdhZ5qOilbLN-fyHz0"

    // V261216: use the "default config" backend row.
    //
    // The backend's `main_config` table has row id=1 "default config" with
    // is_default=true, and id=2 "alternative config" with is_default=false.
    // V11.3 shipped pointing at "default config"; V261109.1 moved to
    // "alternative config"; V261125.1 reverted to "default config";
    // V261206 moved back to "alternative config"; V261209 reverted to
    // "default config" again; V261213 moved back to "alternative config";
    // V261214 reverted to "default config" again; V261215 moved back to
    // "alternative config"; V261216 reverts to "default config" again.
    //
    // NOTE the exact literal: the backend row is named "default config"
    // (with a space), NOT "default" and NOT "alternative". The lookup in
    // `NotificationScheduler.update` is an EXACT string comparison, so a
    // wrong literal there silently matches nothing and the notification
    // schedule never updates.
    //
    // Set to nil to follow the backend's `is_default` flag instead of a
    // hardcoded name — the durable selection pattern. Left as an explicit
    // name here so the shipped behaviour is unambiguous.
    //
    // NOTE: this name is hardcoded in THREE places that must change in
    // lockstep — this one, `NotificationScheduler.defaultConfigName`, and
    // the `configName:` default argument in `NotificationScheduler.update`.
    // After any change, grep for the literal:
    //   grep -rn '"default config"\|"alternative config"' CBED --include=*.swift
    //
    // The selection chain (preferred name → is_default → first "alternative"
    // → first entry) is preserved below so the app keeps booting even when
    // the preferred name is absent.
    private let preferredRemoteConfigName: String? = "default config"
    
    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        bindViewModel()

        // V261216 -- the viral referral loop.
        //
        // When the profile arrives, a pending challenge drill can be
        // launched (it needs a token to fetch the section with).
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleReferralProfileReady),
                                               name: .referralProfileReady,
                                               object: nil)
    }

    /// V261216 -- the profile arrived; launch the challenge drill.
    @objc private func handleReferralProfileReady() {
        DispatchQueue.main.async { [weak self] in
            self?.tryLaunchChallengeDrill()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let screenClass = String(describing: type(of: self))
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screenClass,
            AnalyticsParameterScreenClass: screenClass
        ])

        // V261216 -- the viral referral loop.
        //
        // The student arrived through a challenge link, so the drill
        // is launched as soon as the app is up.
        //
        // It is attempted HERE and again when the profile arrives,
        // because the drill needs a token to fetch the section with.
        // A guest who signs in after tapping the link gets the drill
        // too.
        tryLaunchChallengeDrill()
    }

    /// V261216 -- launch the challenge drill, if one is pending.
    ///
    /// V261217 -- the `navigationController?.topViewController === self`
    /// guard is GONE.
    ///
    /// It was there to stop the launch from firing while a pushed
    /// screen (the Result screen, the paywall) was on top of Home,
    /// but it also meant the launch only ever happened from Home --
    /// which is fine on a cold launch and useless on a warm one.
    ///
    /// The launcher now finds the top view controller itself and
    /// pushes onto whatever stack is current, so the drill can be
    /// launched from anywhere.
    private func tryLaunchChallengeDrill() {
        guard ReferralState.code != nil else { return }
        guard hasAccessToken else { return }
        ReferralChallengeLauncher.launchIfPending()
    }

    deinit {
        logDeinit()
    }
    
    // MARK: - Methods

    private func parseRemoteBool(_ value: Any?) -> Bool? {
        switch value {
        case let bool as Bool:
            return bool
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "t", "1", "yes", "y":
                return true
            case "false", "f", "0", "no", "n":
                return false
            default:
                return nil
            }
        default:
            return nil
        }
    }

    private func showMainApp(using appDelegate: AppDelegate) {
        let tabbarVC = StoryboardManager.instanceTabBarVC()
        appDelegate.window?.rootViewController = tabbarVC
    }

    private func selectedRemoteConfig(from remoteConfigs: [[String: Any]]?) -> [String: Any]? {
        // V11.1.15 (Build 5 — Guideline 2.1(a) fix):
        // Guaranteed non-nil when *any* configs array is provided.
        // Three-step fallback chain:
        //   1. Optional preferred name (preferredRemoteConfigName), if set
        //   2. First config whose is_default parses to truthy
        //   3. First config whose name contains "alternative" (case-insensitive)
        //   4. The very first entry
        // parseRemoteBool handles Bool, NSNumber, Int, and common string
        // forms so a type mismatch (Int 1, NSNumber 1, String "true", etc.)
        // can never cause us to skip every row and return nil.
        guard let configs = remoteConfigs, !configs.isEmpty else { return nil }

        // 1. Explicit preferred name
        if let preferred = preferredRemoteConfigName,
           !preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let named = configs.first(where: {
                ($0["name"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() == preferred.lowercased()
            }) {
                return named
            }
        }

        // 2. Backend's is_default flag (type-resilient)
        if let defaultConfig = configs.first(where: {
            parseRemoteBool($0["is_default"]) == true
        }) {
            return defaultConfig
        }

        // 3. Name-based heuristic: a config whose name contains "alternative"
        if let altConfig = configs.first(where: {
            ($0["name"] as? String)?
                .lowercased()
                .contains("alternative") == true
        }) {
            return altConfig
        }

        // 4. Absolute fallback: first entry. The presence of any configs
        // array at all is enough to proceed; this is a defensive net.
        return configs.first
    }

    private func loadMembershipIfNeeded(using appDelegate: AppDelegate) {
#if targetEnvironment(simulator)
        print("[Remote Config] Skipping StoreKit receipt check on simulator")
        showMainApp(using: appDelegate)
#else
        print("[Remote Config] getLastReceipt start")
        StoreKitService.shared.getLastReceipt { receipt in
            print("[Remote Config] getLastReceipt finish")
            if let receipt = receipt {
                print("[Remote Config] verifyReceipt start")
                StoreKitService.shared.verifyReceipt(receipt, completion: { isPurchased, monthType in
                    print("[Remote Config] verifyReceipt finish")
                    CurrentMembershipType = monthType
                    // V261215 -- record WHEN the guest bought the plan,
                    // so the expiry can be derived from the exam in that
                    // month, the same way the backend does for a
                    // signed-in student.
                    Storage.guestPurchaseDate = Date()
                    self.showMainApp(using: appDelegate)
                })
            } else {
                self.showMainApp(using: appDelegate)
            }
        }
#endif
    }
    
    func bindViewModel() {
        let input = AppViewModel.Input(firstLoadTrigger: rxViewWillAppear)
        let output = viewModel.transform(input, disposeBag: disposeBag)
        
        [output
            .loadAppTrigger
            .asDriverOnErrorJustComplete()
            .drive(onNext: { objects in
                let (isProfileInfoLoaded, remoteConfigs) = objects
                print("[Remote Config] \(remoteConfigs)")
                if isProfileInfoLoaded {
                    print("[Remote Config] Fetched")

                    let appDelegate = UIApplication.shared.delegate as! AppDelegate

                    guard let remoteConfigs = self.selectedRemoteConfig(from: remoteConfigs) else {
                        print("[Remote Config] Missing selected config")
                        let tabbarVC = StoryboardManager.instanceTabBarVC()
                        appDelegate.window?.rootViewController = tabbarVC
                        return
                    }
                    print("[Remote Config] Using config: \(remoteConfigs)")

                    // V11.1.15 (Build 5 — Guideline 2.1(a) fix):
                    // If either flag is missing or unparseable, fall back to
                    // SAFE DEFAULTS (isEnableLogin=false, isEnableDeleteAccount=false)
                    // and proceed. Bailing out here leaves the spinner running
                    // forever, which is exactly what App Review rejected.
                    let isEnableLogin = self.parseRemoteBool(remoteConfigs["is_enable_login"]) ?? false
                    let isEnableDeleteAccount = self.parseRemoteBool(remoteConfigs["is_enable_delete_account"]) ?? false
                    print("[Remote Config] is_enable_login=\(isEnableLogin), is_enable_delete_account=\(isEnableDeleteAccount) (raw is_enable_login=\(String(describing: remoteConfigs["is_enable_login"])), raw is_enable_delete_account=\(String(describing: remoteConfigs["is_enable_delete_account"])))")
                    IsEnableDeleteAccount = isEnableDeleteAccount
                    
                    if Storage.accessToken == nil {
                        if isEnableLogin {
                            Storage.removeAll()
                            self.goToLogin()
                        } else {
                            IsEnableLogin = isEnableLogin
                            IsEnableDeleteAccount = isEnableDeleteAccount
                            // V261213 — the guest ("Newcomer") state needs
                            // the shared guest token, exactly like the
                            // unauthenticated branch below sets it.
                            //
                            // Without it the app ran the whole tab bar
                            // with NO token: every request was refused
                            // by `JWTAccessTokenAdapter` before it
                            // reached the network, and each refusal
                            // surfaced as the false "There appears to be
                            // no internet connectivity" alert.
                            Storage.accessToken = self.staticToken
                            self.loadMembershipIfNeeded(using: appDelegate)
                        }
                    } else {
                        if isEnableLogin {
                            self.showMainApp(using: appDelegate)
                        } else {
                            if Storage.accessToken == self.staticToken {
                                IsEnableLogin = isEnableLogin
                                IsEnableDeleteAccount = isEnableDeleteAccount
                                self.loadMembershipIfNeeded(using: appDelegate)
                            } else {
                                self.showMainApp(using: appDelegate)
                            }
                        }
                    }
                } else {
                    let appDelegate = UIApplication.shared.delegate as! AppDelegate

                    guard let remoteConfigs = self.selectedRemoteConfig(from: remoteConfigs) else {
                        print("[Remote Config] Missing selected config (unauthenticated state) — routing to login")
                        Storage.removeAll()
                        self.goToLogin()
                        return
                    }
                    print("[Remote Config] Using config: \(remoteConfigs)")

                    // V11.1.15 (Build 5 — Guideline 2.1(a) fix):
                    // Same hardening as the authenticated branch — fall back
                    // to safe defaults rather than bailing out. In the
                    // unauthenticated state, the safe default is to assume
                    // login IS required (true), which keeps the user on the
                    // login screen rather than leaving the spinner running.
                    let isEnableLogin = self.parseRemoteBool(remoteConfigs["is_enable_login"]) ?? true
                    let isEnableDeleteAccount = self.parseRemoteBool(remoteConfigs["is_enable_delete_account"]) ?? false
                    print("[Remote Config] is_enable_login=\(isEnableLogin), is_enable_delete_account=\(isEnableDeleteAccount) (raw is_enable_login=\(String(describing: remoteConfigs["is_enable_login"])), raw is_enable_delete_account=\(String(describing: remoteConfigs["is_enable_delete_account"])))")
                    IsEnableLogin = isEnableLogin
                    IsEnableDeleteAccount = isEnableDeleteAccount
                    if isEnableLogin {
                        Storage.removeAll()
                        self.goToLogin()
                    } else {
                        Storage.accessToken = self.staticToken
                        self.loadMembershipIfNeeded(using: appDelegate)
                    }
                }
            }),
        output
            .isLoading
            .asDriverOnErrorJustComplete()
            .drive(LoadingIndicatorView.rx.isAnimating)]
            .forEach { $0.disposed(by: disposeBag) }
    }
    
    private func goToLogin() {
        let appDelegate = UIApplication.shared.delegate as! AppDelegate
        let loginVC = StoryboardManager.instanceLoginVC()
        let nav = UINavigationController(rootViewController: loginVC)
        loginVC.viewModel = .init(useCase: LoginUseCase(),
                                  navigator: LoginNavigator(window: appDelegate.window!,
                                                            navigationController: nav))
        appDelegate.window?.rootViewController = nav
    }
}
