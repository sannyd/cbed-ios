//
//  ViralShareCard.swift
//  CBED
//
//  V261216 — the "Share Result" card and the peer-challenge copy.
//
//  Phase 1 of the viral loop.  The old share passed a RAW SCREEN
//  GRAB of the Result screen to `UIActivityViewController`, so the
//  recipient saw the student's own status bar, the app's buttons and
//  whatever else happened to be on screen -- and iMessage rendered a
//  bare App Store URL with no preview at all.
//
//  This file replaces that with:
//
//    * `ViralShareCard` — a purpose-drawn dark-navy-and-gold card in
//      the SAME palette as the "Road to Esquire" artwork, carrying the
//      student's own avatar sprite, their rank, the level/subject,
//      their score, and a peer-challenge badge.
//    * `ViralShareItemSource` — a `UIActivityItemSource` so each
//      target gets the right item: Messages gets the card image and
//      the challenge text, Mail gets them too, and every target also
//      gets the App Store link with `LPLinkMetadata` attached so
//      iMessage, Facebook and X render a REAL link preview (title,
//      image, description) instead of a naked URL.
//
//  THE LINK IS THE SAME FOR EVERYONE.  There is no referral code yet
//  -- Phase 1 measures whether students share at all.  When the
//  referral plumbing lands, the URL becomes a parameterised one and
//  `LPLinkMetadata.originalURL` carries the attributed variant.
//

import UIKit
import LinkPresentation

// MARK: - The card

/// A drawn share card.
///
/// It is drawn with Core Graphics rather than assembled from views,
/// because a view hierarchy has to be laid out and snapshotted, and a
/// snapshot of a layout can differ from the intent by a few pixels.
/// Drawing it directly gives an exact, deterministic card.
///
/// The card is 1200 x 1500 pt at 2x (so 2400 x 3000 px), which is
/// comfortably above the largest share-preview size and stays sharp
/// in Messages, on a social timeline, and in a Mail attachment.
enum ViralShareCard {

    /// The artwork's background, the same navy the showcase uses.
    private static let navy = UIColor(red: 0.055, green: 0.082, blue: 0.153, alpha: 1)
    /// The artwork's gold.
    private static let gold = UIColor(red: 0.85, green: 0.68, blue: 0.28, alpha: 1)

    /// The card's size in POINTS.
    static let size = CGSize(width: 1200, height: 1500)

    /// The scale the card is rendered at.
    static let scale: CGFloat = 2

    /// Everything the card needs to draw itself.
    struct Content {
        /// The student's avatar sprite, e.g. the "1L Student" artwork.
        let avatar: UIImage?
        /// The rank title, e.g. "1L Student" or "Rising 2L / 2E".
        let rankTitle: String
        /// The road's feature title, e.g. "Road to Esquire".
        let featureTitle: String
        /// The level and subject, e.g. "Level 1 - Torts".
        let levelSubject: String
        /// The score, e.g. "8 / 10".
        let score: String
        /// The peer-challenge badge.
        let challenge: String
    }

    /// Render the card.
    static func render(_ content: Content) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let bounds = CGRect(origin: .zero, size: size)

            // ── The background ────────────────────────────────
            cg.setFillColor(navy.cgColor)
            cg.fill(bounds)

            // A soft gold glow behind the sprite, so the card has the
            // same "lit from behind" feel as the map's gold road.
            let glowRect = CGRect(x: bounds.midX - 330, y: 150, width: 660, height: 660)
            let colors = [gold.withAlphaComponent(0.28).cgColor,
                          UIColor.clear.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors,
                                         locations: [0, 1]) {
                cg.saveGState()
                cg.addEllipse(in: glowRect)
                cg.clip()
                cg.drawRadialGradient(gradient,
                                      startCenter: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                      startRadius: 0,
                                      endCenter: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                      endRadius: glowRect.width / 2,
                                      options: [])
                cg.restoreGState()
            }

            // ── The gold hairline frame ───────────────────────
            cg.setStrokeColor(gold.withAlphaComponent(0.55).cgColor)
            cg.setLineWidth(6)
            let frame = bounds.insetBy(dx: 34, dy: 34)
            let path = CGPath(roundedRect: frame, cornerWidth: 44, cornerHeight: 44, transform: nil)
            cg.addPath(path)
            cg.strokePath()

            // ── The eyebrow: the road's feature title ─────────
            draw(content.featureTitle.uppercased(),
                 in: CGRect(x: 90, y: 108, width: size.width - 180, height: 60),
                 font: CardFont.bold(38),
                 color: gold,
                 alignment: .center,
                 letterSpacing: 3)

            // ── The avatar sprite ────────────────────────────
            if let avatar = content.avatar {
                let spriteRect = CGRect(x: bounds.midX - 260, y: 190, width: 520, height: 520)
                avatar.draw(in: spriteRect)
            }

            // ── The rank title ───────────────────────────────
            draw(content.rankTitle,
                 in: CGRect(x: 90, y: 742, width: size.width - 180, height: 92),
                 font: CardFont.bold(64),
                 color: .white,
                 alignment: .center,
                 letterSpacing: 0,
                 shrinkToFit: true)

            // ── The level and subject ────────────────────────
            draw(content.levelSubject,
                 in: CGRect(x: 90, y: 846, width: size.width - 180, height: 62),
                 font: CardFont.bold(42),
                 color: UIColor.white.withAlphaComponent(0.82),
                 alignment: .center,
                 shrinkToFit: true)

            // ── The score ────────────────────────────────────
            draw(content.score,
                 in: CGRect(x: 90, y: 928, width: size.width - 180, height: 130),
                 font: CardFont.bold(96),
                 color: gold,
                 alignment: .center,
                 shrinkToFit: true)

            // ── The peer-challenge badge ─────────────────────
            drawBadge(content.challenge,
                      in: CGRect(x: 110, y: 1112, width: size.width - 220, height: 190))

            // ── The wordmark ─────────────────────────────────
            draw("BAR EXAM DRILLS",
                 in: CGRect(x: 90, y: 1360, width: size.width - 180, height: 50),
                 font: CardFont.bold(30),
                 color: UIColor.white.withAlphaComponent(0.55),
                 alignment: .center,
                 letterSpacing: 6)
        }
    }

    // MARK: - Drawing helpers

    /// The card's fonts.
    ///
    /// The app's own `Lato-Bold` is used so the card matches the rest
    /// of the app, and it falls back to the system font when it is
    /// missing -- a missing custom font must never take the card down.
    ///
    /// It deliberately does NOT use `UIFont.appFont`: that scales the
    /// size by the USER'S Dynamic Type setting, which would make the
    /// card look different depending on who sent it.  A shared card
    /// must render the same for everyone, so the size is used as-is.
    private enum CardFont {
        static func bold(_ size: CGFloat) -> UIFont {
            UIFont(name: Constants.Font.LatoBold, size: size)
                ?? .systemFont(ofSize: size, weight: .bold)
        }
    }

    /// Draw a single line of text.
    private static func draw(_ text: String,
                             in rect: CGRect,
                             font: UIFont,
                             color: UIColor,
                             alignment: NSTextAlignment,
                             letterSpacing: CGFloat = 0,
                             shrinkToFit: Bool = false) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        if letterSpacing > 0 {
            attributes[.kern] = letterSpacing
        }

        let string = NSAttributedString(string: text, attributes: attributes)

        var drawRect = rect
        if shrinkToFit {
            let maxWidth = rect.width
            var size = string.size()
            while size.width > maxWidth, size.width > 0 {
                let smaller = font.withSize(font.pointSize * 0.94)
                attributes[.font] = smaller
                size = NSAttributedString(string: text, attributes: attributes).size()
                attributes[.font] = smaller
            }
        }

        string.draw(in: drawRect)
    }

    /// Draw the peer-challenge badge: a gold-outlined pill with the
    /// challenge text inside it.
    ///
    /// V261217 -- the pill now HUGS the text.
    ///
    /// It used to be a fixed 190pt tall rect with the text inset 26pt
    /// from the top, so a single line of copy sat near the TOP of a
    /// very tall pill with a wide band of empty gold below it.  The
    /// text is now measured, the pill's height is derived from the
    /// measured line, and the text is centred in it.
    ///
    /// The pill's width is still the full width of the rect it is
    /// given, so the badge keeps the same generous horizontal
    /// margins; only the height and the text's position change.
    private static func drawBadge(_ text: String, in rect: CGRect) {
        var font = CardFont.bold(40)

        // Measure the text, so the pill can be sized to it.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: gold,
            .paragraphStyle: paragraph
        ]
        var attributed = NSAttributedString(string: text, attributes: attributes)

        // The horizontal inset is the same as before, so the text
        // still never touches the gold outline.
        let horizontalInset: CGFloat = 44
        let maxTextWidth = rect.width - (horizontalInset * 2)
        var measured = attributed.size()
        if measured.width > maxTextWidth, measured.width > 0 {
            // Shrink to fit, exactly as `draw(..., shrinkToFit: true)`
            // does, and re-measure.
            var smaller = font
            var size = measured
            while size.width > maxTextWidth, size.width > 0 {
                smaller = smaller.withSize(smaller.pointSize * 0.94)
                var shrunk: [NSAttributedString.Key: Any] = attributes
                shrunk[.font] = smaller
                size = NSAttributedString(string: text, attributes: shrunk).size()
            }
            font = smaller
            measured = size
            var shrunk: [NSAttributedString.Key: Any] = attributes
            shrunk[.font] = smaller
            attributed = NSAttributedString(string: text, attributes: shrunk)
        }

        // The pill's height hugs the measured line, with the same
        // breathing room the old inset gave (26pt above and below).
        let verticalPadding: CGFloat = 26
        let pillHeight = min(rect.height, measured.height + (verticalPadding * 2))

        // The pill is centred VERTICALLY in the space it was given,
        // so a shorter pill stays in the same place on the card.
        let pillY = rect.midY - (pillHeight / 2)
        let pillRect = CGRect(x: rect.minX, y: pillY,
                              width: rect.width, height: pillHeight)

        let cg = UIGraphicsGetCurrentContext()
        let path = CGPath(roundedRect: pillRect,
                          cornerWidth: pillHeight / 2,
                          cornerHeight: pillHeight / 2,
                          transform: nil)

        cg?.setFillColor(UIColor.white.withAlphaComponent(0.06).cgColor)
        cg?.addPath(path)
        cg?.fillPath()

        cg?.setStrokeColor(gold.withAlphaComponent(0.75).cgColor)
        cg?.setLineWidth(4)
        cg?.addPath(path)
        cg?.strokePath()

        // The text is drawn VERTICALLY CENTRED in the pill.
        //
        // `NSAttributedString.draw(in:)` puts the first line's
        // ASCENDER at the top of the rect, so a single line in a
        // taller rect sits at the top.  Centring the rect around
        // the measured line's own centre is what puts the text in
        // the middle of the pill.
        let textRect = CGRect(x: pillRect.minX + horizontalInset,
                              y: pillRect.midY - (measured.height / 2),
                              width: pillRect.width - (horizontalInset * 2),
                              height: measured.height)
        attributed.draw(in: textRect)
    }

    // MARK: - The rank-flex card

    /// Everything the RANK-FLEX card needs.
    ///
    /// It is a different card from the result card: the result card
    /// celebrates one drill, while this one celebrates the student's
    /// whole journey so far -- the rank they have reached and how many
    /// sections they have cleared.  It is the card the Road map and
    /// the Character Showcase share.
    struct FlexContent {
        /// The student's avatar sprite for the rank they are at.
        let avatar: UIImage?
        /// The rank title, e.g. "Powerhouse Attorney" or "Rising 2L / 2E".
        let rankTitle: String
        /// The road's feature title, e.g. "Road to Esquire".
        let featureTitle: String
        /// How many sections the student has cleared, e.g. "24 sections complete".
        let completedCount: String
    }

    /// Render the rank-flex card.
    ///
    /// It is WIDER than the result card (1200 x 900 rather than
    /// 1200 x 1500) because it carries less text and more of the
    /// character's silhouette, and a landscape-ish card reads better as
    /// a link preview in Messages.
    static func renderFlex(_ content: FlexContent) -> UIImage {
        let flexSize = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: flexSize, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let bounds = CGRect(origin: .zero, size: flexSize)

            // ── The background ────────────────────────────────
            cg.setFillColor(navy.cgColor)
            cg.fill(bounds)

            // The same gold glow, behind the sprite.
            let glowRect = CGRect(x: bounds.midX - 300, y: 120, width: 600, height: 600)
            let colors = [gold.withAlphaComponent(0.28).cgColor,
                          UIColor.clear.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors,
                                         locations: [0, 1]) {
                cg.saveGState()
                cg.addEllipse(in: glowRect)
                cg.clip()
                cg.drawRadialGradient(gradient,
                                      startCenter: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                      startRadius: 0,
                                      endCenter: CGPoint(x: glowRect.midX, y: glowRect.midY),
                                      endRadius: glowRect.width / 2,
                                      options: [])
                cg.restoreGState()
            }

            // ── The gold hairline frame ───────────────────────
            cg.setStrokeColor(gold.withAlphaComponent(0.55).cgColor)
            cg.setLineWidth(6)
            cg.addPath(CGPath(roundedRect: bounds.insetBy(dx: 34, dy: 34),
                              cornerWidth: 44, cornerHeight: 44, transform: nil))
            cg.strokePath()

            // ── The eyebrow: the road's feature title ─────────
            draw(content.featureTitle.uppercased(),
                 in: CGRect(x: 90, y: 92, width: flexSize.width - 180, height: 60),
                 font: CardFont.bold(38),
                 color: gold,
                 alignment: .center,
                 letterSpacing: 3)

            // ── The avatar sprite ────────────────────────────
            if let avatar = content.avatar {
                avatar.draw(in: CGRect(x: bounds.midX - 230, y: 160, width: 460, height: 460))
            }

            // ── The rank title ───────────────────────────────
            draw(content.rankTitle,
                 in: CGRect(x: 90, y: 646, width: flexSize.width - 180, height: 88),
                 font: CardFont.bold(60),
                 color: .white,
                 alignment: .center,
                 shrinkToFit: true)

            // ── The completed count ──────────────────────────
            draw(content.completedCount,
                 in: CGRect(x: 90, y: 742, width: flexSize.width - 180, height: 58),
                 font: CardFont.bold(40),
                 color: gold,
                 alignment: .center,
                 shrinkToFit: true)

            // ── The wordmark ─────────────────────────────────
            draw("BAR EXAM DRILLS",
                 in: CGRect(x: 90, y: 810, width: flexSize.width - 180, height: 46),
                 font: CardFont.bold(28),
                 color: UIColor.white.withAlphaComponent(0.55),
                 alignment: .center,
                 letterSpacing: 6)
        }
    }
}

// MARK: - The activity item source

/// The share payload, as a `UIActivityItemSource`.
///
/// Wrapping the items in a source (rather than handing the controller
/// a plain array) is what lets the app control WHICH item each
/// service receives:
///
///  * Messages / Mail  -> the card image and the challenge text.
///  * Every service    -> the App Store link, carrying `LPLinkMetadata`
///                       so the service renders a real preview.
///
/// It also fixes the old behaviour where the raw screenshot went to
/// EVERY service, including Mail, where a 1200 x 1500 phone screen
/// grab looked like a phone photo rather than a designed card.
final class ViralShareItemSource: NSObject, UIActivityItemSource {

    /// The kind of item this source provides.
    enum Kind {
        /// The drawn share card.
        case image
        /// The peer-challenge copy.
        case text
        /// The App Store link.
        case url
    }

    private let kind: Kind
    private let card: UIImage?
    private let text: String
    private let url: URL
    private let metadata: LPLinkMetadata

    init(kind: Kind, card: UIImage?, text: String, url: URL, metadata: LPLinkMetadata) {
        self.kind = kind
        self.card = card
        self.text = text
        self.url = url
        self.metadata = metadata
        super.init()
    }

    // MARK: - UIActivityItemSource

    /// The placeholder, used to work out the item's TYPE before the
    /// student picks a service.
    ///
    /// Only the CLASS of the returned value is consulted, so the
    /// placeholder can be a cheap stand-in -- but it must be the same
    /// class as the real item, or the share sheet mis-sorts the
    /// services.
    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        switch kind {
        case .image: return card ?? UIImage()
        case .text:  return text
        case .url:   return url
        }
    }

    /// The real item, fetched once the student picks a service.
    ///
    /// Returning `nil` is allowed and means "this service gets
    /// nothing from me" -- that is how the card and the text are kept
    /// OUT of the services that only want a link, and vice versa.
    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        switch kind {
        case .image: return card
        case .text:  return text
        case .url:   return url
        }
    }

    /// The preview metadata for the link.
    ///
    /// This is the hook that makes Messages, Facebook and X render a
    /// card with a title, an image and a description instead of a bare
    /// blue URL.  It is only meaningful for the URL item -- returning
    /// it for the image or the text would make the share sheet treat
    /// those as links too.
    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        guard kind == .url else { return nil }
        return metadata
    }
}

// MARK: - The share

/// The share sheet's own entry point.
enum ViralShare {

    /// The App Store link.
    ///
    /// It is the FALLBACK: a student with no referral code -- a guest
    /// who has not signed in, or a student on a backend that predates
    /// the referral loop -- shares this instead of a challenge link.
    static let appStoreURL = URL(string: "https://apps.apple.com/us/app/bar-exam-drills/id1466447387")!

    /// The peer's challenge copy.
    ///
    /// It is a CHALLENGE, not a boast: the whole point is that the
    /// recipient is invited to beat the score.
    static func challengeCopy(levelSubject: String, score: String) -> String {
        "Just cleared \(levelSubject) (\(score)) on Bar Exam Drills! Think you can hit 90% on your first try?"
    }

    /// The peer's challenge copy for a rank card.
    ///
    /// The rank card invites the recipient to the same journey rather
    /// than to a single drill, so it names the rank and asks them to
    /// get there too.
    static func flexChallengeCopy(rankTitle: String, completedCount: String) -> String {
        "Working my way to \(rankTitle) on Bar Exam Drills — \(completedCount) so far! Think you can beat that?"
    }

    /// The link this share carries.
    ///
    /// It is the student's own challenge link -- carrying their
    /// referral code, so the friend who taps it is attributed to
    /// them -- and it falls back to the plain App Store link when
    /// there is no code to carry.
    static func referralLink(referralCode: String?,
                             sectionId: Int?,
                             score: Int?) -> URL {
        ReferralService.shareLink(referralCode: referralCode,
                                  sectionId: sectionId,
                                  score: score) ?? appStoreURL
    }

    /// Build the share sheet for the student's RANK.
    ///
    /// It is the same source-backed sheet the result card uses, so the
    /// link preview, the App Store URL and the per-service item
    /// handling are identical.
    static func makeFlexActivityViewController(card: UIImage,
                                               rankTitle: String,
                                               featureTitle: String,
                                               completedCount: String,
                                               referralCode: String? = nil,
                                               sectionId: Int? = nil,
                                               score: Int? = nil) -> UIActivityViewController {
        let text = flexChallengeCopy(rankTitle: rankTitle, completedCount: completedCount)
        let link = referralLink(referralCode: referralCode, sectionId: sectionId, score: score)

        let metadata = LPLinkMetadata()
        metadata.originalURL = link
        metadata.url = link
        metadata.title = "Bar Exam Drills"
        metadata.iconProvider = NSItemProvider(object: card)

        let items: [UIActivityItemSource] = [
            ViralShareItemSource(kind: .image, card: card, text: text, url: link, metadata: metadata),
            ViralShareItemSource(kind: .text, card: nil, text: text, url: link, metadata: metadata),
            ViralShareItemSource(kind: .url, card: nil, text: text, url: link, metadata: metadata)
        ]

        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    /// Build the share sheet for a completed drill.
    ///
    /// - Parameters:
    ///   - card: the drawn card.
    ///   - levelSubject: e.g. "Level 1 - Torts".
    ///   - score: e.g. "8 / 10".
    ///   - rankTitle: the student's rank, e.g. "1L Student".
    ///   - featureTitle: the road's title, e.g. "Road to Esquire".
    ///   - avatar: the student's avatar sprite.
    ///   - referralCode: the student's own referral code, so the link
    ///     is attributed to them.  Nil falls back to the App Store
    ///     link.
    ///   - sectionId: the section the drill came from.
    ///   - scoreValue: the numeric score, for the link's query string.
    /// - Returns: the configured activity view controller.
    static func makeActivityViewController(card: UIImage,
                                           levelSubject: String,
                                           score: String,
                                           rankTitle: String,
                                           featureTitle: String,
                                           avatar: UIImage?,
                                           referralCode: String? = nil,
                                           sectionId: Int? = nil,
                                           scoreValue: Int? = nil) -> UIActivityViewController {
        let text = challengeCopy(levelSubject: levelSubject, score: score)
        let link = referralLink(referralCode: referralCode, sectionId: sectionId, score: scoreValue)

        // The link preview.  `originalURL` is what the service falls
        // back to when it cannot resolve the URL itself, and
        // `url` is the one it actually opens.
        let metadata = LPLinkMetadata()
        metadata.originalURL = link
        metadata.url = link
        metadata.title = "Bar Exam Drills"

        // The card doubles as the link's preview image, so Messages
        // shows the student's own card in the link bubble.
        //
        // `iconProvider` takes an `NSItemProviderWriting`, and
        // `NSItemProvider(object:)` is generic, so the PNG data is
        // handed over as a `UIImage` (which conforms) rather than as
        // raw `Data` -- raw `Data` would make the compiler unable to
        // infer the item's type.
        metadata.iconProvider = NSItemProvider(object: card)

        let items: [UIActivityItemSource] = [
            ViralShareItemSource(kind: .image, card: card, text: text, url: link, metadata: metadata),
            ViralShareItemSource(kind: .text, card: nil, text: text, url: link, metadata: metadata),
            ViralShareItemSource(kind: .url, card: nil, text: text, url: link, metadata: metadata)
        ]

        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
}
