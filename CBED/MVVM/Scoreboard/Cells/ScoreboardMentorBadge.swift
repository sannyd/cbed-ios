//
//  ScoreboardMentorBadge.swift
//  CBED
//
//  V261216 -- the gold MENTOR badge on the scoreboard.
//
//  A student who has referred at least one person through the viral
//  referral loop earns this badge next to their name on the
//  leaderboard.
//
//  It is a small gold pill, not an icon: the word MENTOR is what
//  carries the meaning, and a gold outline at 14pt would not read
//  on a phone.  The colours are the Road artwork's own gold and
//  navy, so it looks like it belongs to the same world as the
//  sprites and the rank cards.
//

import UIKit

/// The gold MENTOR pill.
final class ScoreboardMentorBadge: UIView {

    /// The artwork's gold.
    private static let gold = UIColor(red: 0.85, green: 0.68, blue: 0.28, alpha: 1)
    /// The artwork's navy.
    private static let navy = UIColor(red: 0.055, green: 0.082, blue: 0.153, alpha: 1)

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        backgroundColor = Self.gold
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous

        label.text = "MENTOR"
        label.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 10)
        label.textColor = Self.navy
        label.textAlignment = .center

        addSubview(label)
        label.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 2, left: 7, bottom: 2, right: 7))
        }
    }
}
