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
        /// V261214 — the fingerprint of the question set that the cached
        /// progress below belongs to. See `questionSetFingerprint`.
        let sectionQuestionSetKey = "section_question_set_\(sectionDetail.id)"
        
        func removeAllSavedSectionData() {
            UserDefaults.standard.removeObject(forKey: sectionKey)
            UserDefaults.standard.removeObject(forKey: sectionStartTime)
            UserDefaults.standard.removeObject(forKey: sectionEndTime)
            UserDefaults.standard.removeObject(forKey: sectionResult)
            UserDefaults.standard.removeObject(forKey: sectionFirstAttemptScoresKey)
            UserDefaults.standard.removeObject(forKey: sectionQuestionSetKey)
        }
        
        let questions = sectionDetail.questions ?? []
        let maximumScore = questions.reduce(0) { partialResult, question in
            partialResult + questionConfiguration(for: question).pointsAvailable
        }
        
        // V261214 — RESUME GUARD.
        //
        // The exam caches its progress in `UserDefaults` under keys that
        // are scoped ONLY by section id:
        //
        //     section_<id>                      -> the question index
        //     section_result_<id>               -> the running score
        //     section_first_attempt_scores_<id> -> per-question scores
        //
        // None of them record WHICH question set that progress belongs
        // to. The server can change a section's questions at any time
        // (a question added, removed, replaced, or reordered by the
        // admin), and the app has no version marker to notice. So a
        // student who left an exam half-done, and comes back after the
        // bank changed, resumes against a STALE state:
        //
        //   - `section_<id>` can point past the end of the new question
        //     list, or at a DIFFERENT question than the one the student
        //     remembers answering;
        //   - `section_result_<id>` carries a score earned against the
        //     OLD questions, so the new run is credited with answers
        //     the student never gave, or loses credit for ones they did;
        //   - `section_first_attempt_scores_<id>` is an array whose
        //     LENGTH matches the old question count, so its indices no
        //     longer line up with the new questions.
        //
        // The old code already half-handled the length mismatch:
        //
        //     if firstAttemptScores.count != questions.count {
        //         firstAttemptScores = Array(repeating: -1, count: questions.count)
        //     }
        //
        // but that only catches a COUNT change. A bank that swaps one
        // question for another keeps the count identical, and the stale
        // per-question scores then land on the WRONG questions. And
        // `correctAnswers` was never checked against the question set at
        // all -- it was merely clamped to `maximumScore`.
        //
        // The fix is to FINGERPRINT the question set and compare it to
        // the fingerprint stored alongside the progress. Any difference
        // -- a different question, a different answer set, a different
        // order -- invalidates the whole cached run, and the section
        // restarts cleanly from question 1 with a score of 0.
        //
        // The fingerprint is the question ids in order, plus each
        // question's answer ids. That covers every change that could
        // make the cached progress meaningless: added, removed,
        // reordered, or re-graded questions, and answers added, removed
        // or re-ordered under a question.
        let questionSetFingerprint: String = {
            var parts: [String] = []
            parts.append("n\(questions.count)")
            for question in questions {
                parts.append("q\(question.id)")
                let answerIds = (question.answers ?? [])
                    .map { "\($0.id):\($0.isCorrect ? 1 : 0)" }
                    .sorted()
                    .joined(separator: ",")
                parts.append("a[\(answerIds)]")
            }
            return parts.joined(separator: "|")
        }()
        
        // Read the cached fingerprint BEFORE deciding whether the rest of
        // the cached state can be trusted.
        let cachedQuestionSetFingerprint = UserDefaults.standard.string(forKey: sectionQuestionSetKey)
        
        // A missing fingerprint means the progress was cached by a build
        // that did not write one -- i.e. it predates this guard, so its
        // provenance cannot be established. Treat it as a mismatch and
        // start clean.
        let cachedProgressMatchesCurrentQuestionSet = cachedQuestionSetFingerprint != nil
            && cachedQuestionSetFingerprint == questionSetFingerprint
        
        if !cachedProgressMatchesCurrentQuestionSet {
            // Only wipe when there is actually something to wipe; a
            // first-ever entry has nothing cached and should stay quiet.
            if cachedQuestionSetFingerprint != nil
                || UserDefaults.standard.object(forKey: sectionKey) != nil
                || UserDefaults.standard.object(forKey: sectionResult) != nil
                || UserDefaults.standard.object(forKey: sectionFirstAttemptScoresKey) != nil {
                removeAllSavedSectionData()
            }
        }
        
        // V261214 — a cached index that points outside the CURRENT
        // question list would make `questions[currentQuestionIndex]`
        // trap on an out-of-bounds subscript, leaving the exam showing
        // no question at all. Clamp it, and treat an out-of-range index
        // as "no usable progress" so the student is not dropped into
        // the middle of a section with no score.
        let cachedQuestionIndex = UserDefaults.standard.value(forKey: sectionKey) as? Int ?? 0
        let cachedIndexIsUsable = cachedQuestionIndex >= 0 && cachedQuestionIndex < questions.count
        var previousQuestionIndex = cachedIndexIsUsable ? cachedQuestionIndex : 0
        
        // The cached progress may only be resumed when BOTH the question
        // set matches AND the cached index still points at a question
        // that exists.
        let canResumeCachedProgress = cachedProgressMatchesCurrentQuestionSet && cachedIndexIsUsable
        
        // V261214 — the cached index points outside the CURRENT question
        // list, so it is unusable. Wipe the cached run so the stale
        // index does not linger in `UserDefaults` and get re-read (and
        // re-clamped) on the next entry.
        if !cachedIndexIsUsable,
           UserDefaults.standard.object(forKey: sectionKey) != nil {
            removeAllSavedSectionData()
        }
        
        let currentQuestionIndex = BehaviorRelay<Int>(value: previousQuestionIndex)
        let currentSelectedAnswers = BehaviorRelay<[IndexPath]>(value: [])
        let currentFocusedAnswer = BehaviorRelay<IndexPath?>(value: nil)
        let sharedCurrentQuestionIndex = currentQuestionIndex.share(replay: 1)
        let currentAnswers = BehaviorRelay<[CommonCollectionViewSection<SelectableAnswer>]>(value: [])
        let saveResultTrigger = PublishRelay<Void>()
        /// V261213 — the most recently graded answer, so the view can
        /// react to a correct / partial / wrong outcome.
        let answerEvaluated = PublishRelay<QuestionEvaluationResult>()
        // V261214 — only resume the cached score when the cached run
        // provably belongs to the current question set. Otherwise the
        // student is credited with answers to questions that no longer
        // exist.
        let previousCorrectAnswers = canResumeCachedProgress
            ? (UserDefaults.standard.value(forKey: sectionResult) as? Int ?? 0)
            : 0
        var correctAnswers = min(previousCorrectAnswers, maximumScore)
        var firstAttemptScores = canResumeCachedProgress
            ? (UserDefaults.standard.array(forKey: sectionFirstAttemptScoresKey) as? [Int]
                ?? Array(repeating: -1, count: questions.count))
            : Array(repeating: -1, count: questions.count)
        if firstAttemptScores.count != questions.count {
            firstAttemptScores = Array(repeating: -1, count: questions.count)
        }
        // Record the fingerprint for the run that is starting now, so the
        // NEXT entry can tell whether this progress is still current.
        UserDefaults.standard.setValue(questionSetFingerprint, forKey: sectionQuestionSetKey)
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
        
        // V261214 — the answer list is built ONCE PER QUESTION, not once
        // per EMISSION.
        //
        // `builtAnswersQuestionId` records which question the currently
        // displayed answer list belongs to. `ensureAnswersBuilt` rebuilds
        // the list only when the question actually CHANGED, so a
        // re-emission of the same question (an extra `viewWillAppear`,
        // an idle refresh) cannot re-roll the options under the student.
        //
        // The SHUFFLE is deliberately kept -- a student must not be able
        // to rely on the option's slot across questions. What is removed
        // is the *redundant* re-roll of an already-rendered question.
        var builtAnswersQuestionId: Int?
        
        func ensureAnswersBuilt(for question: QuestionM) {
            guard builtAnswersQuestionId != question.id else { return }
            let answers = makeSelectableAnswers(for: question)
            currentAnswers.accept([CommonCollectionViewSection(items: answers)])
            builtAnswersQuestionId = question.id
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
                // V261214 — build the next question's options (shuffled).
                ensureAnswersBuilt(for: questions[currentQuestionIndex.value])
                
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
                // V261214 — the explanation overlay was dismissed with the
                // SECOND button ("Try Again" / the right-hand action),
                // which does NOT advance to the next question.
                //
                // The options are deliberately RE-SHUFFLED here: the
                // student is going to be asked the SAME question again,
                // and re-rolling the option order stops them from
                // relying on the slot the right answer happened to
                // occupy on the first attempt.
                //
                // This is the ONE place a re-shuffle is wanted. The
                // `currentQuestion` stream below does NOT re-roll, so an
                // idle re-emission cannot scramble the options while
                // the student is reading them.
                let answers = makeSelectableAnswers(for: questions[currentQuestionIndex.value])
                    .map {
                        var answer = $0
                        answer.isCheck = true
                        return answer
                    }
                currentAnswers.accept([CommonCollectionViewSection(items: answers)])
                // The list just built IS the list for this question, so
                // mark it as built. Clearing the marker instead would let
                // the next `ensureAnswersBuilt` roll the options AGAIN,
                // which would throw away the `isCheck = true` marking
                // that paints the graded answer red.
                builtAnswersQuestionId = questions[currentQuestionIndex.value].id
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
                
                // V261214 — remember which question the student was on
                // BEFORE the handler runs, so we can tell afterwards
                // whether they are going to be asked the SAME question
                // again (the "Try Again" path) or are advancing.
                let questionIndexBefore = currentQuestionIndex.value
                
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
                
                // V261214 — RE-SHUFFLE WHEN THE STUDENT IS RE-TRIING THE
                // SAME QUESTION.
                //
                // On the "Try Again" levels (the ones in
                // `usesFirstAttemptRetryScoring` and
                // `requires90PercentProgression`) a WRONG answer does NOT
                // advance: the student stays on the same question and is
                // asked it again. The options must therefore be re-rolled
                // for that attempt, so the student cannot simply tap the
                // same slot they tapped last time and ride the shuffle.
                //
                // This is the ONLY path that re-rolls the options of a
                // question the student is still on. The `currentQuestion`
                // stream below deliberately does NOT re-roll on its own,
                // so an idle re-emission cannot scramble the options
                // while the student is reading them.
                //
                // Clearing `builtAnswersQuestionId` is what asks the
                // stream to rebuild. The rebuild itself happens in
                // `ensureAnswersBuilt`, which is the single place that
                // knows how to build a question's option list, so the
                // options are rolled exactly once per attempt.
                //
                // The condition "the index did not change" is exactly the
                // retry condition: if the handler advanced to the next
                // question, the index differs, and that question's
                // options were already built (and shuffled) by
                // `advanceToNextQuestionOrSaveResult`.
                if currentQuestionIndex.value == questionIndexBefore {
                    // The student is being handed a FRESH attempt, so the
                    // option list must be rolled again.
                    builtAnswersQuestionId = nil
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
                // V261214 — build the option list for this question, but
                // ONLY if it is a different question from the one already
                // on screen.
                //
                // This `do(onNext:)` fires on EVERY emission of the
                // question stream, and it used to call
                // `makeSelectableAnswers(for:)` unconditionally -- which
                // SHUFFLES the options afresh. That meant the very same
                // question could render its options in a different order
                // every time the stream emitted, so an option the student
                // had already read, marked as eliminated, or was about to
                // tap could MOVE under their finger between renders.
                //
                // `ensureAnswersBuilt` keys off the question id, so:
                //
                //   - a NEW question (advancing) builds and shuffles,
                //     which is the behaviour we want;
                //   - a RE-EMISSION of the same question (an extra
                //     `viewWillAppear`, an idle refresh) leaves the
                //     options exactly where they were.
                //
                // The SHUFFLE itself is deliberately KEPT: the student
                // must not be able to rely on slot muscle memory across
                // questions. What is removed is the *redundant* re-roll
                // of an already-rendered question.
                ensureAnswersBuilt(for: question)
                
                // The selection state is still reset here, because a new
                // question genuinely starts with nothing selected.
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
            .drive(onNext: { [self] result in
                // V261216 — the share card names the level and the
                // subject, so the section's name has to reach the
                // Result screen.
                navigator.pushToResultVC(result: result,
                                         sectionName: sectionDetail.name,
                                         sectionId: sectionDetail.id)
            })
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
                    // V261214 — "Try Again" is a FRESH attempt at the
                    // section, so the options must be rolled again.
                    //
                    // Clearing the marker asks `ensureAnswersBuilt` to
                    // rebuild when the question stream next emits. It
                    // matters for a ONE-question section, where the
                    // restart lands on the same question id -- without
                    // this the student would be shown the options in the
                    // exact order they had just seen, which defeats the
                    // shuffle.
                    builtAnswersQuestionId = nil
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
