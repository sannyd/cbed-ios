//
//  SectionUseCase.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import Foundation
import RxSwift

protocol SectionAPIUseCase {
    func getSectionByID(id: Int) -> Single<SectionDetailM>
    func searchSection(request: SearchSectionRequestM) -> Single<SectionSearchResponseM>
    func searchEssay(request: SearchSectionRequestM) -> Single<SectionSearchResponseM>
    func saveSectionResult(id: Int,
                           correct: Int,
                           total: Int) -> Single<SaveResultResponseM>
}

extension SectionAPIUseCase {
    func getSectionByID(id: Int) -> Single<SectionDetailM> {
        // V261213 — see the note in `ProfileUseCase.getProfileInfo()`.
        // In guest mode ("alternative config" / "Newcomer") there is no
        // signed-in user, so this request would be refused by
        // `JWTAccessTokenAdapter` before it reached the network and
        // surface as the false "There appears to be no internet
        // connectivity" alert. Skip it instead.
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        return APIClient
            .shared
            .request(SectionRouter.getSectionByID(id))
    }
    
    func searchSection(request: SearchSectionRequestM) -> Single<SectionSearchResponseM> {
        // V261213 — see the note in `ProfileUseCase.getProfileInfo()`.
        // In guest mode ("alternative config" / "Newcomer") there is no
        // signed-in user, so this request would be refused by
        // `JWTAccessTokenAdapter` before it reached the network and
        // surface as the false "There appears to be no internet
        // connectivity" alert. Skip it instead.
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        guard let params = request.toParams() else {
            return .error(CustomError.CannotGetParams)
        }
        return APIClient
            .shared
            .request(SectionRouter.searchSection(params: params))
    }
    
    func searchEssay(request: SearchSectionRequestM) -> Single<SectionSearchResponseM> {
        // V261213 — see the note in `ProfileUseCase.getProfileInfo()`.
        // In guest mode ("alternative config" / "Newcomer") there is no
        // signed-in user, so this request would be refused by
        // `JWTAccessTokenAdapter` before it reached the network and
        // surface as the false "There appears to be no internet
        // connectivity" alert. Skip it instead.
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        guard let params = request.toParams() else {
            return .error(CustomError.CannotGetParams)
        }
        return APIClient
            .shared
            .request(SectionRouter.searchEssays(params: params))
    }
    
    func saveSectionResult(id: Int,
                           correct: Int,
                           total: Int) -> Single<SaveResultResponseM> {
        // V261213 — in guest mode ("alternative config" / "Newcomer") there
        // is no signed-in user, so this request would be refused by
        // `JWTAccessTokenAdapter` before it reached the network, and the
        // refusal surfaced as the false "There appears to be no internet
        // connectivity" alert.
        //
        // A guest has no account to record progress against, so the save
        // is SKIPPED entirely rather than attempted and failed. The exam
        // flow still works: `ExamViewModel.saveResult(...)` treats the
        // error as best-effort and moves the student on to the result
        // screen.
        guard hasAccessToken else {
            return .error(AuthError.notAuthenticated)
        }

        return APIClient
            .shared
            .request(SectionRouter.saveSectionResult(id: id,
                                                     correct: correct,
                                                     total: total))
    }
}

