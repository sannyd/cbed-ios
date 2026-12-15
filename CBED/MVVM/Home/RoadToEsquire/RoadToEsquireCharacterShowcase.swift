//
//  RoadToEsquireCharacterShowcase.swift
//  CBED
//
//  V261215 — the tap-to-zoom character showcase.
//
//  Tapping the active stone's sprite, or any Level header's rank
//  preview badge, opens this: a dark-navy-and-gold overlay showing ONE
//  rank's artwork at full size, the gear that rank unlocks, and
//  left/right navigation through all seven ranks.
//
//  It is presented over the map, so the student never loses their
//  place on the road.
//

import UIKit
import SnapKit

// MARK: - View controller

final class RoadCharacterShowcaseViewController: UIViewController {

    // MARK: - Callbacks

    /// Called when the student picks a different avatar style here.
    ///
    /// The map re-renders its sprites from the same `Storage` value, so
    /// the choice is shared by the banner, the map and the picker.
    var onStyleChanged: ((AvatarStyle) -> Void)?

    // MARK: - State

    /// The rank the showcase opened on.
    private let initialRank: RoadRank

    /// Every rank the student has unlocked.
    ///
    /// This is a SET, not a single boolean for the rank the showcase
    /// opened on.  The old code derived "unlocked" from the rank the
    /// student TAPPED (`rank <= tappedRank`), which meant that opening
    /// a LOCKED Rank 6 badge made every lower rank read UNLOCKED even
    /// for a student at 1/56 who had earned none of them.  The truth
    /// comes from the student's progress, so it is passed in.
    private let unlockedRanks: Set<RoadRank>

    /// The student's avatar style.
    private var style: AvatarStyle

    /// The rank currently on screen.
    private var currentRank: RoadRank

    // MARK: - Subviews

    private let backdrop = UIView()
    private let card = UIView()
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let eyebrowLabel = UILabel()
    private let rankLabel = UILabel()
    private let statusPill = UILabel()
    /// The pill lives in a FILL-aligned stack, so it would stretch
    /// across the whole card. This wrapper centres it instead.
    private let statusRow = UIView()
    private let pager = UIScrollView()
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let dotsRow = UIStackView()
    private let gearStack = UIStackView()
    private let styleButton = UIButton(type: .system)
    private let styleRow = UIStackView()
    private let closeButton = UIButton(type: .system)

    /// One sprite per rank, in rank order.
    private var pageImages: [UIImageView] = []

    /// The seven page dots.
    private var dotViews: [UIView] = []

    /// The three style buttons.
    private var styleButtons: [AvatarStyle: UIButton] = [:]

    /// Whether the pager has been positioned on the opening rank.
    private var hasPositionedPager = false

    // MARK: - Palette

    /// The artwork's own background, so the showcase and the sprites
    /// share one colour world.
    private static let navy = UIColor(red: 0.055, green: 0.082, blue: 0.153, alpha: 1)
    /// The artwork's gold.
    private static let gold = UIColor(red: 0.85, green: 0.68, blue: 0.28, alpha: 1)

    // MARK: - Init

    init(rank: RoadRank, unlockedRanks: Set<RoadRank>, style: AvatarStyle) {
        self.initialRank = rank
        self.unlockedRanks = unlockedRanks
        self.style = style
        self.currentRank = rank
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Build

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        renderCurrentRank()
    }

    private func buildUI() {
        view.backgroundColor = .clear

        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        backdrop.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                             action: #selector(handleClose)))

        card.backgroundColor = Self.navy
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1.5
        card.layer.borderColor = Self.gold.withAlphaComponent(0.55).cgColor
        card.clipsToBounds = true

        // ── Text ────────────────────────────────────────────────
        eyebrowLabel.text = "ROAD TO ESQUIRE"
        eyebrowLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 11)
        eyebrowLabel.textColor = Self.gold
        eyebrowLabel.textAlignment = .center

        rankLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 21)
        rankLabel.textColor = .white
        rankLabel.textAlignment = .center
        rankLabel.adjustsFontSizeToFitWidth = true
        rankLabel.minimumScaleFactor = 0.7

        statusPill.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 11)
        statusPill.textAlignment = .center
        statusPill.textColor = Self.navy
        statusPill.layer.cornerRadius = 9
        statusPill.clipsToBounds = true

        // ── The pager ───────────────────────────────────────────
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.delegate = self

        for rank in RoadRank.allCases {
            let imageView = UIImageView()
            imageView.contentMode = .scaleAspectFit
            imageView.image = rank.image(style: style)
            pager.addSubview(imageView)
            pageImages.append(imageView)
        }

        configureChevron(prevButton, symbol: "chevron.left")
        configureChevron(nextButton, symbol: "chevron.right")
        prevButton.addTarget(self, action: #selector(handlePrev), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        dotsRow.axis = .horizontal
        dotsRow.spacing = 6
        dotsRow.alignment = .center
        dotsRow.distribution = .equalSpacing
        for _ in RoadRank.allCases {
            let dot = UIView()
            dot.layer.cornerRadius = 3
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.22)
            dot.snp.makeConstraints { make in
                make.width.height.equalTo(6)
            }
            dotsRow.addArrangedSubview(dot)
            dotViews.append(dot)
        }

        // ── The gear this rank unlocks ─────────────────────────
        gearStack.axis = .vertical
        gearStack.spacing = 2
        gearStack.alignment = .fill

        // ── Buttons ────────────────────────────────────────────
        styleButton.setTitle("Switch Avatar Style", for: .normal)
        styleButton.titleLabel?.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 14)
        styleButton.setTitleColor(Self.gold, for: .normal)
        styleButton.layer.borderWidth = 1.5
        styleButton.layer.borderColor = Self.gold.withAlphaComponent(0.6).cgColor
        styleButton.layer.cornerRadius = 12
        styleButton.addTarget(self, action: #selector(handleToggleStyleRow), for: .touchUpInside)

        styleRow.axis = .horizontal
        styleRow.spacing = 8
        styleRow.distribution = .fillEqually
        styleRow.isHidden = true
        for avatarStyle in AvatarStyle.allCases {
            let button = UIButton(type: .system)
            button.setTitle(avatarStyle.displayName, for: .normal)
            button.titleLabel?.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 13)
            button.setTitleColor(.white, for: .normal)
            button.backgroundColor = UIColor.white.withAlphaComponent(0.10)
            button.layer.cornerRadius = 10
            button.addAction(UIAction { [weak self] _ in
                self?.handleStyleSelected(avatarStyle)
            }, for: .touchUpInside)
            styleRow.addArrangedSubview(button)
            styleButtons[avatarStyle] = button
        }

        closeButton.setTitle("Done", for: .normal)
        closeButton.titleLabel?.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 15)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.backgroundColor = Self.gold
        closeButton.layer.cornerRadius = 12
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        // ── Assembly ────────────────────────────────────────────
        contentStack.axis = .vertical
        contentStack.spacing = 10
        contentStack.alignment = .fill
        contentStack.addArrangedSubview(eyebrowLabel)
        contentStack.addArrangedSubview(rankLabel)
        contentStack.addArrangedSubview(statusRow)
        contentStack.addArrangedSubview(pager)
        contentStack.addArrangedSubview(dotsRow)
        contentStack.addArrangedSubview(gearStack)
        contentStack.addArrangedSubview(styleButton)
        contentStack.addArrangedSubview(styleRow)
        contentStack.addArrangedSubview(closeButton)

        scrollView.showsVerticalScrollIndicator = false
        scrollView.addSubview(contentStack)

        view.addSubview(backdrop)
        view.addSubview(card)
        card.addSubview(scrollView)
        scrollView.addSubview(contentStack)

        backdrop.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        card.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.equalTo(min(380, UIScreen.main.bounds.width - 28))
            // The card needs a DEFINITE height: a `lessThanOrEqualTo`
            // on its own is ambiguous, and the scroll view inside
            // cannot push the card taller, so the card collapsed to
            // zero height and only the dimming backdrop was visible.
            // The content is taller than this on a small phone, which
            // is what the scroll view is for.
            make.height.equalTo(min(620, UIScreen.main.bounds.height - 32))
        }

        scrollView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        contentStack.snp.makeConstraints { make in
            make.edges.equalTo(scrollView.contentLayoutGuide)
            make.width.equalTo(scrollView.frameLayoutGuide)
        }

        statusRow.addSubview(statusPill)
        statusPill.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.height.equalTo(22)
            make.width.greaterThanOrEqualTo(96)
        }
        statusRow.snp.makeConstraints { make in
            make.height.equalTo(22)
        }

        pager.snp.makeConstraints { make in
            make.height.equalTo(320)
        }

        dotsRow.snp.makeConstraints { make in
            make.height.equalTo(8)
        }

        styleButton.snp.makeConstraints { make in
            make.height.equalTo(42)
        }

        styleRow.snp.makeConstraints { make in
            make.height.equalTo(38)
        }

        closeButton.snp.makeConstraints { make in
            make.height.equalTo(46)
        }

        // The chevrons float over the pager's edges.
        card.addSubview(prevButton)
        card.addSubview(nextButton)
        prevButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4)
            make.centerY.equalTo(pager)
            make.width.height.equalTo(44)
        }
        nextButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-4)
            make.centerY.equalTo(pager)
            make.width.height.equalTo(44)
        }
    }

    private func configureChevron(_ button: UIButton, symbol: String) {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        button.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
        button.tintColor = Self.gold
        button.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        button.layer.cornerRadius = 22
    }

    // MARK: - Layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // The pager's pages are as wide as the pager itself.
        let pageWidth = pager.bounds.width
        guard pageWidth > 0 else { return }
        for (index, imageView) in pageImages.enumerated() {
            imageView.frame = CGRect(x: CGFloat(index) * pageWidth,
                                     y: 0,
                                     width: pageWidth,
                                     height: pager.bounds.height)
        }
        pager.contentSize = CGSize(width: pageWidth * CGFloat(pageImages.count),
                                    height: pager.bounds.height)

        // Open on the rank the student tapped.
        if !hasPositionedPager {
            hasPositionedPager = true
            let index = RoadRank.allCases.firstIndex(of: currentRank) ?? 0
            pager.setContentOffset(CGPoint(x: pageWidth * CGFloat(index), y: 0), animated: false)
        }
    }

    // MARK: - Rendering

    /// Re-render everything that depends on the current rank.
    private func renderCurrentRank() {
        rankLabel.text = "\(currentRank.ordinal) · \(currentRank.title)"

        let unlocked = isUnlocked(currentRank)
        statusPill.text = unlocked ? "  UNLOCKED  " : "  LOCKED  "
        statusPill.backgroundColor = unlocked
            ? Self.gold
            : UIColor.white.withAlphaComponent(0.22)
        statusPill.textColor = unlocked ? Self.navy : UIColor.white.withAlphaComponent(0.75)

        buildGearRows(for: currentRank)

        for (index, dot) in dotViews.enumerated() {
            let isCurrent = RoadRank.allCases[index] == currentRank
            dot.backgroundColor = isCurrent
                ? Self.gold
                : UIColor.white.withAlphaComponent(0.22)
            dot.snp.updateConstraints { make in
                make.width.height.equalTo(isCurrent ? 9 : 6)
            }
        }

        prevButton.isEnabled = RoadRank.allCases.firstIndex(of: currentRank) != 0
        nextButton.isEnabled = RoadRank.allCases.firstIndex(of: currentRank) != RoadRank.allCases.count - 1
        prevButton.alpha = prevButton.isEnabled ? 1.0 : 0.28
        nextButton.alpha = nextButton.isEnabled ? 1.0 : 0.28

        for (avatarStyle, button) in styleButtons {
            let selected = avatarStyle == style
            button.backgroundColor = selected
                ? Self.gold.withAlphaComponent(0.28)
                : UIColor.white.withAlphaComponent(0.10)
            button.setTitleColor(selected ? Self.gold : .white, for: .normal)
        }
    }

    /// The gear this rank unlocks, one row each.
    private func buildGearRows(for rank: RoadRank) {
        gearStack.arrangedSubviews.forEach {
            gearStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for item in rank.gear {
            let row = UIView()
            let diamond = UIView()
            diamond.backgroundColor = Self.gold
            diamond.layer.cornerRadius = 3
            diamond.transform = CGAffineTransform(rotationAngle: .pi / 4)

            let label = UILabel()
            label.text = item
            label.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 13)
            label.textColor = UIColor.white.withAlphaComponent(0.88)
            label.numberOfLines = 0

            row.addSubview(diamond)
            row.addSubview(label)

            diamond.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(2)
                make.centerY.equalTo(label.snp.centerY)
                make.width.height.equalTo(6)
            }
            label.snp.makeConstraints { make in
                make.leading.equalTo(diamond.snp.trailing).offset(10)
                make.trailing.equalToSuperview()
                make.top.equalToSuperview().offset(4)
                make.bottom.equalToSuperview().offset(-4)
            }

            gearStack.addArrangedSubview(row)
        }
    }

    /// Whether the student has earned this rank.
    ///
    /// A rank is unlocked when its zone is FINISHED, and also while
    /// the student is WORKING IN it — so at 1/56 Level 1 is unlocked
    /// and Levels 2...7 are locked.
    ///
    /// This comes from the student's progress, NOT from the rank the
    /// showcase was opened on: deriving it from the tapped rank made
    /// every rank below a locked badge read as UNLOCKED.
    private func isUnlocked(_ rank: RoadRank) -> Bool {
        unlockedRanks.contains(rank)
    }

    // MARK: - Actions

    @objc private func handlePrev() {
        move(by: -1)
    }

    @objc private func handleNext() {
        move(by: 1)
    }

    private func move(by delta: Int) {
        let all = RoadRank.allCases
        guard let index = all.firstIndex(of: currentRank) else { return }
        let next = index + delta
        guard next >= 0, next < all.count else { return }
        currentRank = all[next]
        pager.setContentOffset(CGPoint(x: pager.bounds.width * CGFloat(next), y: 0),
                               animated: true)
        renderCurrentRank()
    }

    @objc private func handleToggleStyleRow() {
        styleRow.isHidden = !styleRow.isHidden
    }

    private func handleStyleSelected(_ avatarStyle: AvatarStyle) {
        style = avatarStyle
        Storage.avatarStyle = avatarStyle
        NotificationCenter.default.post(name: .RoadToEsquireAvatarStyleChanged, object: nil)
        onStyleChanged?(avatarStyle)
        // Every page shows the same character in the new style.
        for (index, imageView) in pageImages.enumerated() {
            imageView.image = RoadRank.allCases[index].image(style: avatarStyle)
        }
        renderCurrentRank()
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }
}

// MARK: - Paging

extension RoadCharacterShowcaseViewController: UIScrollViewDelegate {

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // The showcase's VERTICAL scroller owns the scroll gesture; the
        // horizontal pager is a nested scroller, so only react when the
        // horizontal one actually moved.
        guard scrollView === pager, pager.bounds.width > 0 else { return }
        let index = Int((pager.contentOffset.x / pager.bounds.width).rounded())
        let all = RoadRank.allCases
        guard index >= 0, index < all.count else { return }
        guard all[index] != currentRank else { return }
        currentRank = all[index]
        renderCurrentRank()
    }
}
