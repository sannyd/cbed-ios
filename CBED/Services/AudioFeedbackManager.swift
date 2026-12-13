//
//  AudioFeedbackManager.swift
//  CBED
//
//  Central audio + haptic feedback for the app.
//
//  V261213:
//    - Configures an AVAudioSession (.ambient / .mixWithOthers) so the app
//      never interrupts the user's music and never silences itself.
//    - Replaces the iOS keyboard-click system sound with our own
//      `sfx_tap.caf` (an arcade/mechanical click).
//    - Adds pitch-escalating playback: consecutive correct answers play
//      the DING stinger faster and higher (1.0x -> 1.3x).
//    - Adds a separate `sfx_partial.caf` so a partial score no longer
//      reuses the "correct" bell.
//    - Adds looping background music (`bgm_focus.m4a`) with a hard on/off
//      switch.
//
//  All playback respects `Storage.isButtonSoundEnabled` (the "Sound
//  effects" switch) EXCEPT the background music, which has its own switch
//  (`Storage.isBackgroundMusicEnabled`).
//

import AudioToolbox
import AVFoundation
import SwiftySound
import UIKit

final class AudioFeedbackManager {

    /// The set of discrete sounds the app can play.
    enum FeedbackSound {
        case tap
        case select
        case correct
        case partial
        case incorrect
        case pass
        case fail
        case levelUp

        /// The bundled resource name (without extension).
        var resourceName: String {
            switch self {
            case .tap: return "sfx_tap"
            case .select: return "sfx_select"
            case .correct: return "DING"
            case .partial: return "sfx_partial"
            case .incorrect: return "KICK"
            case .pass: return "VICTORY"
            case .fail: return "FAIL"
            case .levelUp: return "sfx_level_up"
            }
        }

        var fileExtension: String {
            switch self {
            case .tap, .select, .partial, .levelUp: return "caf"
            case .correct, .incorrect, .pass, .fail: return "mp3"
            }
        }
    }

    /// The haptic vocabulary used across the app.
    enum Haptic {
        case tick
        case selection
        case success
        case warning
        case error
    }

    /// The background-music tracks the student can choose from.
    ///
    /// Each case maps to one bundled `.m4a` loop. The loops are all
    /// bright and upbeat (major / dorian keys) so the app never drones
    /// the student down while they grind practice questions.
    enum BGMTrack: String, CaseIterable {
        case arcadeHype
        case bossRush
        case lofiGroove
        case kartPop
        case zenMarimba

        /// The bundled resource name (without extension).
        var resourceName: String {
            switch self {
            case .arcadeHype: return "bgm_arcade_hype"
            case .bossRush: return "bgm_boss_rush"
            case .lofiGroove: return "bgm_lofi_groove"
            case .kartPop: return "bgm_kart_pop"
            case .zenMarimba: return "bgm_zen_marimba"
            }
        }

        var fileExtension: String { "m4a" }

        /// The name shown in the Settings wheel.
        var displayName: String {
            switch self {
            case .arcadeHype: return "Arcade Hype"
            case .bossRush: return "Boss Battle"
            case .lofiGroove: return "Lo-Fi Groove"
            case .kartPop: return "Synth Pop"
            case .zenMarimba: return "Zen Marimba"
            }
        }

        /// A one-line description of the track's mood, shown under the
        /// wheel so the student knows what they are about to hear.
        var subtitle: String {
            switch self {
            case .arcadeHype: return "128 BPM · chiptune energy"
            case .bossRush: return "140 BPM · relentless arpeggios"
            case .lofiGroove: return "85 BPM · bright Rhodes groove"
            case .kartPop: return "120 BPM · bouncy arcade pop"
            case .zenMarimba: return "72 BPM · light marimba pulse"
            }
        }
    }

    static let shared = AudioFeedbackManager()

    // MARK: - Pitch escalation

    /// Consecutive-correct streak. Drives the playback rate of the
    /// "correct" stinger.
    private(set) var correctStreak = 0

    /// Playback rate bounds for the streak pitch ramp.
    private static let minStreakRate: Float = 1.0
    private static let maxStreakRate: Float = 1.3

    /// Number of consecutive corrects that reaches the maximum pitch.
    private static let streakStepsToMax = 6

    // MARK: - Players

    /// Cache of `AVAudioPlayer`s keyed by resource name, so a sound can be
    /// replayed with a variable rate without re-parsing the file.
    private var players: [String: AVAudioPlayer] = [:]

    /// The looping background-music player.
    private var bgmPlayer: AVAudioPlayer?

    /// The shared light impact generator (used for the button tick).
    private let impactGenerator = UIImpactFeedbackGenerator(style: .light)

    /// The notification feedback generator (success/warning/error).
    private let notificationGenerator = UINotificationFeedbackGenerator()

    /// The selection feedback generator.
    private let selectionGenerator = UISelectionFeedbackGenerator()

    /// Whether the audio session has already been configured.
    ///
    /// Guards against calling `setActive(true)` twice -- see
    /// `configureSession()`.
    private var isSessionConfigured = false

    private init() {}

    // MARK: - Session

    /// Configure the shared audio session.
    ///
    /// `.ambient` means the app respects the ringer switch and never
    /// interrupts other audio. `.mixWithOthers` lets the user's music
    /// keep playing underneath.
    ///
    /// IMPORTANT: this is IDEMPOTENT.
    ///
    /// `AVAudioSession.setActive(true)` can BLOCK the calling thread
    /// when the session is already active -- on the simulator it hangs
    /// the main thread outright. The app configures the session at
    /// launch, and every later entry point (starting the BGM, switching
    /// tracks) calls this again. Without the guard, the second
    /// `setActive(true)` would freeze the UI on the very first tap.
    ///
    /// So: only the first call does any work. If the category was
    /// changed by something else, the category is re-applied (cheap),
    /// but `setActive` is not repeated.
    func configureSession() {
        let session = AVAudioSession.sharedInstance()

        if isSessionConfigured {
            // The category may have been changed underneath us; re-apply
            // it, but never call setActive again.
            if session.category != .ambient {
                try? session.setCategory(.ambient,
                                         mode: .default,
                                         options: [.mixWithOthers])
            }
            return
        }

        do {
            try session.setCategory(.ambient,
                                    mode: .default,
                                    options: [.mixWithOthers])
            try session.setActive(true, options: [])
            isSessionConfigured = true
        } catch {
            // Audio is non-essential -- a failure here must never crash
            // or block the app.
            NSLog("[AudioFeedbackManager] session configuration failed: \(error)")
        }
    }

    // MARK: - Preparation

    func prepare() {
        impactGenerator.prepare()
        notificationGenerator.prepare()
        selectionGenerator.prepare()
    }

    // MARK: - Playback

    /// Play a one-shot sound, respecting the "Sound effects" switch.
    func playIfEnabled(_ sound: FeedbackSound, rate: Float = 1.0) {
        guard Storage.isButtonSoundEnabled else { return }
        play(sound, rate: rate)
    }

    /// Play a one-shot sound with an explicit playback rate.
    ///
    /// Uses `AVAudioPlayer` so the rate can vary (pitch-shifted playback).
    /// Falls back to `SwiftySound` if the player cannot be prepared.
    func play(_ sound: FeedbackSound, rate: Float = 1.0) {
        guard let url = Bundle.main.url(forResource: sound.resourceName,
                                        withExtension: sound.fileExtension) else {
            return
        }

        if let player = player(for: url, key: sound.resourceName) {
            player.enableRate = true
            player.rate = max(0.5, min(2.0, rate))
            player.currentTime = 0
            player.play()
            return
        }

        // Fallback: SwiftySound (no pitch control, but still audible).
        Sound.play(url: url)
    }

    /// The streak-aware "correct" stinger.
    ///
    /// Each consecutive correct answer raises the pitch a little; a wrong
    /// or partial answer resets the streak. The rate climbs from 1.0x to
    /// 1.3x over six consecutive corrects.
    func playCorrectWithStreakPitch() {
        let rate = currentStreakRate
        correctStreak += 1
        playIfEnabled(.correct, rate: rate)
    }

    /// The playback rate the next correct answer should use, based on the
    /// current streak.
    var currentStreakRate: Float {
        let step = min(correctStreak, Self.streakStepsToMax)
        let span = Self.maxStreakRate - Self.minStreakRate
        return Self.minStreakRate + span * (Float(step) / Float(Self.streakStepsToMax))
    }

    /// The current consecutive-correct count (for the streak badge).
    var currentStreak: Int { correctStreak }

    /// Reset the streak (called on a wrong/partial answer).
    func resetStreak() {
        correctStreak = 0
    }

    // MARK: - Haptics

    func playHaptic(_ haptic: Haptic) {
        switch haptic {
        case .tick:
            impactGenerator.impactOccurred(intensity: 0.7)
            impactGenerator.prepare()
        case .selection:
            selectionGenerator.selectionChanged()
            selectionGenerator.prepare()
        case .success:
            notificationGenerator.notificationOccurred(.success)
        case .warning:
            notificationGenerator.notificationOccurred(.warning)
        case .error:
            notificationGenerator.notificationOccurred(.error)
        }
    }

    // MARK: - Button tap

    /// The button-tap feedback: our own click plus a light tick.
    ///
    /// This replaces the old `AudioServicesPlaySystemSound(1104)` iOS
    /// keyboard click, which is a thin, generic tick and does not match
    /// the app's voice.
    func playButtonTapIfEnabled() {
        guard Storage.isButtonSoundEnabled else { return }
        play(.tap)
        playHaptic(.tick)
    }

    // MARK: - Background music

    /// The track the player is currently loaded with.
    ///
    /// Tracked separately from the player so a switch can tell the
    /// difference between "same track, just paused" and "a different
    /// track was selected".
    private var bgmCurrentTrack: BGMTrack?

    /// Whether the background music SHOULD be playing right now.
    ///
    /// The player is loaded off the main thread, so this flag is what
    /// decides whether a player that finished loading actually starts.
    /// Without it, a load that was in flight when the student
    /// backgrounded the app would start playing on arrival.
    private var bgmShouldPlay = false

    /// The queue the background-music player is prepared on.
    ///
    /// Preparing an `AVAudioPlayer` can block for a noticeable time
    /// while the audio hardware initialises (on the simulator it can
    /// take tens of seconds). Doing that on the main thread freezes
    /// the UI -- the student taps a track in Settings and the app stops
    /// responding until the player is ready.
    private let bgmQueue = DispatchQueue(label: "com.barexamdrills.bgm",
                                          qos: .userInitiated)

    /// Start (or resume) the background music.
    ///
    /// If the selected track differs from the one currently loaded, the
    /// player is rebuilt so the new track starts from the top.
    ///
    /// The player is PREPARED OFF THE MAIN THREAD and only handed back
    /// to the main thread to be played.
    func startBackgroundMusic() {
        guard Storage.isBackgroundMusicEnabled else { return }
        configureSession()
        bgmShouldPlay = true

        let track = Storage.selectedBGMTrack

        if bgmPlayer == nil || bgmCurrentTrack != track {
            // Drop any player for the old track before loading the new
            // one, so the two never overlap.
            bgmPlayer?.stop()
            bgmPlayer = nil
            bgmCurrentTrack = nil

            guard let url = Bundle.main.url(forResource: track.resourceName,
                                            withExtension: track.fileExtension) else {
                NSLog("[AudioFeedbackManager] \(track.resourceName).\(track.fileExtension) "
                      + "missing from the bundle")
                return
            }

            bgmQueue.async { [weak self] in
                do {
                    let player = try AVAudioPlayer(contentsOf: url)
                    player.numberOfLoops = -1      // loop forever
                    player.volume = 0.35
                    player.prepareToPlay()

                    DispatchQueue.main.async {
                        guard let self else { return }
                        // The student may have picked a different track
                        // (or turned the music off) while we were
                        // loading. Drop this player if so.
                        guard Storage.selectedBGMTrack == track else { return }
                        self.bgmPlayer = player
                        self.bgmCurrentTrack = track
                        if self.bgmShouldPlay {
                            player.play()
                        }
                    }
                } catch {
                    NSLog("[AudioFeedbackManager] bgm playback failed: \(error)")
                }
            }
            return
        }

        bgmPlayer?.play()
    }

    /// Pause the background music.
    func pauseBackgroundMusic() {
        bgmShouldPlay = false
        bgmPlayer?.pause()
    }

    /// Stop the background music and release the player.
    func stopBackgroundMusic() {
        bgmShouldPlay = false
        bgmPlayer?.stop()
        bgmPlayer = nil
        bgmCurrentTrack = nil
    }

    /// Switch to a different background-music track.
    ///
    /// The new track starts playing IMMEDIATELY so the student hears the
    /// choice right away, even if background music was previously off.
    func switchBackgroundMusic(to track: BGMTrack) {
        // Drop the current player so the new track starts from the top
        // rather than resuming mid-bar.
        stopBackgroundMusic()
        Storage.selectedBGMTrack = track
        startBackgroundMusic()
    }

    /// The track currently loaded into the background-music player.
    ///
    /// `nil` when no track is loaded. The player is prepared off the
    /// main thread, so this becomes non-nil shortly AFTER a switch is
    /// requested -- it is the honest answer to "is the music actually
    /// playing right now?".
    var loadedBGMTrack: BGMTrack? { bgmCurrentTrack }

    /// Apply the user's current background-music preference.
    func applyBackgroundMusicPreference() {
        if Storage.isBackgroundMusicEnabled {
            startBackgroundMusic()
        } else {
            stopBackgroundMusic()
        }
    }

    // MARK: - Helpers

    /// Get (or build) an `AVAudioPlayer` for a given resource.
    private func player(for url: URL, key: String) -> AVAudioPlayer? {
        if let existing = players[key] { return existing }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.enableRate = true
            player.prepareToPlay()
            players[key] = player
            return player
        } catch {
            NSLog("[AudioFeedbackManager] could not build player for \(key): \(error)")
            return nil
        }
    }
}
