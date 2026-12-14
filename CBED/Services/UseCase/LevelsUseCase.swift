//
//  LevelUseCase.swift
//  CBED
//
//  Created by Jimmy Hoang on 13/06/2021.
//

import Foundation
import RxSwift

protocol LevelsUseCase {
    func getAllLevels() -> Single<[LevelM]>
//    func getLevelByID(_ id: Int) -> Single<LevelDetailM>
}

extension LevelsUseCase {
    func getAllLevels() -> Single<[LevelM]> {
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
            .request(LevelRouter.getAllLevels)
    }
    
//    func getLevelByID(_ id: Int) -> Single<LevelDetailM> {
//        return APIClient
//            .shared
//            .request(LevelRouter.getLevelByID(id))
//    }
}
