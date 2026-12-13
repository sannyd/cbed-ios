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

    private init() {}

    // MARK: - Session

    /// Configure the shared audio session.
    ///
    /// `.ambient` means the app respects the ringer switch and never
    /// interrupts other audio. `.mixWithOthers` lets the user's music
    /// keep playing underneath.
    func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient,
                                    mode: .default,
                                    options: [.mixWithOthers])
            try session.setActive(true, options: [])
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

    /// Start (or resume) the ambient study loop.
    func startBackgroundMusic() {
        guard Storage.isBackgroundMusicEnabled else { return }
        configureSession()

        if bgmPlayer == nil {
            guard let url = Bundle.main.url(forResource: "bgm_focus",
                                            withExtension: "m4a") else {
                NSLog("[AudioFeedbackManager] bgm_focus.m4a missing from the bundle")
                return
            }
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.numberOfLoops = -1      // loop forever
                player.volume = 0.35
                player.prepareToPlay()
                bgmPlayer = player
            } catch {
                NSLog("[AudioFeedbackManager] bgm playback failed: \(error)")
                return
            }
        }

        bgmPlayer?.play()
    }

    /// Pause the ambient study loop.
    func pauseBackgroundMusic() {
        bgmPlayer?.pause()
    }

    /// Stop the ambient study loop and release the player.
    func stopBackgroundMusic() {
        bgmPlayer?.stop()
        bgmPlayer = nil
    }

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
