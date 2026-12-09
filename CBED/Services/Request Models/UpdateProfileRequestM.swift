import Foundation

struct UpdateProfileRequestM: BaseRequestM, Encodable {
    let name: String?
    let state: String?
    let phone: String?
    let essayCount: Int?
    let mptCount: Int?
    /// 2026-12-09 — the Settings screen's "Exam location".
    ///
    /// It used to live only in UserDefaults, so the server never knew
    /// which students are on the NextGen curriculum. The backend stores
    /// it and auto-syncs the NextGen cohort flag from it, which is what
    /// drives the Scoreboard leaderboards.
    let examLocation: String?
    
    init(name: String? = nil, state: String? = nil, phone: String? = nil, essayCount: Int? = nil, mptCount: Int? = nil, examLocation: String? = nil) {
        self.name = name
        self.state = state
        self.phone = phone
        self.essayCount = essayCount
        self.mptCount = mptCount
        self.examLocation = examLocation
    }
    
    enum CodingKeys: String, CodingKey {
        case name, state
        case phone = "phone_number"
        case essayCount = "essay_count"
        case mptCount = "mpt_count"
        case examLocation = "exam_location"
    }
}
