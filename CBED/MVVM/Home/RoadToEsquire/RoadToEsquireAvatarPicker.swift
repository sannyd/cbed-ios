//
//  RoadToEsquireAvatarPicker.swift
//  CBED
//
//  V261215 — the 3-style avatar picker.
//
//  It is shown:
//    * on the student's FIRST visit to the map (they have not chosen a
//      style yet), and
//    * from Settings' "Change Avatar Style" row.
//
//  The picker shows the three silhouettes as LUMINOUS gold-on-navy
//  tiles, matching the generated artwork.
//

import UIKit
import SnapKit

final class RoadToEsquireAvatarPicker: UIView {

    // MARK: - Callbacks

    /// Called when the student picks a style.
    var onSelect: ((AvatarStyle) -> Void)?

    /// Called when the student dismisses without choosing (only
    /// possible from the Settings entry point — the first-visit picker
    /// requires a choice).
    var onCancel: (() -> Void)?

    // MARK: - Subviews

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let stack = UIStackView()
    private let cancelButton = UIButton(type: .system)
    private var optionViews: [AvatarStyle: RoadToEsquireAvatarOptionView] = [:]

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
        backgroundColor = UIColor(named: "Background") ?? .systemBackground

        titleLabel.text = "Choose Your Avatar"
        titleLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 22)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center

        subtitleLabel.text = "Your silhouette grows with you on the Road to Esquire."
        subtitleLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 14)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 12

        for style in AvatarStyle.allCases {
            let option = RoadToEsquireAvatarOptionView(style: style)
            option.onTap = { [weak self] style in
                self?.handleSelect(style)
            }
            optionViews[style] = option
            stack.addArrangedSubview(option)
        }

        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.titleLabel?.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 16)
        cancelButton.setTitleColor(.secondaryLabel, for: .normal)
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)

        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(stack)
        addSubview(cancelButton)

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(32)
            make.leading.trailing.equalToSuperview().inset(20)
        }

        subtitleLabel.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(8)
            make.leading.trailing.equalToSuperview().inset(32)
        }

        stack.snp.makeConstraints { make in
            make.top.equalTo(subtitleLabel.snp.bottom).offset(28)
            make.leading.trailing.equalToSuperview().inset(20)
            make.height.equalTo(180)
        }

        cancelButton.snp.makeConstraints { make in
            make.top.equalTo(stack.snp.bottom).offset(20)
            make.centerX.equalToSuperview()
        }
    }

    // MARK: - Configure

    /// Highlight the currently selected style.
    func setSelected(_ style: AvatarStyle?) {
        for (optionStyle, view) in optionViews {
            view.setSelected(optionStyle == style)
        }
    }

    // MARK: - Actions

    private func handleSelect(_ style: AvatarStyle) {
        Storage.avatarStyle = style
        NotificationCenter.default.post(name: .RoadToEsquireAvatarStyleChanged, object: nil)
        onSelect?(style)
    }

    @objc private func handleCancel() {
        onCancel?()
    }
}

// MARK: - Option tile

/// One selectable style tile.
final class RoadToEsquireAvatarOptionView: UIView {

    var onTap: ((AvatarStyle) -> Void)?

    private let style: AvatarStyle
    private let imageView = UIImageView()
    private let nameLabel = UILabel()
    private let ringView = UIView()

    init(style: AvatarStyle) {
        self.style = style
        super.init(frame: .zero)
        buildUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildUI() {
        backgroundColor = UIColor(named: "Cell Color") ?? .secondarySystemBackground
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous

        imageView.image = RoadRank.firstYearStudent.image(style: style)
        // V261215 — the sprite is a full-body portrait (120x160), so
        // it must be fitted, not stretched, and the tile must be
        // taller than it is wide or the figure's feet are clipped.
        imageView.contentMode = .scaleAspectFit

        nameLabel.text = style.displayName
        nameLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 13)
        nameLabel.textColor = .label
        nameLabel.textAlignment = .center

        ringView.layer.borderWidth = 2
        ringView.layer.borderColor = (UIColor(named: "Primary Blue") ?? .systemBlue).cgColor
        ringView.layer.cornerRadius = 10
        ringView.isHidden = true

        addSubview(imageView)
        addSubview(nameLabel)
        addSubview(ringView)

        imageView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(14)
            make.centerX.equalToSuperview()
            // V261215 — portrait framing: 80x104 matches the 120x160
            // sprite's aspect, so the whole figure including the
            // shoes is visible.
            make.width.equalTo(80)
            make.height.equalTo(104)
        }

        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(imageView.snp.bottom).offset(10)
            make.leading.trailing.equalToSuperview().inset(4)
            make.bottom.lessThanOrEqualToSuperview().offset(-14)
        }

        ringView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        isUserInteractionEnabled = true
    }

    func setSelected(_ selected: Bool) {
        ringView.isHidden = !selected
    }

    @objc private func handleTap() {
        onTap?(style)
    }
}
