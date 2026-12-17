//
//  ScoreCell.swift
//  CBED
//
//  Created by Jimmy Hoang on 7/25/21.
//

import UIKit

class ScoreCell: UICollectionViewCell, CellType {
    static var cellHeight: CGFloat {
        return 80
    }
    
    static var cellWidth: CGFloat {
        return UIScreen.main.bounds.width - 20 - 20
    }
    
    typealias T = ScoreM
    
    @IBOutlet weak var profileImageView: UIImageView!
    @IBOutlet weak var labelUserID: UILabel!
    @IBOutlet weak var labelUserPosition: UILabel!

    /// V261216 -- the gold MENTOR badge.
    ///
    /// It is added in code rather than in the XIB, because it is only
    /// present on SOME rows -- the ones whose student has referred at
    /// least one person -- and a hidden view in the XIB would sit in
    /// the layout of every other row.
    private var mentorBadge: ScoreboardMentorBadge?

    override func awakeFromNib() {
        super.awakeFromNib()
        // Initialization code
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // V261216 -- the badge is per-row state, so a recycled cell
        // must not inherit the previous row's badge.
        mentorBadge?.removeFromSuperview()
        mentorBadge = nil
    }

    /// V261216 -- show or hide the gold MENTOR badge.
    private func setMentorBadge(visible: Bool) {
        guard visible != (mentorBadge != nil) else { return }

        if visible {
            let badge = ScoreboardMentorBadge()
            badge.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.leadingAnchor.constraint(equalTo: labelUserID.trailingAnchor, constant: 8),
                badge.centerYAnchor.constraint(equalTo: labelUserID.centerYAnchor)
            ])
            mentorBadge = badge
        } else {
            mentorBadge?.removeFromSuperview()
            mentorBadge = nil
        }
    }
    
    func populateData(_ data: ScoreM) {
        if IsEnableLogin {
            profileImageView.loadImage(with: data.avatar, placeholder: #imageLiteral(resourceName: "img_user_placeholder"))
        } else {
            profileImageView.image = #imageLiteral(resourceName: "img_user_placeholder")
        }

        labelUserID.text = "ID - \(data.id)"

        // V261216 -- the gold MENTOR badge, for a student who has
        // referred at least one person through the referral loop.
        setMentorBadge(visible: data.hasMentorBadge)

        if data.isEssay {
            // Essays chip selected — show the user's essay count prominently.
            labelUserPosition.text = "\(data.essaysCount)"
            labelUserPosition.textColor = Constants.PrimaryTextColor
        } else if data.isMpt {
            // M/PTs chip selected — show the user's M/PT count prominently.
            labelUserPosition.text = "\(data.mptCount)"
            labelUserPosition.textColor = Constants.PrimaryTextColor
        } else if let displayText = data.displayText, !displayText.isEmpty {
            // A non-default section chip is selected; the view model has
            // populated `displayText` with the per-section text to render
            // (e.g. "MBE: Level 7 - Property", "NG 1-Choice: Level 3").
            labelUserPosition.text = displayText
            labelUserPosition.textColor = Constants.PrimaryTextColor
        } else {
            // Default ('All') — show the user's MBE level chip with the
            // existing color helper. The optional is unwrapped here with
            // `?? "N/A"` so Swift's `Optional(...)` debug description
            // never leaks into the UI.
            let fallback = data.lastSectionName ?? "N/A"
            labelUserPosition.applyScoreboardLevelColor(for: fallback)
        }

    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        profileImageView.setRoundShape()
    }
}
