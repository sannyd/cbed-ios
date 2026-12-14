//
//  ScoreboardAPIUseCase.swift
//  ScoreboardAPIUseCase
//
//  Created by Jimmy Hoang on 28/07/2021.
//

import RxSwift

protocol ScoreboardAPIUseCase {
    func getScoreboard() -> Single<ScoreboardResponseM>
}

extension ScoreboardAPIUseCase {
    func getScoreboard() -> Single<ScoreboardResponseM> {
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
            .request(ScoreboardRouter.getScoreboard)
    }
}
