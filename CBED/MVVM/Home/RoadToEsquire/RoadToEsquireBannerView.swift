//
//  RoadToEsquireBannerView.swift
//  CBED
//
//  V261215 — the compact "Road to Esquire" progress banner shown at
//  the top of the Home tab.
//
//  It carries three things:
//    * the student's mini silhouette avatar (36pt),
//    * the rank they have earned,
//    * a progress bar reading "X/56".
//
//  Tapping it opens the full map.
//

import UIKit
import SnapKit

final class RoadToEsquireBannerView: UIView {

    // MARK: - Callbacks

    var onTap: (() -> Void)?

    // MARK: - Subviews

    private let avatarImageView = UIImageView()
    private let titleLabel = UILabel()
    private let rankLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let countLabel = UILabel()
    private let chevron = UIImageView()

    private var progressWidthConstraint: Constraint?

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    // MARK: - Build

    private func buildUI() {
        backgroundColor = UIColor(named: "Cell Color") ?? .secondarySystemBackground
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
        isUserInteractionEnabled = true

        avatarImageView.contentMode = .scaleAspectFit
        avatarImageView.layer.cornerRadius = 18
        avatarImageView.clipsToBounds = true

        titleLabel.text = "Road to Esquire"
        titleLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 14)
        titleLabel.textColor = .label

        rankLabel.text = ""
        rankLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 12)
        rankLabel.textColor = .secondaryLabel

        countLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 12)
        countLabel.textColor = .secondaryLabel
        countLabel.textAlignment = .right

        progressTrack.backgroundColor = UIColor.systemGray5
        progressTrack.layer.cornerRadius = 3
        progressTrack.clipsToBounds = true

        progressFill.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue
        progressFill.layer.cornerRadius = 3

        chevron.image = UIImage(systemName: "chevron.right")
        chevron.tintColor = .tertiaryLabel
        chevron.contentMode = .scaleAspectFit

        addSubview(avatarImageView)
        addSubview(titleLabel)
        addSubview(rankLabel)
        addSubview(countLabel)
        addSubview(progressTrack)
        addSubview(progressFill)
        addSubview(chevron)

        avatarImageView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(36)
        }

        chevron.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-12)
            make.centerY.equalToSuperview()
            make.width.equalTo(8)
            make.height.equalTo(14)
        }

        countLabel.snp.makeConstraints { make in
            make.trailing.equalTo(chevron.snp.leading).offset(-8)
            make.centerY.equalToSuperview()
        }

        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarImageView.snp.trailing).offset(10)
            make.trailing.lessThanOrEqualTo(countLabel.snp.leading).offset(-8)
            make.top.equalToSuperview().offset(12)
        }

        rankLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.lessThanOrEqualTo(countLabel.snp.leading).offset(-8)
            make.top.equalTo(titleLabel.snp.bottom).offset(1)
        }

        progressTrack.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.equalTo(countLabel.snp.leading).offset(-8)
            make.top.equalTo(rankLabel.snp.bottom).offset(7)
            make.height.equalTo(6)
            make.bottom.equalToSuperview().offset(-12)
        }

        progressFill.snp.makeConstraints { make in
            make.leading.top.bottom.equalTo(progressTrack)
            progressWidthConstraint = make.width.equalTo(0).constraint
        }
    }

    // MARK: - Configure

    /// Render the banner.
    ///
    /// - Parameters:
    ///   - progress: the computed road state.
    ///   - style: the student's chosen avatar style.
    func configure(progress: RoadProgress, style: AvatarStyle) {
        // The mini avatar shows the rank the student is WORKING TOWARD,
        // so the banner reflects where they are going, not just where
        // they have been.
        avatarImageView.image = progress.targetRank.image(style: style)
        rankLabel.text = progress.targetRank.title
        countLabel.text = "\(progress.completedCount)/\(RoadProgress.totalStones)"

        let fraction = progress.progressFraction
        progressWidthConstraint?.update(offset: 0)
        layoutIfNeeded()

        let trackWidth = progressTrack.bounds.width
        let fillWidth = trackWidth * max(0, min(1, fraction))
        progressWidthConstraint?.update(offset: fillWidth)
    }

    // MARK: - Actions

    @objc private func handleTap() {
        onTap?()
    }
}
