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
    /// The response is discarded: the caller only needs the push to
    /// have happened. `Storage.profileInfo` is refreshed anyway by the
    /// other profile fetches in this screen.
    private func pushExamLocation(_ location: String) -> Observable<Void> {
        let request = UpdateProfileRequestM(examLocation: location)
        return self.useCase
            .updateProfileInfo(request: request, imageData: nil)
            .trackActivity(activityIndicator)
            .trackError(errorTracker)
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
