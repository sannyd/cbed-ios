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

    /// Every MILESTONE the student has unlocked.
    ///
    /// This is a LIST, not a single boolean for the milestone the
    /// showcase opened on.  The old code derived "unlocked" from the
    /// rank the student TAPPED (`rank <= tappedRank`), which meant
    /// that opening a LOCKED Rank 6 badge made every lower rank read
    /// UNLOCKED even for a student at 1/56 who had earned none of
    /// them.  The truth comes from the student's progress, so it is
    /// passed in.
    ///
    /// It is the MILESTONES and not the ranks that matter, because on
    /// the Baby Bar several milestones share the same rank.
    private let unlockedMilestones: [RoadMilestone]

    /// The student's avatar style.
    private var style: AvatarStyle

    /// The rank currently on screen.
    ///
    /// The ARTWORK rank of the current milestone.  The milestone's
    /// own TITLE is what the header shows -- on the Baby Bar the two
    /// differ, because several milestones share the Rank 1 or Rank 2
    /// sprite.
    private var currentRank: RoadRank

    /// The milestone currently on screen.
    private var currentMilestone: RoadMilestone

    /// Every milestone on the student's track, in order.
    private var milestones: [RoadMilestone] { track.milestones }

    /// Which bar the student is sitting.
    ///
    /// The gear bullets name the track's own milestone counts — 16 MBE
    /// sections for the standard track, 6 for the Baby Bar, 2 levels
    /// for the NextGen UBE — so the showcase has to know the track.
    private let track: RoadTrack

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
    /// The rank indicator: seven small pill SEGMENTS.
    ///
    /// V261215 — this replaced a `UIPageControl`.  The page control
    /// stretched its dots across the full card width and read as a
    /// progress bar for the whole feature, which collided with the
    /// gear list's left margin and competed with the status pill.
    /// The segments are compact and centred, and they sit directly
    /// under the character sprite so they can never reach the gear.
    private let rankIndicator = UIStackView()
    private let rankIndicatorRow = UIView()
    private let gearStack = UIStackView()
    /// A subtle inset container that makes the gear read as a LIST
    /// rather than as more rank chrome.
    private let gearContainer = UIView()
    private let styleButton = UIButton(type: .system)
    private let styleRow = UIStackView()
    private let closeButton = UIButton(type: .system)
    /// V261216 — the "Share Milestone" button.
    private let shareButton = UIButton(type: .system)

    /// V261216 — called when a Free student taps a LOCKED rank card.
    ///
    /// The showcase is presented OVER the map, so it cannot push the
    /// paywall itself.  It asks the map to do it, and the map dismisses
    /// this modal and pushes the paywall.
    var onPaywallRequested: (() -> Void)?

    /// V261216 — how many sections the student has cleared.
    ///
    /// It is the count the map already knows, passed in rather than
    /// re-fetched, so the share card can state it.
    private let completedCount: Int

    /// One sprite per rank, in rank order.
    private var pageImages: [UIImageView] = []

    /// The seven rank-indicator segments.
    private var rankSegments: [UIView] = []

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

    init(rank: RoadRank,
         unlockedRanks: Set<RoadRank>,
         style: AvatarStyle,
         track: RoadTrack = .standardBar,
         milestone: RoadMilestone? = nil,
         unlockedMilestones: [RoadMilestone]? = nil,
         completedCount: Int = 0) {
        self.initialRank = rank
        self.unlockedMilestones = unlockedMilestones
            ?? track.milestones.filter { unlockedRanks.contains($0.rank) }
        self.style = style
        self.track = track
        self.completedCount = completedCount
        // The milestone the showcase opens on: the one whose ARTWORK
        // is `rank` and which is on the student's track.  On the
        // Baby Bar several milestones share a rank, so the caller
        // passes the exact one it meant.
        let resolved = milestone
            ?? track.milestones.first { $0.rank == rank }
            ?? track.milestones[0]
        self.currentMilestone = resolved
        self.currentRank = resolved.rank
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
        eyebrowLabel.text = track.featureTitleUppercased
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

        // One page per MILESTONE.  The Standard Bar and the NextGen
        // UBE have 7 (one per rank); the Baby Bar has 4.
        for milestone in milestones {
            let imageView = UIImageView()
            imageView.contentMode = .scaleAspectFit
            imageView.image = milestone.rank.image(style: style)
            // V261216 — the character IS the rank card, and tapping it
            // is what a Free student does when the rank is locked.
            // The tap is on the image, so it does not fight the
            // pager's own horizontal swipe.
            imageView.isUserInteractionEnabled = true
            imageView.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                                   action: #selector(handleRankCardTapped)))
            pager.addSubview(imageView)
            pageImages.append(imageView)
        }

        configureChevron(prevButton, symbol: "chevron.left")
        configureChevron(nextButton, symbol: "chevron.right")
        prevButton.addTarget(self, action: #selector(handlePrev), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        // ── The rank indicator ─────────────────────────────────
        // Seven short pill segments: the current rank is gold, the
        // rest are slate.  They are FIXED width so the row's total
        // width never depends on the card's width, which is what
        // made the old page control stretch.
        rankIndicator.axis = .horizontal
        rankIndicator.spacing = 4
        rankIndicator.alignment = .center
        rankIndicator.distribution = .fillEqually
        for _ in milestones {
            let segment = UIView()
            segment.layer.cornerRadius = 2
            segment.backgroundColor = UIColor.white.withAlphaComponent(0.22)
            segment.snp.makeConstraints { make in
                make.width.equalTo(16)
                make.height.equalTo(4)
            }
            rankIndicator.addArrangedSubview(segment)
            rankSegments.append(segment)
        }

        // ── The gear this rank unlocks ─────────────────────────
        gearStack.axis = .vertical
        gearStack.spacing = 2
        gearStack.alignment = .fill

        // A subtle inset panel so the gear reads as a LIST of unlocks
        // and not as more rank chrome.
        gearContainer.backgroundColor = UIColor.white.withAlphaComponent(0.055)
        gearContainer.layer.cornerRadius = 12
        gearContainer.layer.cornerCurve = .continuous
        gearContainer.clipsToBounds = true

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
        // V261216 -- the Managing Partner is only offered once the
        // student has earned it.  `allCases` excludes it, so this is
        // the only place the locked style can appear.
        for avatarStyle in AvatarStyle.availableStyles(isUnlocked: ReferralRewards.hasManagingPartnerUnlocked) {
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

        // V261216 — "Share Milestone".
        //
        // It shares the MILESTONE the student is looking at, which is
        // the rank card's own subject, not the rank they have earned.
        shareButton.setTitle("Share Milestone", for: .normal)
        shareButton.titleLabel?.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 14)
        shareButton.setTitleColor(Self.gold, for: .normal)
        shareButton.layer.borderWidth = 1.5
        shareButton.layer.borderColor = Self.gold.withAlphaComponent(0.6).cgColor
        shareButton.layer.cornerRadius = 12
        shareButton.addTarget(self, action: #selector(handleShareMilestone), for: .touchUpInside)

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
        contentStack.addArrangedSubview(rankIndicatorRow)
        contentStack.addArrangedSubview(gearContainer)
        contentStack.addArrangedSubview(styleButton)
        contentStack.addArrangedSubview(styleRow)
        contentStack.addArrangedSubview(shareButton)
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

        // The indicator row is a wrapper so the segments can be
        // CENTRED: the content stack is FILL-aligned, so an arranged
        // subview would otherwise span the full card width.
        rankIndicatorRow.addSubview(rankIndicator)
        rankIndicator.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.height.equalTo(4)
        }
        rankIndicatorRow.snp.makeConstraints { make in
            make.height.equalTo(4)
        }

        gearContainer.addSubview(gearStack)
        gearStack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12))
        }

        styleButton.snp.makeConstraints { make in
            make.height.equalTo(42)
        }

        styleRow.snp.makeConstraints { make in
            make.height.equalTo(38)
        }

        shareButton.snp.makeConstraints { make in
            make.height.equalTo(42)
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

        // Open on the milestone the student tapped.
        if !hasPositionedPager {
            hasPositionedPager = true
            let index = milestones.firstIndex(of: currentMilestone) ?? 0
            pager.setContentOffset(CGPoint(x: pageWidth * CGFloat(index), y: 0), animated: false)
        }
    }

    // MARK: - Rendering

    /// Re-render everything that depends on the current rank.
    private func renderCurrentRank() {
        rankLabel.text = "\(currentMilestone.ordinal) · \(currentMilestone.title)"

        let unlocked = isUnlocked(currentMilestone)
        statusPill.text = unlocked ? "  UNLOCKED  " : "  LOCKED  "
        statusPill.backgroundColor = unlocked
            ? Self.gold
            : UIColor.white.withAlphaComponent(0.22)
        statusPill.textColor = unlocked ? Self.navy : UIColor.white.withAlphaComponent(0.75)

        buildGearRows(for: currentMilestone)

        // The current milestone's segment is gold and slightly
        // taller; the rest are slate.  The segments keep their FIXED
        // width so the row never changes size as the student pages
        // through.
        for (index, segment) in rankSegments.enumerated() {
            let isCurrent = milestones[index] == currentMilestone
            segment.backgroundColor = isCurrent
                ? Self.gold
                : UIColor.white.withAlphaComponent(0.22)
            segment.snp.updateConstraints { make in
                make.height.equalTo(isCurrent ? 6 : 4)
            }
        }

        prevButton.isEnabled = milestones.firstIndex(of: currentMilestone) != 0
        nextButton.isEnabled = milestones.firstIndex(of: currentMilestone) != milestones.count - 1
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

    /// The gear this milestone unlocks, one row each.
    private func buildGearRows(for milestone: RoadMilestone) {
        gearStack.arrangedSubviews.forEach {
            gearStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for item in milestone.gear {
            let row = UIView()

            // A four-pointed glyph, DRAWN rather than shipped as an
            // asset: it stays crisp at any size and needs no extra
            // file in the bundle.  It is visually distinct from the
            // rank indicator's plain bars, so the two never read as
            // the same kind of marker.
            let glyph = RoadGearGlyphView()

            let label = UILabel()
            label.text = item
            label.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 13)
            label.textColor = UIColor.white.withAlphaComponent(0.88)
            label.numberOfLines = 0

            row.addSubview(glyph)
            row.addSubview(label)

            glyph.snp.makeConstraints { make in
                make.leading.equalToSuperview()
                make.centerY.equalTo(label.snp.centerY)
                make.width.height.equalTo(13)
            }
            label.snp.makeConstraints { make in
                make.leading.equalTo(glyph.snp.trailing).offset(10)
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
    private func isUnlocked(_ milestone: RoadMilestone) -> Bool {
        // The milestone's unlocked state comes from the student's
        // PROGRESS.  The caller passes the live set.
        unlockedMilestones.contains(milestone)
    }

    // MARK: - Actions

    @objc private func handlePrev() {
        move(by: -1)
    }

    @objc private func handleNext() {
        move(by: 1)
    }

    private func move(by delta: Int) {
        let all = milestones
        guard let index = all.firstIndex(of: currentMilestone) else { return }
        let next = index + delta
        guard next >= 0, next < all.count else { return }
        currentMilestone = all[next]
        currentRank = all[next].rank
        pager.setContentOffset(CGPoint(x: pager.bounds.width * CGFloat(next), y: 0),
                               animated: true)
        renderCurrentRank()
    }

    // MARK: - Sharing

    /// V261216 — share the milestone the student is looking at.
    ///
    /// It is the same rank-flex card the map's Share button uses, so
    /// the artwork, the link preview and the copy are identical --
    /// the student sees the same card whether they shared from the
    /// map or from inside a rank.
    @objc private func handleShareMilestone() {
        let card = makeRankFlexCard()
        // V261216 -- the share link carries the student's own referral
        // code, so the friend who taps it is attributed to them.
        let ac = ViralShare.makeFlexActivityViewController(card: card,
                                                           rankTitle: currentMilestone.title,
                                                           featureTitle: track.featureTitle,
                                                           completedCount: completedCountText(),
                                                           referralCode: Storage.profileInfo?.referralCode)
        if presentedViewController is UIActivityViewController { return }
        present(ac, animated: true)
    }

    /// The rank-flex card for the milestone on screen.
    private func makeRankFlexCard() -> UIImage {
        let content = ViralShareCard.FlexContent(avatar: currentMilestone.rank.image(style: style),
                                                 rankTitle: currentMilestone.title,
                                                 featureTitle: track.featureTitle,
                                                 completedCount: completedCountText())
        return ViralShareCard.renderFlex(content)
    }

    /// "24 sections complete" -- the unit depends on the track.
    private func completedCountText() -> String {
        let unit = track == .nextGenUBE ? "level" : "section"
        return "\(completedCount) \(unit)\(completedCount == 1 ? "" : "s") complete"
    }

    // MARK: - Paywall

    /// V261216 — the student tapped the character on the rank card.
    ///
    /// For a PAID student this is a no-op: the showcase is already
    /// open and already shows the LOCKED state for that rank, and
    /// their existing behaviour is untouched.
    ///
    /// For a FREE student the locked rank is a dead end, so it goes to
    /// the paywall instead.  The paywall is pushed by the MAP (this
    /// screen is presented over it), so the request is handed back to
    /// the map.
    @objc private func handleRankCardTapped() {
        guard !isUnlocked(currentMilestone) else { return }
        guard isFreeUser else { return }
        requestPaywallForLockedRank()
    }

    /// Whether the student is on a Free plan.
    ///
    /// It follows the SAME rule the Home screen's promo strip uses:
    /// a signed-in student is Free when their profile's plan is
    /// `.free`, and a guest is Free when they have no membership.
    private var isFreeUser: Bool {
        if IsEnableLogin {
            guard let plan = Storage.profileInfo?.memberPlan else { return true }
            return plan == .free
        }
        return CurrentMembershipType == nil
    }

    /// V261216 — a Free student tapped a LOCKED rank card.
    ///
    /// The card they tapped is the milestone on screen.  The paywall
    /// is pushed by the MAP (this screen is presented over it), so the
    /// request is handed back to it.
    private func requestPaywallForLockedRank() {
        onPaywallRequested?()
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
            imageView.image = milestones[index].rank.image(style: avatarStyle)
        }
        renderCurrentRank()
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }
}

// MARK: - Gear glyph

/// A small four-pointed star, DRAWN with Core Graphics.
///
/// The gear list used a small rotated gold square.  A four-pointed
/// star reads as an "unlock" marker instead of a rank indicator, and
/// drawing it keeps the bundle free of another asset file.
final class RoadGearGlyphView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        let inset = rect.insetBy(dx: 1, dy: 1)
        let cx = inset.midX
        let cy = inset.midY
        let r = min(inset.width, inset.height) / 2

        // A four-pointed star: four quadratic curves, each pulled
        // toward the centre so the points are sharp.
        let path = UIBezierPath()
        let points = [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]
        path.move(to: CGPoint(x: points[0].0, y: points[0].1))
        for index in 0..<points.count {
            let current = CGPoint(x: points[index].0, y: points[index].1)
            let next = CGPoint(x: points[(index + 1) % points.count].0,
                               y: points[(index + 1) % points.count].1)
            path.addQuadCurve(to: next, controlPoint: CGPoint(x: cx, y: cy))
        }
        path.close()

        UIColor(red: 0.85, green: 0.68, blue: 0.28, alpha: 1).setFill()
        path.fill()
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
        let all = milestones
        guard index >= 0, index < all.count else { return }
        guard all[index] != currentMilestone else { return }
        currentMilestone = all[index]
        currentRank = all[index].rank
        renderCurrentRank()
    }
}
