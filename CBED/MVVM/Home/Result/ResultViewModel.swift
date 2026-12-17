//
//  ResultViewModel.swift
//  CBED
//
//  Created by Jimmy Hoang on 24/06/2021.
//

import RxSwift
import RxCocoa

enum ResultType {
    case pass(SaveResultResponseM)
    case fail(SaveResultResponseM)
    
    var image: UIImage {
        switch self {
        case .pass:
            return #imageLiteral(resourceName: "img_passed")
        case .fail:
            return #imageLiteral(resourceName: "img_fail")
        }
    }
    
    var title: String {
        switch self {
        case .pass:
            return "Congratulations!"
        case .fail:
            return "Oops!"
        }
    }
    
    var score: NSMutableAttributedString {
        switch self {
        case .pass(let result):
            let string1Attributes: [NSAttributedString.Key: Any] = [.font: UIFont.appFont(name: Constants.Font.LatoBold, size: 64),
                                                                    .foregroundColor: Constants.PrimaryBlue]
            let string2Attributes: [NSAttributedString.Key: Any] = [.font: UIFont.appFont(name: Constants.Font.LatoBold, size: 64),
                                                                    .foregroundColor: Constants.PrimaryTextColor]
            let string1 = NSMutableAttributedString.init(string: "\(result.correct ?? 0) ", attributes: string1Attributes)
            let string2 = NSMutableAttributedString.init(string: "/ \(result.total ?? 0)", attributes: string2Attributes)
            let combination = NSMutableAttributedString()
            combination.append(string1)
            combination.append(string2)
            
            return combination
        case .fail(let result):
            let string1Attributes: [NSAttributedString.Key: Any] = [.font: UIFont.appFont(name: Constants.Font.LatoBold, size: 64),
                                                                    .foregroundColor: Constants.ColorE0293F]
            let string2Attributes: [NSAttributedString.Key: Any] = [.font: UIFont.appFont(name: Constants.Font.LatoBold, size: 64),
                                                                    .foregroundColor: Constants.PrimaryTextColor]
            let string1 = NSMutableAttributedString.init(string: "\(result.correct ?? 0) ", attributes: string1Attributes)
            let string2 = NSMutableAttributedString.init(string: "/ \(result.total ?? 0)", attributes: string2Attributes)
            let combination = NSMutableAttributedString()
            combination.append(string1)
            combination.append(string2)
            
            return combination
        }
    }
    
    var result: SaveResultResponseM {
        switch self {
        case .pass(let result),
                .fail(let result):
            return result
        }
    }
}

enum ResultViewModelPublisher {
    case tryAgainTapped
}

// MARK: Input + Output
extension ResultViewModel {
    struct Input {
        let firstLoadTrigger: Observable<Void>
        let buttonShareTrigger: Observable<Void>
        let buttonTryAgainTrigger: Observable<Void>
        let buttonTakeNewTestTrigger: Observable<Void>
        let buttonBackToHomeTrigger: Observable<Void>
    }
    
    struct Output {
        let result: Observable<ResultType>
        let buttonShareInvoked: Observable<SaveResultResponseM>
    }
}

struct ResultViewModel: ViewModel {
    let useCase: ResultUseCaseType
    let navigator: ResultNavigatorType
    let result: SaveResultResponseM

    /// V261216 — the section's name, e.g. "Level 1 - Torts".
    ///
    /// The share card names the level and the subject, so the name
    /// has to travel with the result.  It is optional because the
    /// screen can be created without it (e.g. from a test), and the
    /// card falls back to a generic label in that case.
    let sectionName: String?

    /// V261216 — the section's id, e.g. 55001.
    ///
    /// It rides along with the result so the share link can point at
    /// the SAME drill the student just finished, which is what makes
    /// the challenge meaningful.  It is optional for the same reason
    /// `sectionName` is.
    let sectionId: Int?

    weak var publisher: PublishSubject<ResultViewModelPublisher>?
    
    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        let result = input
            .firstLoadTrigger
            .map { _ -> ResultType in
                let correctAnswers = self.result.correct ?? 0
                let total = self.result.total ?? 0
                
                let correctPercentage = Double(correctAnswers) / Double(total) * 100
                return correctPercentage >= 90 ? .pass(self.result) : .fail(self.result)
            }
        
        let buttonShareInvoked = input
            .buttonShareTrigger
            .map { _ in self.result }
        
        input
            .buttonTryAgainTrigger
            .do(onNext: {
                publisher?.onNext(.tryAgainTapped)
            })
            .subscribe(onNext: navigator.popViewController)
            .disposed(by: disposeBag)
                
        input
            .buttonBackToHomeTrigger
            .subscribe(onNext: navigator.backToSectionsVC)
            .disposed(by: disposeBag)
        
        input
            .buttonTakeNewTestTrigger
            .subscribe(onNext: navigator.backToSectionsVC)
            .disposed(by: disposeBag)
        
        return Output(result: result,
                      buttonShareInvoked: buttonShareInvoked)
    }
}
