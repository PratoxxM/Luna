import Foundation

/// Pure-Swift audio track selector prioritizing the release's `originalLanguage`
/// in highest audio fidelity (`TrueHD Atmos` > `DTS:X` > `TrueHD`/`DTS-HD MA`/`FLAC`/`LPCM` > lossy)
/// while excluding commentary tracks and supporting the per-title «Norsk tale» toggle.
public enum OriginalLanguageTrackSelector: Sendable {
    public static func preferredAudioLanguageCodes(
        forOriginalLanguage rawCode: String?,
        preferNorwegianAudio: Bool = false
    ) -> [String] {
        if preferNorwegianAudio {
            return ["nob", "nor", "no", "nb", "eng"]
        }
        guard let canonical = PlaybackTrackIntent.canonicalLanguageKey(rawCode),
              !canonical.isEmpty,
              canonical != "und" else {
            return ["nob", "nor", "no", "eng"]
        }
        var codes: [String] = [canonical]
        if let rawLower = rawCode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !rawLower.isEmpty,
           !codes.contains(rawLower) {
            codes.append(rawLower)
        }
        if canonical == "nob" {
            for alias in ["nor", "no", "nb"] where !codes.contains(alias) {
                codes.append(alias)
            }
        }
        if !codes.contains("eng") {
            codes.append("eng")
        }
        return codes
    }

    public static func containsNorwegianTrack(in tracks: [PlaybackAudioTrackDescriptor]) -> Bool {
        let nonCommentary = tracks.filter { !$0.isCommentary }
        let pool = nonCommentary.isEmpty ? tracks : nonCommentary
        return pool.contains {
            PlaybackTrackIntent.canonicalLanguageKey($0.language, fallbackName: $0.name) == "nob"
        }
    }

    public static func selectPreloadAudioStreamIndex(
        in sessionTracks: TvSessionTracks?,
        originalLanguage: String?,
        preferNorwegianAudio: Bool = false,
        effectiveSpeakerLayout: String? = nil,
        trackIntent: PlaybackTrackIntent? = nil
    ) -> Int32? {
        guard let sessionTracks,
              let audio = sessionTracks.audio,
              !audio.isEmpty else {
            return nil
        }
        let confidence = (sessionTracks.probeConfidence ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard confidence != "release_parser" else {
            return nil
        }
        let descriptors = audio.map(PlaybackAudioTrackDescriptor.init(sessionTrack:))
        let pickedID: Int?
        if let trackIntent, case .matching = trackIntent.audioIntent {
            pickedID = trackIntent.resolve(
                audioTracks: descriptors,
                currentActiveAudioID: nil,
                subtitleTracks: [],
                smartNordicRuleEnabled: false,
                effectiveSpeakerLayout: effectiveSpeakerLayout
            ).selectedAudioTrackID
        } else {
            pickedID = selectPreferredAudioTrack(
                in: descriptors,
                originalLanguage: originalLanguage,
                preferNorwegianAudio: preferNorwegianAudio,
                effectiveSpeakerLayout: effectiveSpeakerLayout
            )?.id
        }
        guard let pickedID, pickedID >= 0, let exact = Int32(exactly: pickedID) else {
            return nil
        }
        return exact
    }

    public static func selectPreferredAudioTrack(
        in tracks: [PlaybackAudioTrackDescriptor],
        originalLanguage: String?,
        preferNorwegianAudio: Bool = false,
        effectiveSpeakerLayout: String? = nil
    ) -> PlaybackAudioTrackDescriptor? {
        guard !tracks.isEmpty else { return nil }
        let nonCommentary = tracks.filter { !$0.isCommentary }
        let pool = nonCommentary.isEmpty ? tracks : nonCommentary

        if preferNorwegianAudio {
            let norwegianMatches = pool.filter {
                PlaybackTrackIntent.canonicalLanguageKey($0.language, fallbackName: $0.name) == "nob"
            }
            if let bestNo = norwegianMatches.max(by: {
                qualityScore($0, effectiveSpeakerLayout: effectiveSpeakerLayout)
                    < qualityScore($1, effectiveSpeakerLayout: effectiveSpeakerLayout)
            }) {
                return bestNo
            }
        }

        if let targetLang = PlaybackTrackIntent.canonicalLanguageKey(originalLanguage),
           targetLang != "und" {
            let originalMatches = pool.filter {
                PlaybackTrackIntent.canonicalLanguageKey($0.language, fallbackName: $0.name) == targetLang
            }
            if let bestOriginal = originalMatches.max(by: {
                qualityScore($0, effectiveSpeakerLayout: effectiveSpeakerLayout)
                    < qualityScore($1, effectiveSpeakerLayout: effectiveSpeakerLayout)
            }) {
                return bestOriginal
            }
        }

        return pool.max(by: {
            qualityScore($0, effectiveSpeakerLayout: effectiveSpeakerLayout)
                < qualityScore($1, effectiveSpeakerLayout: effectiveSpeakerLayout)
        })
    }

    public static func qualityScore(
        _ track: PlaybackAudioTrackDescriptor,
        effectiveSpeakerLayout: String? = nil
    ) -> Int {
        let codecLower = track.codec.lowercased()
        let nameLower = track.name.lowercased()
        let isTrueHD = codecLower.contains("truehd") || codecLower.contains("mlp") || nameLower.contains("truehd")
        let isDTSHDMA = codecLower.contains("dts-hd") || codecLower.contains("dtshd") || nameLower.contains("dts-hd ma") || nameLower.contains("dts-hd")
        let isLosslessPCM = codecLower.contains("flac") || codecLower.contains("pcm") || codecLower.contains("lpcm")
        let isEAC3 = codecLower.contains("eac3") || codecLower.contains("eac-3") || codecLower.contains("ec-3") || codecLower.contains("ddp") || codecLower.contains("dd+")
        let isDTS = codecLower.contains("dts") || codecLower.contains("dca")
        let isAC3 = !isEAC3 && (codecLower == "ac3" || codecLower.contains("ac-3"))
        let isAAC = codecLower.contains("aac")
        let isAtmos = track.isAtmos || nameLower.contains("atmos")
        let isDTSX = track.isDTSX || nameLower.contains("dts:x") || nameLower.contains("dtsx")
        let isLossless = isTrueHD || isDTSHDMA || isLosslessPCM
        let cleanLayout = (effectiveSpeakerLayout ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let is512Layout = (cleanLayout == "5.1.2" || cleanLayout == "512")

        var score: Int
        if is512Layout {
            // Stua (5.1.2 without physical rear surrounds): prioritize object audio (which AetherEngine
            // adapts directly to .l512) and dedicated 5.1 mixes ahead of raw non-object 7.1 tracks.
            if isAtmos && isTrueHD {
                score = 1000
            } else if isDTSX {
                score = 950
            } else if isAtmos {
                score = 880
            } else if isLossless && (track.channels == 5 || track.channels == 6) {
                score = 840
            } else if isEAC3 && (track.channels == 5 || track.channels == 6) {
                score = 760
            } else if isLossless && track.channels >= 7 {
                score = 680
            } else if isLossless {
                score = 600
            } else if isEAC3 && track.channels >= 7 {
                score = 580
            } else if isDTS && track.channels <= 6 {
                score = 500
            } else if isDTS {
                score = 460
            } else if isEAC3 {
                score = 420
            } else if isAC3 {
                score = 400
            } else if isAAC {
                score = 300
            } else {
                score = 200
            }
        } else {
            // Kjellerstua (7.1.4) / default: TrueHD Atmos > DTS:X > 7.1 Lossless > DD+ Atmos > 5.1 Lossless > DD+
            if isAtmos && isTrueHD {
                score = 1000
            } else if isDTSX {
                score = 950
            } else if isLossless && track.channels >= 7 {
                score = 900
            } else if isAtmos {
                score = 850
            } else if isLossless {
                score = 800
            } else if isEAC3 {
                score = 600
            } else if isDTS {
                score = 500
            } else if isAC3 {
                score = 400
            } else if isAAC {
                score = 300
            } else {
                score = 200
            }
        }

        let safeChannels = min(16, max(0, track.channels))
        score += safeChannels * 10
        if track.isDefault {
            score += 4
        }
        return score
    }
}
