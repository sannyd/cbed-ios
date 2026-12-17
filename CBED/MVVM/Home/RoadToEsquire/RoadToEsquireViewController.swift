//
//  RoadToEsquireViewController.swift
//  CBED
//
//  V261215 — the "Road to Esquire" map.
//
//  A vertical winding path of 56 stepping-stones, grouped into 7
//  zones of 8. Each stone shows the section it represents; the
//  student's CURRENT stone carries a pulsing avatar they can tap to
//  launch that section's drill.
//
//  Finishing the 8th stone of a zone earns the next rank, and the
//  fanfare + confetti fire the next time this screen appears.
//

import UIKit
import RxSwift
import RxCocoa
import SnapKit

// MARK: - View controller

final class RoadToEsquireViewController: UIViewController {

    // MARK: - Outlets / properties

    var viewModel: RoadToEsquireViewModel!

    private var disposeBag = DisposeBag()

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let stack = UIStackView()
    private let headerView = RoadToEsquireHeaderView()
    private let picker = RoadToEsquireAvatarPicker()

    /// The winding road drawn behind the stepping-stones.
    private let pathView = RoadPathView()

    private var stoneViews: [Int: RoadStoneView] = [:]
    private var pulsingViews: [RoadStoneView] = []

    /// The student's chosen avatar style. The stone and the level
    /// headers resolve their own artwork from it, so a style change
    /// re-renders every sprite at once.
    private var currentStyle: AvatarStyle = Storage.resolvedAvatarStyle

    /// The most recent progress, kept so the level headers can be
    /// re-rendered when the avatar style changes.
    private var latestProgress: RoadProgress?

    // MARK: - Life cycle

    override func viewDidLoad() {
        super.viewDidLoad()

        // The Baby Bar's road is a "Road to 2L / 2E" -- the student
        // passes the FYLSX and moves on to 2L/3L/4L study rather than
        // becoming an attorney.
        title = RoadTrack.current.featureTitle
        view.backgroundColor = UIColor(named: "Background") ?? .systemBackground

        if #available(iOS 13.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }

        buildUI()
        bindViewModel()
        setupShareButton()
    }

    /// V261216 — the "Share" bar button.
    ///
    /// It shares the student's RANK: their avatar, the rank they have
    /// reached and how many sections they have cleared.  That is the
    /// journey card, not the per-drill card -- the drill card belongs
    /// to the Result screen, and the map is about the whole road.
    private func setupShareButton() {
        let share = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"),
                                    style: .plain,
                                    target: self,
                                    action: #selector(handleShareTapped))
        share.accessibilityLabel = "Share"
        navigationItem.rightBarButtonItem = share
    }

    @objc private func handleShareTapped() {
        guard let progress = latestProgress else { return }
        let card = makeRankFlexCard(progress: progress)
        let earned = progress.track.earnedMilestone(completedCount: progress.completedCount)
        // V261216 -- the share link carries the student's own referral
        // code, so the friend who taps it is attributed to them.
        let ac = ViralShare.makeFlexActivityViewController(card: card,
                                                           rankTitle: earned.title,
                                                           featureTitle: progress.track.featureTitle,
                                                           completedCount: completedCountText(progress: progress),
                                                           referralCode: Storage.profileInfo?.referralCode)
        if presentedViewController is UIActivityViewController { return }
        present(ac, animated: true)
    }

    /// The rank-flex card for the student's current progress.
    ///
    /// It names the MILESTONE the student has earned, not the RANK.
    /// On the Baby Bar several milestones share one rank's artwork --
    /// "1L Scholar" and "1L Student" both use the Rank 1 sprite -- so
    /// the rank's own title would name the wrong milestone.
    private func makeRankFlexCard(progress: RoadProgress) -> UIImage {
        let milestone = progress.track.earnedMilestone(completedCount: progress.completedCount)
        let content = ViralShareCard.FlexContent(avatar: milestone.rank.image(style: currentStyle),
                                                 rankTitle: milestone.title,
                                                 featureTitle: progress.track.featureTitle,
                                                 completedCount: completedCountText(progress: progress))
        return ViralShareCard.renderFlex(content)
    }

    /// "24 sections complete" -- the unit depends on the track.
    private func completedCountText(progress: RoadProgress) -> String {
        let unit = progress.track == .nextGenUBE ? "level" : "section"
        let count = progress.completedCount
        return "\(count) \(unit)\(count == 1 ? "" : "s") complete"
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // V261215 — show via the navigation controller's API.
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        firePendingZoneCelebrationIfNeeded()
        // The road's geometry depends on the stones' real on-screen
        // positions, which are not known until the view has been laid
        // out.  Re-apply them once the screen is on.
        if let progress = latestProgress {
            applyRoadLayout(progress: progress)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The first render happens inside `viewDidLoad`, before the
        // scroll view has been laid out — the stack's width is still
        // zero there, so the wave amplitude and every stone position
        // were wrong. Re-apply the layout once the geometry is real.
        guard !isApplyingRoadLayout, let progress = latestProgress else { return }
        applyRoadLayout(progress: progress)

        // The scroll view lays out its CONTENT lazily, so the stack can
        // still change width after this callback returns. Do one more
        // pass on the next runloop turn, when the content has settled.
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let p = self.latestProgress,
                  !self.isApplyingRoadLayout else { return }
            self.applyRoadLayout(progress: p)
        }
    }

    // MARK: - Build UI

    private func buildUI() {
        stack.axis = .vertical
        stack.spacing = 0
        stack.alignment = .fill

        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 40, right: 0)

        view.addSubview(headerView)
        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        // The road is drawn FIRST so it sits BEHIND the stones.
        contentView.addSubview(pathView)
        contentView.addSubview(stack)
        view.addSubview(picker)
        picker.isHidden = true

        headerView.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top)
            make.leading.trailing.equalToSuperview()
        }

        scrollView.snp.makeConstraints { make in
            make.top.equalTo(headerView.snp.bottom)
            make.leading.trailing.bottom.equalToSuperview()
        }

        contentView.snp.makeConstraints { make in
            make.edges.equalTo(scrollView.contentLayoutGuide)
            make.width.equalTo(scrollView.frameLayoutGuide)
        }

        stack.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(8)
            make.leading.trailing.equalToSuperview().inset(20)
            make.bottom.equalToSuperview().offset(-24)
        }

        // The path fills the whole content area, so the road runs from
        // the first stone to the last.
        pathView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        picker.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    // MARK: - Bind

    private func bindViewModel() {
        let viewWillAppear = rx
            .sentMessage(#selector(UIViewController.viewWillAppear))
            .mapToVoid()

        let stoneTapped = Observable<RoadStone>.create { observer in
            let subscription = NotificationCenter.default.rx
                .notification(.RoadToEsquireStoneTapped)
                .compactMap { $0.object as? RoadStone }
                .subscribe(observer)
            return Disposables.create { subscription.dispose() }
        }

        let input = RoadToEsquireViewModel.Input(firstLoadTrigger: Observable.just(()),
                                                 viewWillAppear: viewWillAppear,
                                                 stoneTapped: stoneTapped,
                                                 avatarStyleTapped: Observable.just(()))

        let output = viewModel.transform(input, disposeBag: disposeBag)

        output
            .progress
            .drive(onNext: { [weak self] progress in
                self?.render(progress: progress)
            })
            .disposed(by: disposeBag)

        output
            .avatarStyle
            .drive(onNext: { [weak self] style in
                self?.refreshAvatars(style: style)
            })
            .disposed(by: disposeBag)

        output
            .needsAvatarPicker
            .drive(onNext: { [weak self] needs in
                guard needs else { return }
                self?.presentAvatarPicker(firstVisit: true)
            })
            .disposed(by: disposeBag)
    }

    // MARK: - Render

    private func render(progress: RoadProgress) {
        latestProgress = progress
        // The stone list is rebuilt only when the SET of stones changed
        // (first load, or the bank itself changed). Otherwise the
        // existing views are updated in place, so a progress refresh
        // does not tear down and rebuild 56 views.
        if stoneViews.count != progress.stones.count {
            rebuildStones(progress: progress)
            return
        }

        updateStones(progress: progress)
    }

    /// Update the existing stone views in place.
    private func updateStones(progress: RoadProgress) {
        for stone in progress.stones {
            guard let stoneView = stoneViews[stone.order] else { continue }
            stoneView.configure(stone: stone, style: currentStyle)
        }
        headerView.configure(progress: progress, style: currentStyle)
        applyRoadLayout(progress: progress)
    }

    private func rebuildStones(progress: RoadProgress) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        stoneViews.removeAll()
        pulsingViews.removeAll()

        let style = currentStyle

        for zone in progress.zones {
            let zoneHeader = RoadToEsquireZoneHeaderView()
            zoneHeader.onPreviewTapped = { [weak self] in
                guard let self else { return }
                // V261216 — a Free student who taps a LOCKED level's
                // rank badge goes to the paywall instead of the
                // showcase.  The showcase is a "what you are working
                // toward" screen, and a Free student has nothing to
                // work toward until they buy a plan.
                //
                // A PAID student keeps the existing behaviour: the
                // showcase opens, and it shows the LOCKED state for
                // the levels they have not reached yet.
                if self.isFreeUser, !progress.isZoneUnlocked(zone) {
                    self.presentPaywall()
                    return
                }
                self.presentShowcase(for: zone.milestone,
                                     unlockedRanks: progress.unlockedRanks,
                                     track: progress.track)
            }
            // A level's rank is unlocked once its zone is complete, and
            // also while the student is WORKING IN it — so Level 1 is
            // unlocked at 1/56 and Levels 2...7 stay locked.
            let isUnlocked = progress.isZoneUnlocked(zone)
            zoneHeader.configure(zone: zone,
                                 completedCount: zone.stones.filter { $0.isCompleted }.count,
                                 stonesPerZone: progress.stonesPerZone,
                                 style: style,
                                 isUnlocked: isUnlocked)
            stack.addArrangedSubview(zoneHeader)

            for stone in zone.stones {
                let stoneView = RoadStoneView()
                stoneView.configure(stone: stone, style: style)
                stoneView.onAvatarTapped = { [weak self] in
                    self?.presentShowcase(for: stone.milestone ?? zone.milestone,
                                          unlockedRanks: progress.unlockedRanks,
                                          track: progress.track)
                }
                stoneViews[stone.order] = stoneView
                if stone.isActive {
                    pulsingViews.append(stoneView)
                }
                stack.addArrangedSubview(stoneView)
            }
        }

        // The header must be configured on the FIRST render too. It
        // used to be configured only by `updateStones`, which runs
        // after a rebuild — so on the first load the earned rank, the
        // "8/56" count and the progress bar were never set.
        headerView.configure(progress: progress, style: style)

        startPulsing()
        applyRoadLayout(progress: progress)
    }

    /// Lay the stones out along the road's curve and hand the path view
    /// everything it needs to draw the road itself.
    ///
    /// This runs AFTER the stack has been laid out, because the path
    /// view needs each stone's real on-screen position.
    /// Guards against infinite recursion: `applyRoadLayout` calls
    /// `layoutIfNeeded`, which can trigger `viewDidLayoutSubviews`,
    /// which calls `applyRoadLayout` again.
    private var isApplyingRoadLayout = false

    private func applyRoadLayout(progress: RoadProgress) {
        guard !isApplyingRoadLayout else { return }
        isApplyingRoadLayout = true
        defer { isApplyingRoadLayout = false }

        view.layoutIfNeeded()

        // The stones swing left and right along a sine wave, so the
        // road visibly winds instead of running straight down. The
        // offset is relative to the stone's lane centre, so the wave
        // stays inside the lane on BOTH sides and no stone can be
        // pushed off the edge of the screen.
        // The scroll view lays out its content lazily, so the stack
        // (and the path view) may still have their pre-layout geometry
        // here. Force the content view to settle FIRST, or every
        // stone position and every recorded road centre is wrong.
        view.layoutIfNeeded()
        scrollView.layoutIfNeeded()
        contentView.layoutIfNeeded()

        let laneWidth = stack.bounds.width
        // The stack has no width until the scroll view has been laid
        // out. Applying the wave then would place every stone wrongly
        // and record wrong centres for the road.
        guard laneWidth > 0, pathView.bounds.width > 0 else { return }
        // The wave amplitude is capped by the ROAD COLUMN, not by
        // the screen width: the stone is 40pt wide, so swinging it by
        // more than (column - stone) / 2 pushes its edge out of the
        // column and onto the section title. This is what made stone
        // 3's circle touch "Level 1 - Crim Law".
        let amplitude = min(RoadStoneView.maxLaneOffset,
                            max(18, laneWidth * 0.145))
        print("[RoadToEsquire] wave amplitude: \(amplitude) pt (column \(RoadStoneView.roadColumnWidth))")
        for stone in progress.stones {
            guard let stoneView = stoneViews[stone.order] else { continue }
            // One FULL sine wave per group, so each group of stones
            // traces a complete S. Stone 1 starts dead centre.
            //
            // A group is one LEVEL's worth of stones, but never fewer
            // than 3: on the NextGen track each level is a SINGLE
            // stone, so a group of one would put every stone at the
            // same phase and the road would run dead straight. With a
            // minimum of 3 the road still winds.
            let waveGroup = max(3, progress.stonesPerZone)
            let withinGroup = CGFloat((stone.order - 1) % waveGroup)
            let phase = withinGroup * (2 * .pi / CGFloat(waveGroup))
            stoneView.setLaneOffset(sin(phase) * amplitude)
        }

        view.layoutIfNeeded()
        scrollView.layoutIfNeeded()
        contentView.layoutIfNeeded()

        // The path is drawn THROUGH the stones, so its control points
        // have to be the stones' real positions in the PATH VIEW's own
        // coordinate space. Computing a second, independent wave here
        // (as this used to) put the road on the far side of the screen
        // from the stones it was supposed to connect.
        pathView.setStones(progress.stones,
                           completedThrough: progress.completedCount)
        pathView.stoneCenterProvider = { [weak self] order in
            guard let self,
                  let stoneView = self.stoneViews[order],
                  stoneView.superview != nil else { return nil }
            return stoneView.center(in: self.pathView)
        }
        for stone in progress.stones {
            guard let stoneView = stoneViews[stone.order],
                  stoneView.superview != nil else { continue }
            pathView.registerStoneCenter(stoneView.center(in: pathView),
                                         for: stone.order)
        }
        // The road's own frame does not change when the stack settles,
        // so nothing else would trigger the redraw that picks up the
        // stones' final positions.
        pathView.setNeedsDisplay()
    }

    private func refreshAvatars(style: AvatarStyle) {
        currentStyle = style
        // The active stone shows the rank of the ZONE it is in, so the
        // artwork is looked up per stone — never hardcoded to one rank.
        for stoneView in stoneViews.values {
            stoneView.setAvatarImage(style: style)
        }
        // The level headers show the rank artwork too, so they have to
        // be re-rendered when the style changes.
        refreshZonePreviews(style: style)
    }

    /// Re-render every level header's rank preview badge.
    private func refreshZonePreviews(style: AvatarStyle) {
        guard let progress = latestProgress else { return }
        var index = 0
        for view in stack.arrangedSubviews {
            guard let header = view as? RoadToEsquireZoneHeaderView else { continue }
            let zone = progress.zones[index]
            index += 1
            header.configure(zone: zone,
                             completedCount: zone.stones.filter { $0.isCompleted }.count,
                             stonesPerZone: progress.stonesPerZone,
                             style: style,
                             isUnlocked: progress.isZoneUnlocked(zone))
        }
    }

    // MARK: - Pulsing

    private func startPulsing() {
        guard !pulsingViews.isEmpty else { return }
        for stoneView in pulsingViews {
            stoneView.startPulsing()
        }
    }

    // MARK: - Paywall

    /// Whether the student is on a Free plan.
    ///
    /// It follows the SAME rule the Home screen's promo strip uses:
    /// a signed-in student is Free when their profile's plan is `.free`,
    /// and a guest is Free when they have no membership.  Anything
    /// else is a paid student, whose existing behaviour is untouched.
    private var isFreeUser: Bool {
        if IsEnableLogin {
            guard let plan = Storage.profileInfo?.memberPlan else { return true }
            return plan == .free
        }
        return CurrentMembershipType == nil
    }

    /// Push the self-serve paywall.
    ///
    /// It is the same screen the Home screen's promo strip opens, so
    /// the tiers and the purchase flow are identical.
    private func presentPaywall() {
        // A modal may be up (the showcase, for instance); the paywall
        // is pushed on the navigation stack, so any modal has to go
        // first or the push would land on the wrong screen.
        if let presented = presentedViewController {
            presented.dismiss(animated: false) { [weak self] in
                self?.pushPaywall()
            }
            return
        }
        pushPaywall()
    }

    private func pushPaywall() {
        viewModel.navigator.openPaywall()
    }

    // MARK: - Showcase

    /// Open the character showcase on a rank.
    ///
    /// The showcase is presented OVER the map, so the student never
    /// loses their place on the road.
    private func presentShowcase(for milestone: RoadMilestone,
                              unlockedRanks: Set<RoadRank>,
                              track: RoadTrack) {
        // Prefer the LIVE progress, so the unlocked set is never stale
        // if the student's progress changed since the map was built.
        let live = latestProgress
        let unlocked = live?.unlockedRanks ?? unlockedRanks
        // The LIVE track wins too, so the gear bullets always name the
        // milestones of the road the student is actually on.
        let activeTrack = live?.track ?? track
        let showcase = RoadCharacterShowcaseViewController(rank: milestone.rank,
                                                            unlockedRanks: unlocked,
                                                            style: currentStyle,
                                                            track: activeTrack,
                                                            milestone: milestone,
                                                            unlockedMilestones: live?.unlockedMilestones,
                                                            completedCount: live?.completedCount ?? 0)
        showcase.onStyleChanged = { [weak self] style in
            self?.currentStyle = style
            self?.refreshAvatars(style: style)
            self?.refreshZonePreviews(style: style)
        }
        // V261216 — a Free student who taps a LOCKED rank card goes to
        // the paywall.  The showcase cannot push it (it is presented
        // over this screen), so it asks the map to do it.
        showcase.onPaywallRequested = { [weak self] in
            self?.presentPaywall()
        }
        present(showcase, animated: true)
    }

    // MARK: - Picker

    private func presentAvatarPicker(firstVisit: Bool = false) {
        // V261216 -- the "Managing Partner" style is only offered once
        // the student has earned it by referring someone.
        picker.setManagingPartnerUnlocked(ReferralRewards.hasManagingPartnerUnlocked)
        picker.setSelected(Storage.avatarStyle)
        picker.onCancel = { [weak self] in
            guard let self else { return }
            self.picker.isHidden = true
            if !firstVisit {
                // Nothing to do — the student simply closed it.
            }
        }
        picker.onSelect = { [weak self] _ in
            self?.picker.isHidden = true
        }
        picker.isHidden = false
    }

    // MARK: - Celebration

    /// Fire the zone-completion fanfare.
    ///
    /// The exam records a pending celebration when the student passes
    /// the 8th section of a zone. The unlock lives on the server, so
    /// this screen — where the newly earned rank is visible — is where
    /// the celebration belongs.
    private func firePendingZoneCelebrationIfNeeded() {
        guard let zoneIndex = Storage.pendingRoadZoneCelebration else { return }
        Storage.pendingRoadZoneCelebration = nil

        AudioFeedbackManager.shared.playIfEnabled(.levelUp)
        AudioFeedbackManager.shared.playHaptic(.success)
        burstConfetti(colors: [.systemRed, .systemGreen, .systemBlue,
                               .systemYellow, .systemPurple],
                      intensity: 1.0)

        // The MILESTONE's title, not the rank's: on the Baby Bar the
        // student earns "1L Scholar", "FYLSX Candidate" and
        // "Rising 2L", which are not rank titles.
        let track = latestProgress?.track ?? RoadTrack.current
        let title = track.milestone(forLevel: zoneIndex + 1).title
        presentRankUnlocked(title: title)
    }

    private func presentRankUnlocked(title: String) {
        let alert = UIAlertController(title: "Rank Unlocked",
                                      message: "You are now a \(title)!",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Onward", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - Road path

/// The winding path that connects the stepping-stones.
///
/// The path is drawn in ONE view that sits BEHIND every stone, so the
/// stones stay individually tappable and the path reads as a single
/// continuous road.
///
/// The x-offset of the path at each stone is a smooth sine wave, so
/// the road curves left and right rather than running straight down
/// the screen. The segment BEFORE the student's active stone is
/// glowing gold; the segment after it is muted slate.
final class RoadPathView: UIView {

    /// The path view fills the whole map area, so it MUST be
    /// transparent. A UIView with a nil background color still renders
    /// BLACK if it is opaque, which turned the entire map black.
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
    }

    /// The y position of each stone's centre, in this view's
    /// coordinates. Filled in by the view controller as the stones are
    /// laid out.
    private var stoneCenters: [Int: CGPoint] = [:]

    /// Asks the view controller for a stone's current centre.
    ///
    /// The stone positions are fetched at DRAW time rather than pushed
    /// once, because the scroll view's content geometry is not final
    /// when the stones are first built. A centre captured too early
    /// puts the road somewhere the stones are not.
    var stoneCenterProvider: ((Int) -> CGPoint?)?

    /// The order of the last stone that has been completed.
    private var completedThrough = 0

    private let pathWidth: CGFloat = 7
    /// The travelled part of the road: warm gold, matching the
    /// artwork's gold-on-navy palette.
    private let gold = UIColor(red: 0.85, green: 0.68, blue: 0.28, alpha: 1)
    /// The road ahead: muted slate.
    private let slate = UIColor.systemGray4

    func setStones(_ stones: [RoadStone], completedThrough completed: Int) {
        stoneCenters.removeAll()
        completedThrough = completed
        setNeedsLayout()
        setNeedsDisplay()
    }

    /// How many stones the path knows about. Used by the runtime
    /// harness to confirm the road covers every stone.
    var registeredStoneCount: Int { stoneCenters.count }

    /// The stone centres the road is drawn through, by stone order.
    ///
    /// The road's control points ARE these points, so this is exactly
    /// what the harness needs to confirm the road passes through the
    /// stones rather than beside them.
    var registeredCenters: [Int: CGPoint] { stoneCenters }

    /// Record a stone's centre so the path can be drawn through it.
    func registerStoneCenter(_ center: CGPoint, for order: Int) {
        stoneCenters[order] = center
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refreshStoneCenters()
        setNeedsDisplay()
    }

    /// Re-read every stone's centre from the live view hierarchy.
    private func refreshStoneCenters() {
        guard let provider = stoneCenterProvider else { return }
        for order in stoneCenters.keys.sorted() {
            if let c = provider(order) {
                stoneCenters[order] = c
            }
        }
    }

    override func draw(_ rect: CGRect) {
        // Draw against the stones' CURRENT positions.
        refreshStoneCenters()
        guard stoneCenters.count > 1 else { return }

        // Draw the path as a smooth curve through every stone's
        // centre. A cubic curve per segment gives a continuous
        // winding ribbon rather than a chain of straight lines.
        let orders = stoneCenters.keys.sorted()
        for index in 1..<orders.count {
            let order = orders[index]
            guard let a = stoneCenters[orders[index - 1]],
                  let b = stoneCenters[order] else { continue }

            let ax = a.x
            let bx = b.x

            // The completed segment glows gold; the rest is slate.
            let isDone = order <= completedThrough
            let color = isDone ? gold : slate

            // A soft glow under the completed segments.
            if isDone {
                let glow = color.withAlphaComponent(0.30)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: ax, y: a.y))
                path.addCurve(to: CGPoint(x: bx, y: b.y),
                              controlPoint1: CGPoint(x: ax + (bx - ax) * 0.45, y: a.y),
                              controlPoint2: CGPoint(x: bx - (bx - ax) * 0.45, y: b.y))
                path.lineWidth = pathWidth * 2.4
                path.lineCapStyle = .round
                glow.setStroke()
                path.stroke()
            }

            let path = UIBezierPath()
            path.move(to: CGPoint(x: ax, y: a.y))
            path.addCurve(to: CGPoint(x: bx, y: b.y),
                          controlPoint1: CGPoint(x: ax + (bx - ax) * 0.45, y: a.y),
                          controlPoint2: CGPoint(x: bx - (bx - ax) * 0.45, y: b.y))
            path.lineWidth = pathWidth
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()

            // Small gold "footprint" ticks on the completed segments,
            // so the road reads as travelled.
            if isDone {
                let tick = UIBezierPath()
                let midX = (ax + bx) / 2
                let midY = (a.y + b.y) / 2
                tick.move(to: CGPoint(x: midX - 5, y: midY))
                tick.addLine(to: CGPoint(x: midX + 5, y: midY))
                tick.lineWidth = 2
                tick.lineCapStyle = .round
                color.setStroke()
                tick.stroke()
            }
        }
    }
}

// MARK: - Header

/// The map's header: the avatar, the rank, and the progress bar.
final class RoadToEsquireHeaderView: UIView {

    private let titleLabel = UILabel()
    private let rankLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let countLabel = UILabel()
    private var progressWidthConstraint: Constraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        titleLabel.text = RoadTrack.current.featureTitle
        titleLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 20)
        titleLabel.textColor = .label

        rankLabel.text = ""
        rankLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 13)
        rankLabel.textColor = .secondaryLabel

        countLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 13)
        countLabel.textColor = .secondaryLabel
        countLabel.textAlignment = .right

        progressTrack.backgroundColor = UIColor.systemGray5
        progressTrack.layer.cornerRadius = 4
        progressTrack.clipsToBounds = true

        progressFill.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue

        addSubview(titleLabel)
        addSubview(rankLabel)
        addSubview(countLabel)
        addSubview(progressTrack)
        progressTrack.addSubview(progressFill)

        countLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-20)
            make.centerY.equalTo(titleLabel)
        }

        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20)
            make.trailing.lessThanOrEqualTo(countLabel.snp.leading).offset(-8)
            make.top.equalToSuperview().offset(14)
        }

        rankLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.top.equalTo(titleLabel.snp.bottom).offset(2)
        }

        progressTrack.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.equalToSuperview().offset(-20)
            make.top.equalTo(rankLabel.snp.bottom).offset(10)
            make.height.equalTo(8)
            make.bottom.equalToSuperview().offset(-14)
        }

        progressFill.snp.makeConstraints { make in
            make.leading.top.bottom.equalTo(progressTrack)
            progressWidthConstraint = make.width.equalTo(0).constraint
        }
    }

    func configure(progress: RoadProgress, style: AvatarStyle) {
        // The earned MILESTONE's title.  On the Baby Bar that is
        // "Rising 2L" at 21/21, not "Powerhouse Attorney".
        rankLabel.text = progress.earnedMilestone.title
        countLabel.text = "\(progress.completedCount)/\(progress.totalStones)"
        progressWidthConstraint?.update(offset: 0)
        layoutIfNeeded()
        progressWidthConstraint?.update(offset: progressTrack.bounds.width * progress.progressFraction)
    }

}

// MARK: - Zone header

/// The header for one of the 7 zones.
final class RoadToEsquireZoneHeaderView: UIView {

    /// Called when the student taps the rank preview badge.
    var onPreviewTapped: (() -> Void)?

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let rankBadge = UILabel()
    private let landmarkIcon = RoadLandmarkIconView()
    private let previewBadge = RoadRankPreviewBadgeView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        titleLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 16)
        titleLabel.textColor = .label

        subtitleLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 12)
        subtitleLabel.textColor = .secondaryLabel

        rankBadge.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 11)
        rankBadge.textColor = .white
        rankBadge.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue
        rankBadge.textAlignment = .center
        rankBadge.layer.cornerRadius = 10
        rankBadge.clipsToBounds = true
        // "Powerhouse Attorney" is far longer than the rank names it
        // replaced, so the badge sizes itself to its text instead of
        // using a fixed width that would clip it.
        rankBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
        rankBadge.setContentHuggingPriority(.required, for: .horizontal)

        previewBadge.onTap = { [weak self] in
            self?.onPreviewTapped?()
        }

        addSubview(landmarkIcon)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(rankBadge)
        addSubview(previewBadge)

        // The landmark icon leads the header.
        landmarkIcon.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.equalToSuperview().offset(14)
            make.width.height.equalTo(34)
        }

        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(landmarkIcon.snp.trailing).offset(10)
            make.top.equalToSuperview().offset(18)
        }

        // The rank preview badge shows the rank's own artwork, so the
        // student sees the GEAR they are working toward. It is
        // trailing, and the text badge sits next to it.
        // V261215 — the preview badge is 48x64 so the character's
        // silhouette is actually readable; it is taller than it is
        // wide because the sprite is a 3:4 portrait.
        previewBadge.snp.makeConstraints { make in
            make.trailing.equalToSuperview()
            make.centerY.equalTo(titleLabel)
            make.width.equalTo(48)
            make.height.equalTo(64)
        }

        rankBadge.snp.makeConstraints { make in
            make.trailing.equalTo(previewBadge.snp.leading).offset(-8)
            make.centerY.equalTo(titleLabel)
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(8)
            make.height.equalTo(22)
        }

        subtitleLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.top.equalTo(titleLabel.snp.bottom).offset(2)
            make.bottom.equalToSuperview().offset(-10)
        }
    }

    func configure(zone: RoadZone,
                    completedCount: Int,
                    stonesPerZone: Int,
                    style: AvatarStyle,
                    isUnlocked: Bool) {
        titleLabel.text = "Level \(zone.level)"
        subtitleLabel.text = "\(completedCount) of \(stonesPerZone) complete"
        // The milestone's title, not the rank's: on the Baby Bar the
        // levels carry four distinct titles ("1L Student", "1L
        // Scholar", "FYLSX Candidate", "Rising 2L") that do not map
        // one-to-one onto the ranks.
        rankBadge.text = "  \(zone.milestone.title)  "
        rankBadge.backgroundColor = isUnlocked
            ? (UIColor(named: "Primary Blue") ?? .systemBlue)
            : .systemGray4
        rankBadge.textColor = isUnlocked ? .white : .secondaryLabel
        landmarkIcon.configure(level: zone.level, unlocked: isUnlocked)
        previewBadge.configure(rank: zone.milestone.rank, style: style, unlocked: isUnlocked)
    }
}

// MARK: - Landmark icon

/// The landmark that marks each Level's header.
///
/// The glyphs are DRAWN with Core Graphics rather than shipped as
/// image files: seven small vectors cost nothing in the bundle, stay
/// crisp at any size, and can be tinted to show locked vs unlocked.
final class RoadLandmarkIconView: UIView {

    private var level = 1
    private var unlocked = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
    }

    func configure(level: Int, unlocked: Bool) {
        self.level = level
        self.unlocked = unlocked
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let tint = unlocked
            ? (UIColor(named: "Primary Blue") ?? .systemBlue)
            : .systemGray3

        // A rounded plaque behind the glyph.
        let plaque = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                                  cornerRadius: 9)
        tint.withAlphaComponent(unlocked ? 0.14 : 0.08).setFill()
        plaque.fill()
        tint.setStroke()
        plaque.lineWidth = 1.5
        plaque.stroke()

        let ctx = UIGraphicsGetCurrentContext()
        ctx?.saveGState()
        tint.setStroke()
        ctx?.setLineWidth(2.0)
        ctx?.setLineCap(.round)
        ctx?.setLineJoin(.round)

        // Translate to the centre and scale to a 24x24 design grid.
        let s = min(bounds.width, bounds.height) / 26.0
        ctx?.translateBy(x: bounds.midX, y: bounds.midY)
        ctx?.scaleBy(x: s, y: s)
        ctx?.translateBy(x: -12, y: -12)

        switch level {
        case 1: drawBook(ctx)
        case 2: drawBriefcase(ctx)
        case 3: drawCap(ctx)
        case 4: drawHeadphones(ctx)
        case 5: drawShield(ctx)
        case 6: drawGavel(ctx)
        default: drawScales(ctx)
        }

        ctx?.restoreGState()
    }

    // Each glyph is drawn on a 24x24 grid.
    private func drawBook(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 4, y: 5))
        ctx?.addLine(to: CGPoint(x: 11, y: 5))
        ctx?.addLine(to: CGPoint(x: 11, y: 19))
        ctx?.addLine(to: CGPoint(x: 4, y: 19))
        ctx?.closePath()
        ctx?.move(to: CGPoint(x: 13, y: 5))
        ctx?.addLine(to: CGPoint(x: 20, y: 5))
        ctx?.addLine(to: CGPoint(x: 20, y: 19))
        ctx?.addLine(to: CGPoint(x: 13, y: 19))
        ctx?.closePath()
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 12, y: 5)); ctx?.addLine(to: CGPoint(x: 12, y: 19))
        ctx?.strokePath()
    }

    private func drawBriefcase(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 3, y: 8))
        ctx?.addLine(to: CGPoint(x: 21, y: 8))
        ctx?.addLine(to: CGPoint(x: 21, y: 19))
        ctx?.addLine(to: CGPoint(x: 3, y: 19))
        ctx?.closePath()
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 9, y: 8))
        ctx?.addLine(to: CGPoint(x: 9, y: 5))
        ctx?.addLine(to: CGPoint(x: 15, y: 5))
        ctx?.addLine(to: CGPoint(x: 15, y: 8))
        ctx?.strokePath()
    }

    private func drawCap(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 2, y: 10))
        ctx?.addLine(to: CGPoint(x: 12, y: 5))
        ctx?.addLine(to: CGPoint(x: 22, y: 10))
        ctx?.addLine(to: CGPoint(x: 12, y: 15))
        ctx?.closePath()
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 6, y: 12)); ctx?.addLine(to: CGPoint(x: 6, y: 19))
        ctx?.addCurve(to: CGPoint(x: 18, y: 19), control1: CGPoint(x: 6, y: 22),
                      control2: CGPoint(x: 18, y: 22))
        ctx?.strokePath()
    }

    private func drawHeadphones(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 4, y: 13))
        ctx?.addCurve(to: CGPoint(x: 20, y: 13), control1: CGPoint(x: 4, y: 4),
                      control2: CGPoint(x: 20, y: 4))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 4, y: 13)); ctx?.addLine(to: CGPoint(x: 4, y: 19))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 20, y: 13)); ctx?.addLine(to: CGPoint(x: 20, y: 19))
        ctx?.strokePath()
        ctx?.addRect(CGRect(x: 2.5, y: 12, width: 4, height: 8))
        ctx?.addRect(CGRect(x: 17.5, y: 12, width: 4, height: 8))
        ctx?.strokePath()
    }

    private func drawShield(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 12, y: 3))
        ctx?.addLine(to: CGPoint(x: 20, y: 6))
        ctx?.addLine(to: CGPoint(x: 20, y: 12))
        ctx?.addCurve(to: CGPoint(x: 12, y: 21), control1: CGPoint(x: 20, y: 18),
                      control2: CGPoint(x: 15, y: 21))
        ctx?.addCurve(to: CGPoint(x: 4, y: 12), control1: CGPoint(x: 9, y: 21),
                      control2: CGPoint(x: 4, y: 18))
        ctx?.addLine(to: CGPoint(x: 4, y: 6))
        ctx?.closePath()
        ctx?.strokePath()
    }

    private func drawGavel(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 3, y: 21)); ctx?.addLine(to: CGPoint(x: 15, y: 9))
        ctx?.strokePath()
        ctx?.saveGState()
        ctx?.translateBy(x: 14, y: 8)
        ctx?.rotate(by: -.pi / 4)
        ctx?.addRect(CGRect(x: -3, y: -8, width: 6, height: 11))
        ctx?.strokePath()
        ctx?.restoreGState()
    }

    private func drawScales(_ ctx: CGContext?) {
        ctx?.move(to: CGPoint(x: 12, y: 5)); ctx?.addLine(to: CGPoint(x: 12, y: 19))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 4, y: 8)); ctx?.addLine(to: CGPoint(x: 20, y: 8))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 4, y: 8)); ctx?.addLine(to: CGPoint(x: 1.5, y: 13))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 4, y: 8)); ctx?.addLine(to: CGPoint(x: 6.5, y: 13))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 20, y: 8)); ctx?.addLine(to: CGPoint(x: 17.5, y: 13))
        ctx?.strokePath()
        ctx?.move(to: CGPoint(x: 20, y: 8)); ctx?.addLine(to: CGPoint(x: 22.5, y: 13))
        ctx?.strokePath()
    }
}

// MARK: - Rank preview badge

/// The badge that shows the artwork for the rank a Level unlocks.
///
/// When the rank is LOCKED the artwork is dimmed and covered by a
/// small padlock, so the student can see what they are working toward
/// without it reading as earned.
final class RoadRankPreviewBadgeView: UIView {

    /// Called when the student taps the badge.
    var onTap: (() -> Void)?

    private let imageView = UIImageView()
    private let lockView = UIImageView()
    private let lockContainer = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        backgroundColor = UIColor(named: "Cell Color") ?? .secondarySystemBackground
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        clipsToBounds = true

        imageView.contentMode = .scaleAspectFit

        lockContainer.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        lockContainer.layer.cornerRadius = 9
        lockContainer.isHidden = true

        // A padlock glyph, drawn so no extra asset file is needed.
        let lock = UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { ctx in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 6, y: 9))
            p.addLine(to: CGPoint(x: 16, y: 9))
            p.addLine(to: CGPoint(x: 16, y: 19))
            p.addLine(to: CGPoint(x: 6, y: 19))
            p.close()
            UIColor.white.setFill()
            p.fill()
            let shackle = UIBezierPath()
            shackle.move(to: CGPoint(x: 8, y: 9))
            shackle.addArc(withCenter: CGPoint(x: 11, y: 9), radius: 3,
                           startAngle: .pi, endAngle: 0, clockwise: true)
            shackle.addLine(to: CGPoint(x: 14, y: 9))
            UIColor.white.setStroke()
            shackle.lineWidth = 2
            shackle.stroke()
            ctx.cgContext.setAllowsAntialiasing(true)
        }
        lockView.image = lock

        addSubview(imageView)
        addSubview(lockContainer)
        lockContainer.addSubview(lockView)

        // The badge is 48x64, so the sprite gets a small inset and
        // fills the tall frame.
        imageView.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(4)
        }

        lockContainer.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(22)
        }

        lockView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                     action: #selector(handleTap)))
        isUserInteractionEnabled = true
    }

    @objc private func handleTap() {
        onTap?()
    }

    func configure(rank: RoadRank, style: AvatarStyle, unlocked: Bool) {
        imageView.image = rank.image(style: style)
        if unlocked {
            imageView.alpha = 1.0
            lockContainer.isHidden = true
            layer.borderColor = (UIColor(named: "Primary Blue") ?? .systemBlue).cgColor
        } else {
            imageView.alpha = 0.34
            lockContainer.isHidden = false
            layer.borderColor = UIColor.separator.cgColor
        }
    }
}

// MARK: - Stone

/// One stepping-stone.
final class RoadStoneView: UIView {

    private let stoneButton = UIButton(type: .custom)
    private let numberLabel = UILabel()
    private let nameLabel = UILabel()
    private let avatarView = UIImageView()
    /// The fixed column the numbered stone swings inside.
    private let roadArea = UIView()

    private var stone: RoadStone?

    /// Called when the student taps the ACTIVE stone's sprite, which
    /// opens the character showcase.
    var onAvatarTapped: (() -> Void)?

    /// The width of the SPRITE column: the active stone's character
    /// stands here, to the OUTER side of the winding road.
    ///
    /// It is a fixed gutter, so the section title's starting point
    /// never moves and the sprite can never overlap the title.
    static let avatarColumnWidth: CGFloat = 64

    /// The width of the ROAD column: the numbered stepping-stone
    /// swings left and right inside it, so the road visibly winds.
    ///
    /// It must be wide enough that the stone's own half-width PLUS
    /// the wave amplitude still fits, or the stone swings out of the
    /// column and lands ON the section title.
    static let roadColumnWidth: CGFloat = 116

    /// The numbered stone's diameter.
    static let stoneSize: CGFloat = 40

    /// The furthest the stone may swing from the column's centre.
    ///
    /// Derived from the column so the stone can NEVER leave it: the
    /// stone's half-width plus the offset must fit inside the column.
    static var maxLaneOffset: CGFloat {
        (roadColumnWidth - stoneSize) / 2 - 2
    }

    /// The size of the active stone's character sprite.
    static let avatarSize = CGSize(width: 56, height: 76)

    /// The horizontal offset of this stone along the road's curve.
    /// The stone's horizontal offset from the CENTRE of its lane.
    ///
    /// Measuring from the centre (rather than from the leading edge)
    /// is what keeps the wave inside the lane: a leading-edge offset
    /// of -amplitude pushed half the stones off the left of the
    /// screen.
    private var laneOffset: CGFloat = 0 {
        didSet {
            guard laneOffset != oldValue else { return }
            stoneButton.snp.updateConstraints { make in
                make.centerX.equalToSuperview().offset(laneOffset)
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    private func buildUI() {
        numberLabel.font = UIFont.appFont(name: Constants.Font.LatoBold, size: 12)
        numberLabel.textAlignment = .center
        numberLabel.textColor = .white

        nameLabel.font = UIFont.appFont(name: Constants.Font.LatoRegular, size: 14)
        nameLabel.textColor = .label

        avatarView.contentMode = .scaleAspectFit
        avatarView.isHidden = true
        avatarView.isUserInteractionEnabled = true
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                                action: #selector(handleAvatarTap)))

        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.72
        nameLabel.lineBreakMode = .byTruncatingTail

        roadArea.backgroundColor = .clear
        roadArea.isUserInteractionEnabled = false

        // The road column MUST be in the hierarchy before the stone
        // button goes into it, or the button has no common ancestor
        // with the sprite and SnapKit throws at constraint-activation
        // time.
        addSubview(roadArea)
        roadArea.addSubview(stoneButton)
        stoneButton.addSubview(numberLabel)
        addSubview(nameLabel)
        addSubview(avatarView)

        // ── The SPRITE column ────────────────────────────────
        // A fixed gutter at the leading edge. The character stands
        // to the OUTER side of the road, and because the gutter is
        // fixed the title's start never moves.
        avatarView.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.centerY.equalTo(stoneButton)
            make.width.equalTo(Self.avatarSize.width)
            make.height.equalTo(Self.avatarSize.height)
        }

        // ── The ROAD column ──────────────────────────────────
        // The numbered stone swings inside this column, so the road
        // winds instead of running straight down the screen.
        roadArea.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.avatarColumnWidth)
            make.top.bottom.equalToSuperview()
            make.width.equalTo(Self.roadColumnWidth)
        }

        stoneButton.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(10)
            make.width.height.equalTo(40)
            // The stone's own bottom margin sets the row height; the
            // road itself is drawn by RoadPathView behind the stones.
            make.bottom.equalToSuperview().offset(-16)
        }

        numberLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        // ── The TITLE ────────────────────────────────────────
        // Starts after the two FIXED columns, so it gets a fixed
        // width and never truncates, no matter where the road winds.
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(roadArea.snp.trailing).offset(6)
            make.centerY.equalTo(stoneButton)
            make.trailing.equalToSuperview().offset(-8)
        }

        stoneButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    /// The stone's centre in its superview's coordinates, for the
    /// path view to draw through.
    var centerInSuperview: CGPoint {
        stoneButton.convert(stoneButton.bounds.center, to: superview)
    }

    /// The road column's own frame, for the road's lane geometry.
    var roadAreaWidth: CGFloat { roadArea.bounds.width }

    /// The stone's centre in the given view's coordinates.
    ///
    /// The path view is a SIBLING of the stone stack, so the stone's
    /// position has to be converted into the path view's own space
    /// before the road can be drawn through it.
    ///
    /// The conversion must start from the button's OWN space
    /// (`bounds.center`): `UIView.center` is already expressed in the
    /// SUPERVIEW's space, so converting it from the button's space
    /// applies the button's origin a second time.
    func center(in view: UIView) -> CGPoint {
        stoneButton.convert(stoneButton.bounds.center, to: view)
    }

    /// Swing this stone along the road's curve.
    ///
    /// The offset is CLAMPED to the column, so the stone can never
    /// swing out of its column and land on the section title.
    func setLaneOffset(_ offset: CGFloat) {
        laneOffset = min(Self.maxLaneOffset, max(-Self.maxLaneOffset, offset))
    }

    /// Configure the stone.
    ///
    /// - Parameters:
    ///   - stone: the stone this view represents.
    ///   - style: the student's avatar style. The artwork is looked up
    ///     from the stone's OWN rank -- stones 1...8 are Rank 1
    ///     (1L Student), 9...16 are Rank 2, and so on -- so every
    ///     stone shows the character of the level it belongs to.
    func configure(stone: RoadStone, style: AvatarStyle) {
        self.stone = stone

        numberLabel.text = "\(stone.order)"
        nameLabel.text = stone.name

        if stone.isCompleted {
            stoneButton.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue
            stoneButton.layer.borderWidth = 0
            stoneButton.layer.cornerRadius = 20
            numberLabel.textColor = .white
            avatarView.isHidden = true
        } else if stone.isActive {
            stoneButton.backgroundColor = UIColor.systemBackground
            stoneButton.layer.borderWidth = 3
            stoneButton.layer.borderColor = (UIColor(named: "Primary Blue") ?? .systemBlue).cgColor
            stoneButton.layer.cornerRadius = 20
            numberLabel.textColor = UIColor(named: "Primary Blue") ?? .systemBlue

            // The student's CURRENT character, standing in the outer
            // column beside the stone they are working on.
            avatarView.image = (stone.milestone?.rank ?? stone.rank).image(style: style)
            avatarView.isHidden = false
        } else {
            stoneButton.backgroundColor = UIColor.systemGray5
            stoneButton.layer.borderWidth = 0
            stoneButton.layer.cornerRadius = 20
            numberLabel.textColor = .secondaryLabel
            avatarView.isHidden = true
        }
    }

    /// Re-render the sprite after the student changes their avatar
    /// style.
    func setAvatarImage(style: AvatarStyle) {
        guard let stone, !avatarView.isHidden else { return }
        avatarView.image = (stone.milestone?.rank ?? stone.rank).image(style: style)
    }

    /// The sprite's centre in the given view's coordinates.
    func avatarCenter(in view: UIView) -> CGPoint {
        avatarView.convert(avatarView.bounds.center, to: view)
    }

    /// A slow scale pulse on the active stone.
    func startPulsing() {
        UIView.animate(withDuration: 1.1,
                       delay: 0,
                       options: [.autoreverse, .repeat, .allowUserInteraction],
                       animations: {
                           self.avatarView.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                           self.avatarView.alpha = 0.75
                       },
                       completion: nil)
    }

    @objc private func handleTap() {
        guard let stone else { return }
        NotificationCenter.default.post(name: .RoadToEsquireStoneTapped, object: stone)
    }

    /// Tapping the character opens the showcase.
    @objc private func handleAvatarTap() {
        onAvatarTapped?()
    }
}

// MARK: - Notification name

extension Notification.Name {
    /// V261215 — posted when a stepping-stone is tapped.
    static let RoadToEsquireStoneTapped = Notification.Name(rawValue: "RoadToEsquireStoneTapped")
}
