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

    private var stoneViews: [Int: RoadStoneView] = [:]
    private var pulsingViews: [RoadStoneView] = []

    /// The avatar image used by the pulsing stone.
    private var currentAvatarImage: UIImage?

    // MARK: - Life cycle

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Road to Esquire"
        view.backgroundColor = UIColor(named: "Background") ?? .systemBackground

        if #available(iOS 13.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }

        buildUI()
        bindViewModel()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // V261215 — show via the navigation controller's API.
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        firePendingZoneCelebrationIfNeeded()
    }

    // MARK: - Build UI

    private func buildUI() {
        headerView.onAvatarTapped = { [weak self] in
            self?.presentAvatarPicker()
        }

        stack.axis = .vertical
        stack.spacing = 0
        stack.alignment = .fill

        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 40, right: 0)

        view.addSubview(headerView)
        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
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
                self?.headerView.configure(style: style)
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
            stoneView.configure(stone: stone, avatarImage: currentAvatarImage)
        }
        headerView.configure(progress: progress, style: Storage.resolvedAvatarStyle)
    }

    private func rebuildStones(progress: RoadProgress) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        stoneViews.removeAll()
        pulsingViews.removeAll()

        for zone in progress.zones {
            let zoneHeader = RoadToEsquireZoneHeaderView()
            zoneHeader.configure(zone: zone,
                                 completedCount: zone.stones.filter { $0.isCompleted }.count)
            stack.addArrangedSubview(zoneHeader)

            for stone in zone.stones {
                let stoneView = RoadStoneView()
                stoneView.configure(stone: stone,
                                    avatarImage: currentAvatarImage)
                stoneViews[stone.order] = stoneView
                if stone.isActive {
                    pulsingViews.append(stoneView)
                }
                stack.addArrangedSubview(stoneView)
            }
        }

        startPulsing()
    }

    private func refreshAvatars(style: AvatarStyle) {
        currentAvatarImage = RoadRank.esquire.image(style: style)
        for (order, stoneView) in stoneViews {
            stoneView.setAvatarImage(currentAvatarImage)
            _ = order
        }
    }

    // MARK: - Pulsing

    private func startPulsing() {
        guard !pulsingViews.isEmpty else { return }
        for stoneView in pulsingViews {
            stoneView.startPulsing()
        }
    }

    // MARK: - Picker

    private func presentAvatarPicker(firstVisit: Bool = false) {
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

        let title = RoadRank(rawValue: zoneIndex)?.title ?? "New Rank"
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

// MARK: - Header

/// The map's header: the avatar, the rank, and the progress bar.
final class RoadToEsquireHeaderView: UIView {

    var onAvatarTapped: (() -> Void)?

    private let avatarButton = UIButton(type: .custom)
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
        titleLabel.text = "Road to Esquire"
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

        avatarButton.addTarget(self, action: #selector(handleAvatarTapped), for: .touchUpInside)

        addSubview(avatarButton)
        addSubview(titleLabel)
        addSubview(rankLabel)
        addSubview(countLabel)
        addSubview(progressTrack)
        progressTrack.addSubview(progressFill)

        avatarButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20)
            make.top.equalToSuperview().offset(12)
            make.width.height.equalTo(52)
        }

        countLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-20)
            make.centerY.equalTo(titleLabel)
        }

        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarButton.snp.trailing).offset(12)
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

    func configure(style: AvatarStyle) {
        avatarButton.setImage(RoadRank.esquire.image(style: style), for: .normal)
        avatarButton.imageView?.contentMode = .scaleAspectFit
    }

    func configure(progress: RoadProgress, style: AvatarStyle) {
        configure(style: style)
        rankLabel.text = progress.earnedRank.title
        countLabel.text = "\(progress.completedCount)/\(RoadProgress.totalStones)"
        progressWidthConstraint?.update(offset: 0)
        layoutIfNeeded()
        progressWidthConstraint?.update(offset: progressTrack.bounds.width * progress.progressFraction)
    }

    @objc private func handleAvatarTapped() {
        onAvatarTapped?()
    }
}

// MARK: - Zone header

/// The header for one of the 7 zones.
final class RoadToEsquireZoneHeaderView: UIView {

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let rankBadge = UILabel()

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

        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(rankBadge)

        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview()
            make.top.equalToSuperview().offset(18)
        }

        rankBadge.snp.makeConstraints { make in
            make.trailing.equalToSuperview()
            make.centerY.equalTo(titleLabel)
            make.width.equalTo(96)
            make.height.equalTo(20)
        }

        subtitleLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.top.equalTo(titleLabel.snp.bottom).offset(2)
            make.bottom.equalToSuperview().offset(-10)
        }
    }

    func configure(zone: RoadZone, completedCount: Int) {
        titleLabel.text = "Level \(zone.level)"
        subtitleLabel.text = "\(completedCount) of \(RoadProgress.stonesPerZone) complete"
        rankBadge.text = "  \(zone.rank.title)  "
    }
}

// MARK: - Stone

/// One stepping-stone.
final class RoadStoneView: UIView {

    private let stoneButton = UIButton(type: .custom)
    private let numberLabel = UILabel()
    private let nameLabel = UILabel()
    private let connector = UIView()
    private let avatarView = UIImageView()

    private var stone: RoadStone?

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

        connector.backgroundColor = UIColor.systemGray4

        addSubview(connector)
        addSubview(stoneButton)
        stoneButton.addSubview(numberLabel)
        addSubview(nameLabel)
        addSubview(avatarView)

        // The connector is the vertical line linking this stone to the
        // next. It is inset so it runs behind the stone circle.
        connector.snp.makeConstraints { make in
            make.centerX.equalTo(stoneButton)
            make.top.equalTo(stoneButton.snp.bottom)
            make.bottom.equalToSuperview()
            make.width.equalTo(2)
        }

        stoneButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(8)
            make.top.equalToSuperview().offset(10)
            make.width.height.equalTo(40)
        }

        numberLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(stoneButton.snp.trailing).offset(12)
            make.centerY.equalTo(stoneButton)
            make.trailing.lessThanOrEqualToSuperview().offset(-8)
        }

        avatarView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-8)
            make.centerY.equalTo(stoneButton)
            make.width.height.equalTo(44)
        }

        stoneButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    func configure(stone: RoadStone, avatarImage: UIImage?) {
        self.stone = stone

        numberLabel.text = "\(stone.order)"
        nameLabel.text = stone.name

        if stone.isCompleted {
            stoneButton.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue
            stoneButton.layer.cornerRadius = 20
            connector.backgroundColor = UIColor(named: "Primary Blue") ?? .systemBlue
        } else if stone.isActive {
            stoneButton.backgroundColor = .systemBackground
            stoneButton.layer.borderWidth = 3
            stoneButton.layer.borderColor = (UIColor(named: "Primary Blue") ?? .systemBlue).cgColor
            stoneButton.layer.cornerRadius = 20
            connector.backgroundColor = UIColor.systemGray4
            numberLabel.textColor = UIColor(named: "Primary Blue") ?? .systemBlue

            avatarView.image = avatarImage
            avatarView.isHidden = false
        } else {
            stoneButton.backgroundColor = UIColor.systemGray5
            stoneButton.layer.borderWidth = 0
            stoneButton.layer.cornerRadius = 20
            connector.backgroundColor = UIColor.systemGray4
            numberLabel.textColor = .secondaryLabel
            avatarView.isHidden = true
        }
    }

    func setAvatarImage(_ image: UIImage?) {
        guard avatarView.isHidden == false else { return }
        avatarView.image = image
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
}

// MARK: - Notification name

extension Notification.Name {
    /// V261215 — posted when a stepping-stone is tapped.
    static let RoadToEsquireStoneTapped = Notification.Name(rawValue: "RoadToEsquireStoneTapped")
}
