//
//  ExamViewModel.swift
//  CBED
//
//  Created by Jimmy Hoang on 17/06/2021.
//

import RxSwift
import RxCocoa
import SwiftEntryKit
import WidgetKit

// MARK: Input + Output
extension ExamViewModel {
    struct Input {
        let firstLoadTrigger: Observable<Void>
        let answerTapped: Observable<IndexPath>
        let checkAnswerTapped: Observable<Void>
        let buttonEliminateAnswerTapped: Observable<Void>
    }
    
    struct Output {
        let currentQuestion: Observable<QuestionM>
        let answers: Observable<[CommonCollectionViewSection<SelectableAnswer>]>
        let navigationTitle: Observable<String?>
        let numberOfQuestions: Observable<String>
        let scrollToTopInvoked: Observable<Void>
        let timerText: Observable<String>
        let isDisableCheckAnswer: Observable<Bool>
        let eliminateButtonTitle: Observable<String>
        let isLoading: Observable<Bool>
        let error: Observable<Error>
        /// V261213 — emitted every time an answer is graded, so the view
        /// can play the "+1" / streak badge (correct) or shake the card
        /// (wrong).
        let answerEvaluated: Observable<QuestionEvaluationResult>
    }
}

struct ExamViewModel: ViewModel {
    let useCase: ExamUseCaseType
    let navigator: ExamNavigatorType
    let sectionDetail: SectionDetailM
    let level: LevelM
    let customTimeLimitMinutes: Int?
    
    let errorTracker = ErrorTracker()
    let activityIndicator = ActivityIndicator()
    
    func transform(_ input: Input, disposeBag: DisposeBag) -> Output {
        let isLegacyTwoChoiceLevel = level.id == 30
        let usesFirstAttemptRetryScoring = [30, 33, 35].contains(level.id)
        let requires90PercentProgression = isLevelNeedToHaveMoreThan90(level.id)
        let sectionKey = "section_\(sectionDetail.id)"
        let sectionStartTime = "section_start_time_\(sectionDetail.id)"
        let sectionEndTime = "section_end_time_\(sectionDetail.id)"
        let sectionResult = "section_result_\(sectionDetail.id)"
        let sectionFirstAttemptScoresKey = "section_first_attempt_scores_\(sectionDetail.id)"
        
        func removeAllSavedSectionData() {
            UserDefaults.standard.removeObject(forKey: sectionKey)
            UserDefaults.standard.removeObject(forKey: sectionStartTime)
            UserDefaults.standard.removeObject(forKey: sectionEndTime)
            UserDefaults.standard.removeObject(forKey: sectionResult)
            UserDefaults.standard.removeObject(forKey: sectionFirstAttemptScoresKey)
        }
        
        let questions = sectionDetail.questions ?? []
        let maximumScore = questions.reduce(0) { partialResult, question in
            partialResult + questionConfiguration(for: question).pointsAvailable
        }
        var previousQuestionIndex = UserDefaults.standard.value(forKey: sectionKey) as? Int ?? 0
        let currentQuestionIndex = BehaviorRelay<Int>(value: previousQuestionIndex)
        let currentSelectedAnswers = BehaviorRelay<[IndexPath]>(value: [])
        let currentFocusedAnswer = BehaviorRelay<IndexPath?>(value: nil)
        let sharedCurrentQuestionIndex = currentQuestionIndex.share(replay: 1)
        let currentAnswers = BehaviorRelay<[CommonCollectionViewSection<SelectableAnswer>]>(value: [])
        let saveResultTrigger = PublishRelay<Void>()
        /// V261213 — the most recently graded answer, so the view can
        /// react to a correct / partial / wrong outcome.
        let answerEvaluated = PublishRelay<QuestionEvaluationResult>()
        let previousCorrectAnswers = UserDefaults.standard.value(forKey: sectionResult) as? Int ?? 0
        var correctAnswers = min(previousCorrectAnswers, maximumScore)
        var firstAttemptScores = UserDefaults.standard.array(forKey: sectionFirstAttemptScoresKey) as? [Int] ?? Array(repeating: -1, count: questions.count)
        if firstAttemptScores.count != questions.count {
            firstAttemptScores = Array(repeating: -1, count: questions.count)
        }
        let scrollToTopInvoked = PublishSubject<Void>()
        let timerTrigger = PublishSubject<String>()
        let resetSectionTrigger = PublishSubject<Void>()
        let isEliminateAnswerSelected = BehaviorRelay<Bool>(value: false)
        let eliminateButtonTitle = BehaviorRelay<String>(value: "Eliminate answer")
        
        func makeSelectableAnswers(for question: QuestionM, shouldShuffle: Bool = true) -> [SelectableAnswer] {
            let answers = (question.answers ?? [])
                .map { SelectableAnswer(isSelected: false,
                                        isCheck: false,
                                        isEliminated: false,
                                        answer: $0) }
            return shouldShuffle ? answers.shuffled() : answers
        }
        
        func selectedIndexPaths(from answers: [SelectableAnswer]) -> [IndexPath] {
            answers.enumerated().compactMap { index, answer in
                answer.isSelected ? IndexPath(item: index, section: 0) : nil
            }
        }
        
        func resetSelectionState() {
            currentSelectedAnswers.accept([])
            currentFocusedAnswer.accept(nil)
            eliminateButtonTitle.accept("Eliminate answer")
        }
        
        func advanceToNextQuestionOrSaveResult() {
            if currentQuestionIndex.value >= questions.count - 1 {
                saveResultTrigger.accept(())
            } else {
                let nextQuestionIndex = currentQuestionIndex.value + 1
                currentQuestionIndex.accept(nextQuestionIndex)
                let answers = makeSelectableAnswers(for: questions[currentQuestionIndex.value])
                currentAnswers.accept([CommonCollectionViewSection(items: answers)])
                
                UserDefaults.standard.setValue(nextQuestionIndex, forKey: sectionKey)
                UserDefaults.standard.setValue(correctAnswers, forKey: sectionResult)
                UserDefaults.standard.set(firstAttemptScores, forKey: sectionFirstAttemptScoresKey)
                scrollToTopInvoked.onNext(())
            }
        }
        
        func explanationText(for answers: [SelectableAnswer],
                             selectedAnswers: [SelectableAnswer],
                             questionConfiguration: QuestionConfiguration) -> String? {
            let prioritizedAnswers = questionConfiguration.isMultiSelect ? answers.filter { $0.answer.isCorrect } : selectedAnswers
            let discussions = prioritizedAnswers
                .compactMap { $0.answer.discussion?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            
            let uniqueDiscussions = discussions.reduce(into: [String]()) { partialResult, discussion in
                if !partialResult.contains(discussion) {
                    partialResult.append(discussion)
                }
            }
            
            if !uniqueDiscussions.isEmpty {
                return uniqueDiscussions.joined(separator: "\n\n")
            }
            
            return selectedAnswers
                .compactMap { $0.answer.discussion?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty })
        }
        
        func evaluationResult(for answers: [SelectableAnswer]) -> QuestionEvaluationResult? {
            let selectedAnswers = answers.filter(\.isSelected)
            guard !selectedAnswers.isEmpty else {
                return nil
            }
            
            let questionConfiguration = questionConfiguration(for: answers)
            let awardedPoints: Int
            let type: QuestionAlertType
            
            if questionConfiguration.isMultiSelect {
                let correctSelections = selectedAnswers.filter { $0.answer.isCorrect }.count
                awardedPoints = min(correctSelections, questionConfiguration.pointsAvailable)
                
                if awardedPoints == questionConfiguration.pointsAvailable {
                    type = .correct(points: awardedPoints)
                    // V261213 — the "correct" stinger pitches up with the
                    // consecutive-correct streak (1.0x -> 1.3x) and is
                    // paired with a success haptic.
                    AudioFeedbackManager.shared.playCorrectWithStreakPitch()
                    AudioFeedbackManager.shared.playHaptic(.success)
                } else if awardedPoints > 0 {
                    type = .partial(points: awardedPoints)
                    // V261213 — a partial gets its OWN chime (and a
                    // warning haptic) instead of reusing the correct bell.
                    AudioFeedbackManager.shared.playIfEnabled(.partial)
                    AudioFeedbackManager.shared.playHaptic(.warning)
                    AudioFeedbackManager.shared.resetStreak()
                } else {
                    type = .wrong(points: 0)
                    AudioFeedbackManager.shared.playIfEnabled(.incorrect)
                    AudioFeedbackManager.shared.playHaptic(.error)
                    AudioFeedbackManager.shared.resetStreak()
                }
            } else {
                let isCorrect = selectedAnswers.first?.answer.isCorrect ?? false
                awardedPoints = isCorrect ? 1 : 0
                type = isCorrect ? .correct(points: awardedPoints) : .wrong(points: 0)
                if isCorrect {
                    AudioFeedbackManager.shared.playCorrectWithStreakPitch()
                    AudioFeedbackManager.shared.playHaptic(.success)
                } else {
                    AudioFeedbackManager.shared.playIfEnabled(.incorrect)
                    AudioFeedbackManager.shared.playHaptic(.error)
                    AudioFeedbackManager.shared.resetStreak()
                }
            }
            
            return QuestionEvaluationResult(type: type,
                                            description: explanationText(for: answers,
                                                                         selectedAnswers: selectedAnswers,
                                                                         questionConfiguration: questionConfiguration),
                                            streak: AudioFeedbackManager.shared.currentStreak)
        }
        
        UserDefaults.standard.setValue(Date(), forKey: sectionStartTime)
        
        Observable<Int>.timer(.seconds(0),
                               period: .seconds(1),
                               scheduler: MainScheduler.instance)
            .subscribe(onNext: { _ in
                if let startTime = UserDefaults.standard.value(forKey: sectionStartTime) as? Date,
                   let endTime = UserDefaults.standard.value(forKey: sectionEndTime) as? Date {
                    guard endTime > startTime else {
                        removeAllSavedSectionData()
                        navigator.popViewController()
                        return
                    }
                    let components = Calendar.current.dateComponents([.day, .hour, .minute, .second], from: startTime, to: endTime)
                    let dayString = components.day == nil || components.day == 0 ? "" : "\(components.day!)D"
                    let hourString = components.hour == nil || components.hour == 0  ? "" : "\(components.hour!)hr"
                    let minuteString = components.minute == nil || components.minute == 0 ? "" : "\(components.minute!)m"
                    let secondString = components.second == nil ? "" : "\(components.second!)s"
                    UserDefaults.standard.setValue(Date(), forKey: sectionStartTime)
                    timerTrigger.onNext("\(dayString) \(hourString) \(minuteString) \(secondString)")
                } else {
                    let startTime = Date()
                    let calendar = Calendar.current
                    let endTime: Date?
                    if level.id == 40, let customTimeLimitMinutes {
                        let validatedMinutes = min(max(customTimeLimitMinutes, 1), 500)
                        endTime = calendar.date(byAdding: .minute, value: validatedMinutes, to: startTime)
                    } else {
                        let questionCount = questions.count == 0 ? 100 : questions.count
                        let potentialMultiplier = ceil(Double(Double(questionCount) / 100))
                        let multiplier = potentialMultiplier == 0 ? 1 : potentialMultiplier
                        endTime = calendar.date(byAdding: .hour, value: Int(multiplier) * 24, to: startTime)
                    }
                    UserDefaults.standard.setValue(startTime, forKey: sectionStartTime)
                    UserDefaults.standard.setValue(endTime, forKey: sectionEndTime)
                }
            })
            .disposed(by: disposeBag)
        
        
        let sharedAlertPublisher = navigator
            .publisher
            .share(replay: 1)
        
        input
            .answerTapped
            .subscribe(onNext: { index in
                let answer = currentAnswers.value.first?.items ?? []
                guard answer.indices.contains(index.item) else {
                    return
                }
                
                let item = answer[index.item]
                eliminateButtonTitle.accept(item.isEliminated ? "Uneliminate answer" : "Eliminate answer")
                currentFocusedAnswer.accept(index)
            })
            .disposed(by: disposeBag)
        
        sharedAlertPublisher
            .map { delegate -> Void? in
                if case .cancelTapped = delegate {
                    return ()
                }
                return nil
            }
            .unwrap()
            .subscribe(onNext: { question in
                SwiftEntryKit.dismiss()
                let answers = makeSelectableAnswers(for: questions[currentQuestionIndex.value])
                    .map {
                        var answer = $0
                        answer.isCheck = true
                        return answer
                    }
                currentAnswers.accept([CommonCollectionViewSection(items: answers)])
                resetSelectionState()
            })
            .disposed(by: disposeBag)
        
        var previousIncorrectAnswerIndex: Int?
        
        let nextQuestion = sharedAlertPublisher
            .map { delegate -> QuestionAlertType? in
                if case .OKTapped(let questionAlertType) = delegate {
                    return questionAlertType
                }
                return nil
            }
            .unwrap()
            .do(onNext: { questionAlertType in
                isEliminateAnswerSelected.accept(false)
                
                switch questionAlertType {
                case .correct(let points),
                     .partial(let points):
                    let questionConfiguration = questionConfiguration(for: questions[currentQuestionIndex.value])
                    
                    if usesFirstAttemptRetryScoring {
                        if firstAttemptScores.indices.contains(currentQuestionIndex.value),
                           firstAttemptScores[currentQuestionIndex.value] == -1 {
                            firstAttemptScores[currentQuestionIndex.value] = points
                            correctAnswers += points
                            UserDefaults.standard.setValue(correctAnswers, forKey: sectionResult)
                            UserDefaults.standard.set(firstAttemptScores, forKey: sectionFirstAttemptScoresKey)
                        }
                        
                        if case .correct(_) = questionAlertType {
                            advanceToNextQuestionOrSaveResult()
                        }
                    } else if requires90PercentProgression {
                        if previousIncorrectAnswerIndex != currentQuestionIndex.value {
                            correctAnswers += points
                        }
                    } else {
                        correctAnswers += points
                    }
                    
                    if !questionConfiguration.isMultiSelect {
                        if !usesFirstAttemptRetryScoring {
                            advanceToNextQuestionOrSaveResult()
                        }
                    }
                case .wrong:
                    if usesFirstAttemptRetryScoring {
                        if firstAttemptScores.indices.contains(currentQuestionIndex.value),
                           firstAttemptScores[currentQuestionIndex.value] == -1 {
                            firstAttemptScores[currentQuestionIndex.value] = 0
                            UserDefaults.standard.set(firstAttemptScores, forKey: sectionFirstAttemptScoresKey)
                        }
                    } else if requires90PercentProgression {
                        previousIncorrectAnswerIndex = currentQuestionIndex.value
                    } else {
                        advanceToNextQuestionOrSaveResult()
                    }
                }
                
                // V261125.1 — dismiss the overlay BEFORE advancing.
                //
                // The old order was:
                //
                //     advanceToNextQuestionOrSaveResult()
                //     resetSelectionState()
                //     SwiftEntryKit.dismiss()
                //
                // On the LAST question, `advanceToNextQuestionOrSaveResult()`
                // fires `saveResultTrigger`, which starts the network save
                // and ultimately pushes the result view controller — all
                // while the non-dismissible explanation overlay is still
                // installed in its own `EKWindow` above the app.
                //
                // That overlay has `screenInteraction = .absorbTouches` and
                // `entryInteraction = .absorbTouches`, so it swallows EVERY
                // touch app-wide. The result screen is pushed UNDERNEATH
                // it, so the student sees a normal-looking screen on which
                // nothing responds. Because the overlay is bound to the
                // window rather than to the view controller, it follows the
                // student into the next screen too — which is exactly the
                // "MEE froze, then MBE froze the same way" report. Only a
                // force-quit clears it.
                //
                // Dismissing first means the overlay is gone before any
                // navigation happens.
                SwiftEntryKit.dismiss()
                resetSelectionState()
            })
            .map { _ in questions[currentQuestionIndex.value] }
        
        sharedAlertPublisher
            .map { delegate -> String? in
                if case .openUseLink(let link) = delegate {
                    return link
                }
                return nil
            }
            .unwrap()
            .asDriverOnErrorJustComplete()
//            .do(onNext: { _ in
//                SwiftEntryKit.dismiss()
//            })
            .drive(onNext: navigator.pushToPreviewWebView(usefulLinkURL:))
            .disposed(by: disposeBag)
       
        
        let initialQuestion = Observable.merge(resetSectionTrigger,
                                               input.firstLoadTrigger)
            .filter { currentQuestionIndex.value <= questions.count - 1 }
            .map { questions[currentQuestionIndex.value] }
        
        let currentQuestion = Observable
            .merge(initialQuestion,
                   nextQuestion)
            .do(onNext: { question in
                let answers = makeSelectableAnswers(for: question)
                currentAnswers.accept([CommonCollectionViewSection(items: answers)])
                resetSelectionState()
            })
            .share(replay: 1)
        
        saveResultTrigger
            .map { (correctAnswers, maximumScore) }
            // V261213 — record a pending level-up celebration when the
            // section was graded >= 90%, which is the same threshold the
            // backend uses to advance the student's section pointer.
            //
            // The pointer itself lives on the server, so the app cannot
            // observe the unlock happening. Instead we stash the level id
            // and let the LEVEL screens fire the fanfare + confetti the
            // next time the student looks at them -- which is exactly
            // where the newly unlocked content becomes visible.
            .do(onNext: { correct, maximum in
                guard maximum > 0 else { return }
                let percentage = Double(correct) / Double(maximum) * 100
                if percentage >= 90 {
                    Storage.pendingLevelUpLevelID = level.id
                }
            })
            // V261125.1 — `flatMapFirst`, not `flatMapLatest`.
            //
            // `flatMapLatest` DISPOSES the previous inner observable the
            // moment a new outer value arrives. If the student taps OK
            // twice on the last question, the second tap disposed the
            // in-flight save — the HTTP request was cancelled mid-flight
            // and the chain NEVER completed.
            //
            // That is the app-wide lockout, and it is the one that does
            // not require a stale overlay:
            //
            //   - `saveResult(...)` wraps the request in
            //     `.trackActivity(activityIndicator)`.
            //   - Disposing the subscription before the source emits means
            //     `onNext`/`onError`/`onCompleted` never fire, so the
            //     activity indicator was never told to stop.
            //   - The indicator stays `true`, which drives
            //     `LoadingIndicatorView.rx.isAnimating`, which calls
            //     `LoadingIndicatorView.show()` — a full-window overlay
            //     that absorbs EVERY touch.
            //   - The overlay is attached to the window, so it follows the
            //     student into the next screen. "MEE froze, then MBE froze
            //     the same way, only force-quit helped."
            //
            // `flatMapFirst` ignores a second trigger while one is already
            // running, so the in-flight save is never cancelled and the
            // indicator always gets its completion.
            .flatMapFirst(saveResult(correct:total:))
            .flatMapLatest { saveResultResponse -> Observable<SaveResultResponseM> in
                // V261109.1 — the profile refresh is best-effort and must
                // NEVER gate the result screen.
                //
                // Previously this was:
                //
                //     self.getProfile()
                //         .do { profile in ... }
                //         .map { _ in saveResultResponse }
                //
                // and `getProfile()` ended in `.catch { _ in .never() }`.
                // `never()` emits nothing and never completes, so when the
                // profile fetch failed the whole chain produced no value:
                // `navigator.pushToResultVC(result:)` was never called and
                // the student was stranded on the last question of the
                // section with no way forward and no error shown.
                //
                // Refreshing the profile is a side effect for the
                // scoreboard and the widget, so it now runs as its own
                // subscription and the result push proceeds immediately.
                self.getProfile()
                    .observe(on: MainScheduler.instance)
                    .do(onNext: { profile in
                        Storage.profileInfo = profile
                        Storage.currentLevel = profile.lastSectionName
                        WidgetCenter.shared.reloadAllTimelines()
                    })
                    .subscribe(onNext: { _ in })
                    .disposed(by: disposeBag)
                
                return .just(saveResultResponse)
            }
            .asDriverOnErrorJustComplete()
            .do(onNext: { _ in
                removeAllSavedSectionData()
            })
            .drive(onNext: navigator.pushToResultVC(result:))
            .disposed(by: disposeBag)
        
        let numberOfQuestions = sharedCurrentQuestionIndex
            .map { "Question \($0 + 1)/\(questions.count)" }
        
        input
            .answerTapped
            .withLatestFrom(currentAnswers) { ($0, $1) }
            .map { indexPath, answerSections -> [SelectableAnswer]? in
                guard var answers = answerSections.first?.items,
                      answers.indices.contains(indexPath.item) else {
                    return nil
                }
                
                let questionConfiguration = questionConfiguration(for: answers)
                
                if questionConfiguration.isMultiSelect {
                    var choosenAnswer = answers[indexPath.item]
                    let selectedCount = answers.filter(\.isSelected).count
                    
                    if choosenAnswer.isSelected {
                        choosenAnswer.isSelected = false
                    } else {
                        guard selectedCount < questionConfiguration.requiredSelectionCount else {
                            return answers
                        }
                        choosenAnswer.isSelected = true
                    }
                    
                    answers[indexPath.item] = choosenAnswer
                } else {
                    answers = answers.map {
                        var answer = $0
                        answer.isSelected = false
                        return answer
                    }
                    
                    var choosenAnswer = answers[indexPath.item]
                    choosenAnswer.isSelected = true
                    answers[indexPath.item] = choosenAnswer
                }
                
                return answers
            }
            .unwrap()
            .subscribe(onNext: { answers in
                // V261213 — a distinct "option pick" click when the student
                // selects an answer (separate from the generic button tap,
                // which the swizzle already handled).
                AudioFeedbackManager.shared.playIfEnabled(.select)
                currentSelectedAnswers.accept(selectedIndexPaths(from: answers))
                let focusedIndexPath = currentFocusedAnswer.value
                let nextFocusedAnswer: IndexPath?
                
                if let focusedIndexPath,
                   answers.indices.contains(focusedIndexPath.item),
                   answers[focusedIndexPath.item].isSelected {
                    nextFocusedAnswer = focusedIndexPath
                } else {
                    nextFocusedAnswer = selectedIndexPaths(from: answers).last
                }
                
                currentFocusedAnswer.accept(nextFocusedAnswer)
                currentAnswers.accept([CommonCollectionViewSection(items: answers)])
            })
            .disposed(by: disposeBag)
        
        input
            .checkAnswerTapped
            .withLatestFrom(currentAnswers)
            .compactMap { $0.first?.items }
            .compactMap { answers -> (QuestionEvaluationResult, Bool, String?)? in
                guard let result = evaluationResult(for: answers) else {
                    return nil
                }
                
                let questionConfiguration = questionConfiguration(for: answers)
                let shouldUseContinueButtonTitle = questionConfiguration.isMultiSelect || isLegacyTwoChoiceLevel
                let explainationLink = questions[currentQuestionIndex.value].youtubeURL
                return (result, shouldUseContinueButtonTitle, explainationLink)
            }
            .asDriverOnErrorJustComplete()
            .delay(.milliseconds(100))
            .drive(onNext: { result, shouldUseContinueButtonTitle, explainationLink in
                // V261213 — publish the graded result so the view can
                // render the "+1" / streak badge or the wrong-answer shake.
                answerEvaluated.accept(result)
                navigator.presentAnswerResult(result: result,
                                              level: level,
                                              explainationLink: explainationLink,
                                              shouldUseContinueButtonTitle: shouldUseContinueButtonTitle)
            })
            .disposed(by: disposeBag)
        
        navigator.resultViewPublisher
            .subscribe(onNext: { events in
                switch events {
                case .tryAgainTapped:
                    // Remove all saved data in user defaults
                    removeAllSavedSectionData()
                    
                    // Reset all values
                    previousQuestionIndex = 0
                    currentQuestionIndex.accept(previousQuestionIndex)
                    correctAnswers = 0
                    firstAttemptScores = Array(repeating: -1, count: questions.count)
                    resetSelectionState()
                }
            })
            .disposed(by: disposeBag)
        
        let isDisableCheckAnswer = currentSelectedAnswers
            .map { !$0.isEmpty }
        
        
        input.buttonEliminateAnswerTapped
            .withLatestFrom(currentFocusedAnswer)
            .unwrap()
            .subscribe(onNext: { selectIndex in
                let answers = currentAnswers.value.first?.items ?? []
                var temp: [SelectableAnswer] = []
                for (index, answer) in answers.enumerated() {
                    if selectIndex.item == index {
                        var tempAnswer = answer
                        tempAnswer.isEliminated = !tempAnswer.isEliminated
                        
                        if tempAnswer.isEliminated {
                            eliminateButtonTitle.accept("Uneliminate answer")
                        } else {
                            eliminateButtonTitle.accept("Eliminate answer")
                        }
                        
                        temp.append(tempAnswer)
                    } else {
                        temp.append(answer)
                    }
                }
                
                currentAnswers.accept([CommonCollectionViewSection(items: temp)])
            })
            .disposed(by: disposeBag)
        
        return Output(currentQuestion: currentQuestion,
                      answers: currentAnswers.asObservable(),
                      navigationTitle: .just(sectionDetail.name),
                      numberOfQuestions: numberOfQuestions,
                      scrollToTopInvoked: scrollToTopInvoked.asObservable(),
                      timerText: timerTrigger.asObservable(),
                      isDisableCheckAnswer: isDisableCheckAnswer,
                      eliminateButtonTitle: eliminateButtonTitle.asObservable(),
                      isLoading: activityIndicator.asObservable(),
                      error: errorTracker.asObservable(),
                      answerEvaluated: answerEvaluated.asObservable())
    }

    private func questionConfiguration(for question: QuestionM) -> QuestionConfiguration {
        questionConfiguration(for: question.answers ?? [])
    }
    
    private func questionConfiguration(for answers: [SelectableAnswer]) -> QuestionConfiguration {
        questionConfiguration(for: answers.map(\.answer))
    }
    
    private func questionConfiguration(for answers: [AnswerM]) -> QuestionConfiguration {
        let correctAnswerCount = answers.filter(\.isCorrect).count
        let requiredSelectionCount = max(correctAnswerCount, 1)
        return QuestionConfiguration(requiredSelectionCount: requiredSelectionCount)
    }
    
    private func isLevelNeedToHaveMoreThan90(_ level: Int) -> Bool {
        let ids = [
            8, // Free Essay Drill Sample
            5, // MBE Level Drills
            40, // Mixed MBE Sets
            29, // NG MCQ 1-Choice
            15, // CA MCQ Drills
            4, // FL MCQ Drills
            9, // CA Essay Drills & Videos
            7, // MEE Drills & Videos
            31, // IQS Drafting Sets
            13, // FL Essay Drills
            14, // GA Essay Drills
            10, // CPT Essay Drills
            11, // MPT Essay Drills
            34, // NextGen MPT Essay Drills
            35, // NextGen LPT Drills
            17, // MPRE Drills
            21, // Agency
            22, // Partnerships
            23, // Corps
            24, // Conflicts
            25, // Fam-Law
            26, // Trusts
            27, // Wills
            28 // Sec-Trans
        ]
        
        if ids.contains(level) {
            return true
        }
        return false
    }
    
    private func saveResult(correct: Int,
                            total: Int) -> Observable<SaveResultResponseM> {
        return self.useCase
            .saveSectionResult(id: sectionDetail.id, correct: correct <= total ? correct : total, total: total)
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
            .catch { _ in
                // V261109.1: the previous `.never()` swallowed the error AND
                // never emitted a value, so the downstream
                // `.flatMapLatest { self.getProfile() ... }` never ran and
                // `navigator.pushToResultVC(result:)` was never called. The
                // student was left staring at the last question of the
                // section with no way forward and no error shown.
                //
                // Emit a placeholder instead of nothing: the section is
                // over either way, and the student must reach the result
                // screen. The server-side score may be stale, but the UI
                // is never stranded.
                return .just(SaveResultResponseM(correct: correct, total: total))
            }
    }
    
    private func getProfile() -> Observable<ProfileInfoM> {
        return useCase
            .getProfileInfo()
            .trackError(errorTracker)
            .trackActivity(activityIndicator)
            .catch { _ in
                // V261109.1: the previous `.never()` swallowed the error AND
                // never emitted a value. `never()` never completes, so any
                // chain that depended on this emitting would hang forever
                // — that is what stranded the student on the last question
                // of the section with no way forward.
                //
                // This chain is now best-effort (see the `saveResultTrigger`
                // subscription above), so the only thing that matters here
                // is that it does NOT wedge. Fall back to the cached profile
                // when we have one; otherwise complete without emitting, so
                // the subscription finishes instead of hanging. (`.empty()`
                // completes; `.never()` never completes — that difference is
                // exactly what wedged the flow.)
                if let cached = Storage.profileInfo {
                    return .just(cached)
                }
                return .empty()
            }
    }
}

private struct QuestionConfiguration {
    let requiredSelectionCount: Int
    
    var isMultiSelect: Bool {
        requiredSelectionCount > 1
    }
    
    var pointsAvailable: Int {
        requiredSelectionCount
    }
}
