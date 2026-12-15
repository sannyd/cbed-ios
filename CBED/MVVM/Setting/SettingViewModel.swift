import RxSwift
import RxCocoa
import WidgetKit
import Alamofire

// MARK: Input + Output
extension SettingViewModel {
    struct Input {
        let viewWillAppear: Observable<Void>
        let buttonRestorePurchaseTrigger: Observable<Void>
        let buttonEditTrigger: Observable<Void>
        let buttonDeactivateTrigger: Observable<Void>
        let buttonSaveTrigger: Observable<(Int, Int)>
        /// 2026-12-09 — the student picked a new "Exam location" in the
        /// Settings menu. The value is pushed to the server so the
        /// backend can auto-detect the NextGen cohort from it.
        let examLocationTrigger: Observable<String>
    }
    
    struct Output {
        let profileInfo: Observable<ProfileInfoM>
        let restorePurchaseSuccess: Observable<Void>
        let deactivateSuccess: Observable<Any>
        let essaysPickerData: Observable<[Int]>
        let mptPickerData: Observable<[Int]>
        let isLoading: Observable<Bool>
        let error: Observable<Error>
    }
}

struct SettingViewModel: ViewModel {
    let useCase: SettingUseCaseType
    let navigator: SettingNavigatorType
    
    private let errorTracker = ErrorTracker()
    private let activityIndicator = ActivityIndicator()
    
    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        let userProfile = input
            .viewWillAppear
            .map { _ in Storage.profileInfo }

        // 2026-12-09 — push the exam location to the server whenever the
        // student changes it in the Settings menu.
        //
        // NOTE: `SettingViewModel` is a STRUCT, so `[weak self]` is not
        // allowed here (the same build error the ForgotPasswordNavigator
        // hit). The closure captures `self` strongly for the lifetime
        // of the subscription, which is disposed with the dispose bag.
        let examLocationPush = self.pushExamLocation
        input.examLocationTrigger
            .flatMapLatest { location -> Observable<Void> in
                examLocationPush(location)
            }
            .subscribe()
            .disposed(by: disposeBag)
        let restorePurchaseSuccess = input
            .buttonRestorePurchaseTrigger
            .flatMapLatest { _ in
                return self.verifyIAPLocally()
                    .trackError(errorTracker)
                    .catch { _ in
                        return .error(CustomError.CannotRestoreIAP)
                    }
            }
            .flatMapLatest { _ in
                return self.getProfile()
            }
            .do(onNext: { profile in
                Storage.profileInfo = profile
                Storage.currentLevel = profile.lastSectionName
                WidgetCenter.shared.reloadAllTimelines()
                NotificationCenter.default.post(.init(name: .PurchaseSuccessful))
            })
            .mapToVoid()
            .do(onNext: navigator.presentRestorePurchaseSuccessAlert)
        
        input
            .buttonEditTrigger
            .asDriverOnErrorJustComplete()
            .drive(onNext: navigator.presentUpdateProfileVC)
            .disposed(by: disposeBag)
                
                let deactivateSuccess = input
                .buttonDeactivateTrigger
                .flatMapLatest { _ in
                    return self.deactivate()
                }
        
        input
            .buttonSaveTrigger
            .flatMapLatest { data in self.updateProfile(essayCount: data.0, mptCount: data.1) }
            .subscribe(onNext: { _ in
                navigator.presentUpdateCountSuccessAlert()
            })
            .disposed(by: disposeBag)
                
        
        return Output(profileInfo: userProfile.unwrap(),
                      restorePurchaseSuccess: restorePurchaseSuccess.asObservable(),
                      deactivateSuccess: deactivateSuccess.asObservable(),
                      essaysPickerData: .just(Array(1...200)),
                      mptPickerData: .just(Array(1...100)),
                      isLoading: activityIndicator.asObservable(),
                      error: errorTracker.asObservable())
    }
    
    private func verifyIAPLocally() -> Observable<Void> {
        Observable.create { observer in
            StoreKitService.shared.getLastReceipt { receipt in
                if let receipt = receipt {
                    StoreKitService.shared.verifyReceipt(receipt, completion: { isPurchased, monthType in
                        CurrentMembershipType = monthType
                        // V261215 -- record WHEN the guest bought the plan,
                        // so the expiry can be derived from the exam in that
                        // month, the same way the backend does for a
                        // signed-in student.
                        Storage.guestPurchaseDate = Date()
                        observer.onNext(())
                    })
                } else {
                    observer.onError(CustomError.CannotRestoreIAP)
                }
            }
            
            return Disposables.create()
        }
    }
    
    private func getProfile() -> Observable<ProfileInfoM> {
        return useCase
            .getProfileInfo()
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
            .catch { _ in
                return .never()
            }
    }
    
    private func deactivate() -> Observable<Any> {
        return useCase
            .deactivate()
            .asObservable()
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
            .catch { _ in
                return .never()
            }
    }
    
    /// 2026-12-09 — push the chosen exam location to the server.
    ///
    /// The server-side copy is what lets the backend auto-detect the
    /// NextGen cohort (`User.save()` syncs `is_nextgen` when the
    /// location is "NextGen"), which in turn drives the Scoreboard
    /// leaderboards and the NextGen pill decluttering.
    ///
    /// V261213.1 — the response MUST be applied to `Storage.profileInfo`.
    ///
    /// This method used to `.map { _ in () }`, which DISCARDED the
    /// profile the server returns. The server derives `is_nextgen` from
    /// `exam_location` and correctly clears it when the student switches
    /// to a standard jurisdiction (verified against the live API: a
    /// `California` PATCH to `/api/profile/update_info/` returns
    /// `is_nextgen=false`, and a follow-up GET agrees), but the app threw
    /// that value away. `Storage.profileInfo?.isNextgen` therefore stayed
    /// `true` for the rest of the session, and because the Scoreboard
    /// reads that cached value, the app stayed stuck in the reduced
    /// NextGen layout until the user force-quit.
    ///
    /// The response is also the only place the freshly-derived flag
    /// appears, so storing it is what makes the change visible to every
    /// screen that reads the cached profile.
    private func pushExamLocation(_ location: String) -> Observable<Void> {
        let request = UpdateProfileRequestM(examLocation: location)
        return self.useCase
            .updateProfileInfo(request: request, imageData: nil)
            .trackActivity(activityIndicator)
            .trackError(errorTracker)
            .do(onNext: { profile in
                // V261213.1 — apply the server's freshly-derived
                // `is_nextgen` / `exam_location` to the cached profile.
                //
                // This is what un-sticks the Scoreboard: without it the
                // cached flag stays `true` after leaving NextGen, and
                // the Scoreboard keeps reading the stale value.
                Storage.profileInfo = profile
            })
            .map { _ in () }
            .catch { _ in
                .never()
            }
    }

    private func updateProfile(essayCount: Int, mptCount: Int) -> Observable<ProfileInfoM> {
        let request = UpdateProfileRequestM(essayCount: essayCount, mptCount: mptCount)
        return self.useCase
            .updateProfileInfo(request: request,
                               imageData: nil)
            .trackActivity(activityIndicator)
            .trackError(errorTracker)
            .catch { _ in
                return .never()
            }
    }
}
