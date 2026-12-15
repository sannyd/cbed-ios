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
//    * a progress bar reading "X/total" — 56 on the standard track,
//      21 on the Baby Bar, 7 on the NextGen UBE.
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

    /// V261215 — the last rendered state, kept so the banner can
    /// re-render with a new avatar style without refetching the road.
    private var currentProgress: RoadProgress = .empty
    private var currentStyle: AvatarStyle = .neutral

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

        // V261215 — the banner must never be invisible: `isHidden` and
        // a zero alpha would leave a blank strip on Home.
        isHidden = false
        alpha = 1

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
        isUserInteractionEnabled = true

        // V261215 — the artwork is a FULL-BODY portrait, so the tile
        // must be taller than it is wide or the figure's feet are
        // clipped. 36x36 is a square and cuts the boots off.
        avatarImageView.contentMode = .scaleAspectFit
        avatarImageView.layer.cornerRadius = 18
        avatarImageView.clipsToBounds = true

        // Set in `configure(with:)`: the Baby Bar's road is a "Road
        // to 2L / 2E", not a "Road to Esquire".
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
            // V261215 — portrait framing: the sprite is 120x160, so a
            // square 36x36 tile clips the figure's feet. 30x40 fits
            // the whole body without the banner growing.
            make.width.equalTo(30)
            make.height.equalTo(40)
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
        currentProgress = progress
        currentStyle = style

        // The mini avatar shows the rank of the ZONE the student is
        // working in, which is the same rule the map screen uses for
        // a stone's artwork.
        //
        // It used to show `targetRank` -- the rank the student is
        // working TOWARD, one PAST the current zone -- so at 1/56 the
        // banner said "Summer Associate" while the map showed the
        // 1L Student badge on the active stone.
        avatarImageView.image = progress.currentZoneMilestone.rank.image(style: style)
        rankLabel.text = progress.currentZoneMilestone.title
        countLabel.text = "\(progress.completedCount)/\(progress.totalStones)"

        // The feature's title follows the track: the Baby Bar's road
        // is a "Road to 2L / 2E", not a "Road to Esquire".
        titleLabel.text = progress.track.featureTitle

        updateProgressBar(fraction: progress.progressFraction)
    }

    /// V261215 — re-render the banner with a new avatar style.
    ///
    /// The student can change their style in Settings while Home is off
    /// screen; without this the banner would keep showing the old
    /// silhouette until the next network round-trip.
    func setStyle(_ style: AvatarStyle) {
        guard style != currentStyle else { return }
        currentStyle = style
        avatarImageView.image = currentProgress.currentZoneMilestone.rank.image(style: style)
    }

    /// Size the progress fill.
    ///
    /// The track's width is only known AFTER layout, so the fill is
    /// recomputed in `layoutSubviews` as well. Sizing it once at
    /// configure time leaves the bar empty on the first paint, because
    /// `progressTrack.bounds` is still zero.
    private func updateProgressBar(fraction: CGFloat) {
        let clamped = max(0, min(1, fraction))
        let trackWidth = progressTrack.bounds.width
        guard trackWidth > 0 else {
            // Not laid out yet: `layoutSubviews` will call us again.
            progressWidthConstraint?.update(offset: 0)
            return
        }
        progressWidthConstraint?.update(offset: trackWidth * clamped)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The track's width is only known here.
        updateProgressBar(fraction: currentProgress.progressFraction)
    }

    // MARK: - Actions

    @objc private func handleTap() {
        onTap?()
    }
}
