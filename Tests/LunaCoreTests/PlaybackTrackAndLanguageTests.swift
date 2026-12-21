import Foundation
import LunaEngineCore
import XCTest
@testable import LunaCore

final class PlaybackTrackAndLanguageTests: XCTestCase {
    // MARK: - SmartTrackRuleEngine & OriginalLanguageTrackSelector

    func testSmartTrackRuleEngineNordicRulesWordBoundariesAndISO639Aliases() {
        let norAudio = SmartTrackDescriptor(id: 1, name: "Norsk 5.1", codec: "eac3", language: "nob")
        let fullNo = SmartTrackDescriptor(id: 10, name: "Norsk Bokmål", codec: "srt", language: "nob")
        let fullEn = SmartTrackDescriptor(id: 11, name: "English", codec: "srt", language: "eng")
        let forcedByName = SmartTrackDescriptor(id: 12, name: "Norsk Tvungen", codec: "srt", language: "nob")
        let forcedByFlag = SmartTrackDescriptor(id: 13, name: "Norwegian", codec: "pgs", language: "nor", isForced: true)

        XCTAssertEqual(SmartTrackRuleEngine.evaluate(activeAudio: norAudio, subtitleTracks: [fullNo, fullEn]), .clearSubtitles)
        XCTAssertEqual(SmartTrackRuleEngine.evaluate(activeAudio: norAudio, subtitleTracks: [fullNo, forcedByName]), .selectTrack(12))
        XCTAssertEqual(SmartTrackRuleEngine.evaluate(activeAudio: norAudio, subtitleTracks: [fullNo, forcedByFlag]), .selectTrack(13))

        let engAudio = SmartTrackDescriptor(id: 1, name: "English Atmos", codec: "truehd", language: "eng")
        let sdhNo = SmartTrackDescriptor(id: 21, name: "Norwegian SDH", codec: "srt", language: "nob", isHearingImpaired: true)
        let bitmapNo = SmartTrackDescriptor(id: 22, name: "Norwegian PGS", codec: "hdmv_pgs_subtitle", language: "nob")
        let commentaryNo = SmartTrackDescriptor(id: 23, name: "Norwegian Commentary", codec: "srt", language: "nob", isCommentary: true)
        let cleanTextNo = SmartTrackDescriptor(id: 24, name: "Norsk (Bokmål)", codec: "subrip", language: "nb")

        XCTAssertEqual(
            SmartTrackRuleEngine.evaluate(activeAudio: engAudio, subtitleTracks: [forcedByFlag, sdhNo, bitmapNo, commentaryNo, cleanTextNo]),
            .selectTrack(24)
        )
        // Full English beats forced Norwegian when full Norwegian is absent
        XCTAssertEqual(SmartTrackRuleEngine.evaluate(activeAudio: engAudio, subtitleTracks: [forcedByFlag, fullEn]), .selectTrack(11))

        let jpnAudio = SmartTrackDescriptor(id: 1, name: "Japanese", codec: "flac", language: "jpn")
        let commentaryEn = SmartTrackDescriptor(id: 30, name: "Director Commentary", codec: "srt", language: "eng", isCommentary: true)
        XCTAssertEqual(SmartTrackRuleEngine.evaluate(activeAudio: jpnAudio, subtitleTracks: [commentaryEn, fullEn]), .selectTrack(11))

        // Word boundaries & BCP-47 / ISO 639-1/2 normalization
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage("nb-NO"), "nob")
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage("nn_NO"), "nob")
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage(nil, fallbackName: "Norwegian Bokmål"), "nob")
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage("en-US"), "eng")
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage("sv-SE"), "swe")
        XCTAssertEqual(SmartTrackRuleEngine.normalizeLanguage("da-DK"), "dan")

        XCTAssertFalse(SmartTrackRuleEngine.isTrackForced(SmartTrackDescriptor(id: 40, name: "Reinforced Dialogue", codec: "srt", language: "eng")))
        XCTAssertFalse(SmartTrackRuleEngine.isTrackForced(SmartTrackDescriptor(id: 41, name: "Norwegian (Non-Forced)", codec: "srt", language: "nob")))
        XCTAssertFalse(SmartTrackRuleEngine.isTrackForced(SmartTrackDescriptor(id: 42, name: "Norsk ikke tvungen", codec: "srt", language: "nob")))
        XCTAssertTrue(SmartTrackRuleEngine.isTrackForced(SmartTrackDescriptor(id: 43, name: "Norwegian Forced", codec: "srt", language: "nob")))

        XCTAssertFalse(SmartTrackRuleEngine.isNameSDH("Accent English"))
        XCTAssertFalse(SmartTrackRuleEngine.isNameSDH("Occitan"))
        XCTAssertTrue(SmartTrackRuleEngine.isNameSDH("English [CC]"))
        XCTAssertTrue(SmartTrackRuleEngine.isNameSDH("Norsk (SDH)"))

        let fra = SmartTrackDescriptor(id: 1, name: "Français", codec: "srt", language: "fra")
        let ger = SmartTrackDescriptor(id: 2, name: "Deutsch", codec: "srt", language: "ger")
        let zho = SmartTrackDescriptor(id: 3, name: "Chinese", codec: "srt", language: "chi")
        XCTAssertEqual(SmartTrackRuleEngine.selectBestSubtitleID(forLanguage: "fre", in: [fra, fullEn]), 1)
        XCTAssertEqual(SmartTrackRuleEngine.selectBestSubtitleID(forLanguage: "deu", in: [ger, fullEn]), 2)
        XCTAssertEqual(SmartTrackRuleEngine.selectBestSubtitleID(forLanguage: "zh-CN", in: [zho, fullEn]), 3)
    }

    func testOriginalLanguageTrackSelectorCodecRankingAndCommentaryExclusion() {
        let tracks = [
            PlaybackAudioTrackDescriptor(id: 0, name: "Norsk 5.1", codec: "eac3", language: "nob", channels: 6, isDefault: true),
            PlaybackAudioTrackDescriptor(id: 1, name: "Japanese Commentary", codec: "truehd", language: "ja", channels: 2, isCommentary: true),
            PlaybackAudioTrackDescriptor(id: 2, name: "Japanese AAC", codec: "aac", language: "jpn", channels: 2),
            PlaybackAudioTrackDescriptor(id: 3, name: "Japanese TrueHD Atmos", codec: "truehd", language: "ja-JP", channels: 8, isAtmos: true),
            PlaybackAudioTrackDescriptor(id: 4, name: "English DTS-HD MA", codec: "dts-hd", language: "eng", channels: 8),
        ]
        XCTAssertTrue(OriginalLanguageTrackSelector.containsNorwegianTrack(in: tracks))
        XCTAssertEqual(OriginalLanguageTrackSelector.selectPreferredAudioTrack(in: tracks, originalLanguage: "ja", preferNorwegianAudio: false)?.id, 3)
        XCTAssertEqual(OriginalLanguageTrackSelector.selectPreferredAudioTrack(in: tracks, originalLanguage: "ja", preferNorwegianAudio: true)?.id, 0)
        XCTAssertEqual(OriginalLanguageTrackSelector.selectPreferredAudioTrack(in: tracks, originalLanguage: "ko", preferNorwegianAudio: false)?.id, 3)
        XCTAssertEqual(OriginalLanguageTrackSelector.preferredAudioLanguageCodes(forOriginalLanguage: "ja", preferNorwegianAudio: false), ["jpn", "ja", "eng"])
        XCTAssertEqual(OriginalLanguageTrackSelector.preferredAudioLanguageCodes(forOriginalLanguage: "ja", preferNorwegianAudio: true), ["nob", "nor", "no", "nb", "eng"])

        let dtsXvsEac3 = [
            PlaybackAudioTrackDescriptor(id: 1, name: "English EAC3", codec: "eac3", language: "eng", channels: 6),
            PlaybackAudioTrackDescriptor(id: 2, name: "English DTS:X", codec: "dts", language: "eng", channels: 8, isDTSX: true),
        ]
        XCTAssertEqual(OriginalLanguageTrackSelector.selectPreferredAudioTrack(in: dtsXvsEac3, originalLanguage: "en")?.id, 2)

        let commentaryOnly = [
            PlaybackAudioTrackDescriptor(id: 7, name: "Director Commentary", codec: "aac", language: "eng", channels: 2, isCommentary: true)
        ]
        XCTAssertFalse(OriginalLanguageTrackSelector.containsNorwegianTrack(in: commentaryOnly))
        XCTAssertEqual(OriginalLanguageTrackSelector.selectPreferredAudioTrack(in: commentaryOnly, originalLanguage: "eng")?.id, 7)
    }

    func testOriginalLanguageTrackSelectorRoomLayout512Vs714Ranking() {
        let truehdAtmos = PlaybackAudioTrackDescriptor(id: 1, name: "English TrueHD Atmos", codec: "truehd", language: "eng", channels: 8, isAtmos: true)
        let dtsX = PlaybackAudioTrackDescriptor(id: 2, name: "English DTS:X", codec: "dts-hd", language: "eng", channels: 8, isDTSX: true)
        let lossless71 = PlaybackAudioTrackDescriptor(id: 3, name: "English DTS-HD MA 7.1", codec: "dts-hd", language: "eng", channels: 8)
        let ddpAtmos = PlaybackAudioTrackDescriptor(id: 4, name: "English DD+ Atmos", codec: "eac3", language: "eng", channels: 6, isAtmos: true)
        let lossless51 = PlaybackAudioTrackDescriptor(id: 5, name: "English FLAC 5.1", codec: "flac", language: "eng", channels: 6)
        let ddp51 = PlaybackAudioTrackDescriptor(id: 6, name: "English DD+ 5.1", codec: "eac3", language: "eng", channels: 6)
        let ddp71 = PlaybackAudioTrackDescriptor(id: 7, name: "English DD+ 7.1", codec: "eac3", language: "eng", channels: 8)
        let lossless20 = PlaybackAudioTrackDescriptor(id: 8, name: "English FLAC 2.0", codec: "flac", language: "eng", channels: 2)

        // Stua (5.1.2 without physical rear speakers): object audio & 5.1 mixes beat raw non-object 7.1
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreferredAudioTrack(
                in: [lossless71, ddpAtmos], originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            )?.id,
            4
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreferredAudioTrack(
                in: [lossless71, lossless51], originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            )?.id,
            5
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreferredAudioTrack(
                in: [lossless71, ddp51], originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            )?.id,
            6
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreferredAudioTrack(
                in: [ddpAtmos, truehdAtmos, dtsX], originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            )?.id,
            1
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreferredAudioTrack(
                in: [lossless20, ddp71], originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            )?.id,
            7
        )

        // Kjellerstua (7.1.4): TrueHD Atmos > DTS:X > 7.1 Lossless > DD+ Atmos > 5.1 Lossless > DD+ 7.1 > DD+ 5.1
        let ranked714 = [ddp51, ddp71, lossless51, ddpAtmos, lossless71, dtsX, truehdAtmos].sorted {
            OriginalLanguageTrackSelector.qualityScore($0, effectiveSpeakerLayout: "7.1.4")
                > OriginalLanguageTrackSelector.qualityScore($1, effectiveSpeakerLayout: "7.1.4")
        }
        XCTAssertEqual(ranked714.map(\.id), [1, 2, 3, 4, 5, 7, 6])
    }

    func testPreloadAudioStreamIndexSelectionAndRoomRanking() {
        let probedTracks = TvSessionTracks(
            probeConfidence: "cached_ffprobe",
            audio: [
                TvSessionAudioTrack(streamIndex: 1, codec: "aac", profile: "LC", channels: 2, language: "eng", displayTitle: "Director Commentary", isDefault: true),
                TvSessionAudioTrack(streamIndex: 2, codec: "dts", profile: "DTS-HD MA", channels: 8, language: "jpn", displayTitle: "Japanese 7.1"),
                TvSessionAudioTrack(streamIndex: 3, codec: "truehd", profile: "TrueHD Atmos", spatialFormat: "DolbyAtmos", channels: 8, language: "ja-JP", displayTitle: "Japanese Atmos"),
                TvSessionAudioTrack(streamIndex: 4, codec: "eac3", profile: "DD+", channels: 6, language: "nob", displayTitle: "Norsk 5.1"),
                TvSessionAudioTrack(streamIndex: 5, codec: "eac3", profile: "DD+ Atmos", spatialFormat: "DolbyAtmos", channels: 6, language: "jpn", displayTitle: "Japanese DD+ Atmos"),
            ]
        )

        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
                in: probedTracks, originalLanguage: "ja", preferNorwegianAudio: false, effectiveSpeakerLayout: "7.1.4"
            ),
            3
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
                in: probedTracks, originalLanguage: "ja", preferNorwegianAudio: true, effectiveSpeakerLayout: "7.1.4"
            ),
            4
        )

        // Room layout parity: Stua (5.1.2) prefers DD+ Atmos over non-object 7.1 DTS-HD MA; Kjellerstua (7.1.4) prefers 7.1 DTS-HD MA
        let roomComparisonTracks = TvSessionTracks(
            probeConfidence: "cached_ffprobe",
            audio: [
                TvSessionAudioTrack(streamIndex: 2, codec: "dts", profile: "DTS-HD MA", channels: 8, language: "eng", displayTitle: "English 7.1"),
                TvSessionAudioTrack(streamIndex: 5, codec: "eac3", spatialFormat: "DolbyAtmos", channels: 6, language: "eng", displayTitle: "English Atmos"),
            ]
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
                in: roomComparisonTracks, originalLanguage: "eng", effectiveSpeakerLayout: "5.1.2"
            ),
            5
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
                in: roomComparisonTracks, originalLanguage: "eng", effectiveSpeakerLayout: "7.1.4"
            ),
            2
        )

        // Explicit PlaybackTrackIntent overrides original-language preference during switch/failover
        let explicitIntent = PlaybackTrackIntent(
            audioIntent: .matching(languageCode: "nob", isCommentary: false, prefersObjectAudio: false, preferredChannels: 6),
            subtitleIntent: .automatic
        )
        XCTAssertEqual(
            OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(
                in: probedTracks, originalLanguage: "ja", effectiveSpeakerLayout: "7.1.4", trackIntent: explicitIntent
            ),
            4
        )

        // Unprobed release_parser tracks and empty audio lists return nil
        let syntheticTracks = TvSessionTracks(probeConfidence: "release_parser", audio: probedTracks.audio)
        XCTAssertNil(OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(in: syntheticTracks, originalLanguage: "ja"))
        XCTAssertNil(OriginalLanguageTrackSelector.selectPreloadAudioStreamIndex(in: TvSessionTracks(probeConfidence: "cached_ffprobe", audio: []), originalLanguage: "ja"))
    }

    // MARK: - PlaybackTrackIntent, Sync Timing, HDR Presets, QuickPanel Tabs & Cue Index

    func testPlaybackTrackIntentSyncTimingHDRPresetsQuickPanelAndSubtitleCueIndex() {
        let mkvAAudio = [
            PlaybackAudioTrackDescriptor(id: 0, name: "English", codec: "eac3", language: "eng", channels: 6),
            PlaybackAudioTrackDescriptor(id: 1, name: "Japanese", codec: "dts-hd", language: "jpn", channels: 6),
        ]
        let mkvASubs = [
            SmartTrackDescriptor(id: 10, name: "Norsk", codec: "srt", language: "nob"),
            SmartTrackDescriptor(id: 11, name: "Norsk (Tvungen)", codec: "srt", language: "nob", isForced: true),
        ]
        let intent = PlaybackTrackIntent.capture(
            audioTracks: mkvAAudio, activeAudioTrackID: 1, subtitleTracks: mkvASubs, activeSubtitleTrackID: 11,
            userManuallySelectedSubtitle: true, subtitleDelayMs: 150, audioDelayMs: -75
        )
        let mkvBAudio = [
            PlaybackAudioTrackDescriptor(id: 5, name: "Commentary", codec: "aac", language: "ja", channels: 2, isCommentary: true),
            PlaybackAudioTrackDescriptor(id: 7, name: "Japanese Lossless", codec: "flac", language: "ja-JP", channels: 6),
        ]
        let mkvBSubs = [
            SmartTrackDescriptor(id: 21, name: "Norwegian Full", codec: "srt", language: "no"),
            SmartTrackDescriptor(id: 22, name: "Norwegian Forced", codec: "srt", language: "nor", isForced: true),
        ]
        let resolved = intent.resolve(audioTracks: mkvBAudio, currentActiveAudioID: 5, subtitleTracks: mkvBSubs, smartNordicRuleEnabled: true)
        XCTAssertEqual(resolved.selectedAudioTrackID, 7)
        XCTAssertEqual(resolved.subtitleResolution, .select(22))
        XCTAssertTrue(resolved.preserveManualSubtitleLock)

        // Explicit off & extreme Int.max/Int.min channel count safety
        let offIntent = PlaybackTrackIntent.capture(audioTracks: mkvAAudio, activeAudioTrackID: 0, subtitleTracks: mkvASubs, activeSubtitleTrackID: nil, userManuallySelectedSubtitle: true, subtitleDelayMs: 0, audioDelayMs: 0)
        XCTAssertEqual(offIntent.resolve(audioTracks: mkvAAudio, currentActiveAudioID: 0, subtitleTracks: mkvBSubs, smartNordicRuleEnabled: true).subtitleResolution, .clear)

        let extremeIntent = PlaybackTrackIntent(audioIntent: .matching(languageCode: "eng", isCommentary: false, prefersObjectAudio: false, preferredChannels: 6), subtitleIntent: .automatic)
        let extremeTracks = [PlaybackAudioTrackDescriptor(id: 1, language: "eng", channels: Int.max), PlaybackAudioTrackDescriptor(id: 2, language: "eng", channels: 6), PlaybackAudioTrackDescriptor(id: 3, language: "eng", channels: Int.min)]
        XCTAssertEqual(extremeIntent.resolve(audioTracks: extremeTracks, currentActiveAudioID: nil, subtitleTracks: [], smartNordicRuleEnabled: false).selectedAudioTrackID, 2)

        // Sync timing arithmetic & overflow clamps
        XCTAssertEqual(PlaybackSyncTimingPolicy.formatSignedDelayMs(0), "0 ms")
        XCTAssertEqual(PlaybackSyncTimingPolicy.formatSignedDelayMs(150), "+150 ms")
        XCTAssertEqual(PlaybackSyncTimingPolicy.formatSignedDelayMs(-50), "−50 ms")
        XCTAssertEqual(PlaybackSyncTimingPolicy.formatSignedDelayMs(Int.min), "−9223372036854775808 ms")
        XCTAssertEqual(PlaybackSyncTimingPolicy.stepSubtitleDelayMs(from: Int.max, deltaMs: Int.max), 10_000)
        XCTAssertEqual(PlaybackSyncTimingPolicy.stepSubtitleDelayMs(from: Int.min, deltaMs: Int.min), -5_000)
        XCTAssertEqual(PlaybackSyncTimingPolicy.stepAudioDelayMs(from: Int.max, deltaMs: Int.max), 2_000)
        XCTAssertEqual(PlaybackSyncTimingPolicy.stepAudioDelayMs(from: Int.min, deltaMs: Int.min), -2_000)

        // Warm Kveldslys RGB < 1.0 peak, calibrated SDR/HDR10/Dolby Vision luminance & QuickPanel tabs
        XCTAssertEqual(SubtitleDynamicRangeMode.sdr.luminanceScale, 1.00, accuracy: 0.0001)
        XCTAssertEqual(SubtitleDynamicRangeMode.hdr10.luminanceScale, 0.88, accuracy: 0.0001)
        XCTAssertEqual(SubtitleDynamicRangeMode.dolbyVision.luminanceScale, 0.78, accuracy: 0.0001)

        var previousRed = 1.0
        for preset in HDRSubtitlePreset.allCases {
            let rgb = preset.rgbComponents
            XCTAssertTrue(rgb.r < 1.0 && rgb.r >= rgb.g && rgb.g >= rgb.b && rgb.r < previousRed)
            previousRed = rgb.r

            let sdr = preset.paperWhiteComponents(for: .sdr)
            let hdr10 = preset.paperWhiteComponents(for: .hdr10)
            let dv = preset.paperWhiteComponents(for: .dolbyVision)
            XCTAssertEqual(sdr.r, rgb.r, accuracy: 0.0001)
            XCTAssertEqual(hdr10.r, rgb.r * 0.88, accuracy: 0.0001)
            XCTAssertEqual(dv.r, rgb.r * 0.78, accuracy: 0.0001)
            XCTAssertEqual(preset.paperWhiteComponents(for: .hdr10).r, hdr10.r, accuracy: 0.0001)
            XCTAssertTrue(dv.r < hdr10.r && hdr10.r < sdr.r)
            XCTAssertTrue(dv.g < hdr10.g && hdr10.g < sdr.g)
            XCTAssertTrue(dv.b < hdr10.b && hdr10.b < sdr.b)
            XCTAssertTrue(dv.r >= dv.g && dv.g >= dv.b && dv.b > 0)
        }
        XCTAssertEqual(PlayerQuickPanelTab.source.panelHeaderTitle, "Velg utgave")
        XCTAssertEqual(PlayerQuickPanelTab.visibleTabs, [.subtitles, .audio, .source, .picture])
        XCTAssertNil(PlayerQuickPanelTab.picture.adjacentTab(direction: .right))
        XCTAssertTrue(PlayerQuickPanelTab.isHorizontalPillFocusID("sub-kveldslys-warm_75"))
        XCTAssertTrue(PlayerQuickPanelTab.isHorizontalPillFocusID("aud-mode-reference"))
        XCTAssertTrue(PlayerQuickPanelTab.isHorizontalPillFocusID("pic-hud-true"))
        XCTAssertFalse(PlayerQuickPanelTab.isHorizontalPillFocusID("sub-off"))

        // SubtitleCueIndex overlapping ASS sign + unsorted + invalid spans + forward/backward jumps
        struct Cue { let id: Int; let start: Double; let end: Double }
        var cues: [Cue] = [
            Cue(id: 0, start: 15.0, end: 17.0),
            Cue(id: 1, start: 10.0, end: 25.0),
            Cue(id: 2, start: .nan, end: 5.0),
            Cue(id: 3, start: 5.0, end: 5.0),
            Cue(id: 4, start: 17.0, end: 19.5),
        ]
        for i in 0..<40 {
            let base = 30.0 + Double(i) * 2.0
            cues.append(Cue(id: 5 + i, start: base, end: base + 1.5))
        }
        var cueIndex = SubtitleCueIndex(cues, startTime: \.start, endTime: \.end)
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: .nan), [])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 10.0), [1])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 15.0), [0, 1])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 17.0), [1, 4])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 20.0), [1])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 100.5), [40])
        XCTAssertEqual(cueIndex.activeOriginalIndices(at: 16.0), [0, 1])
    }

    // MARK: - PlaybackSubtitleSyncActionPolicy, PlaybackPreferenceStore & PlaybackSessionPolicy

    func testEmbeddedSubtitleTrackMatchingPreferenceStoreConcurrencyAndSessionPolicy() async throws {
        let extOld = TvExternalSubtitle(id: "sub-1", url: "/sub/1.srt", language: "eng", name: "English")
        let extNew = TvExternalSubtitle(id: "sub-2", url: "/sub/2.srt", language: "nob", name: "Norsk", isDefault: true)
        let mergedExt = PlaybackSubtitleSyncActionPolicy.mergedExternalSubtitles(
            existing: [extOld],
            response: TvSubtitleSearchAttachResponse(sessionId: "s1", attached: true, status: "attached", subtitle: extNew, externalSubtitles: [extNew])
        )
        XCTAssertEqual(mergedExt.count, 2)
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.preferredSearchLanguages(originalLanguage: "ja"), ["nob", "nor", "no", "eng", "jpn"])

        let externalTrack = SmartTrackDescriptor(id: 5, name: "Norsk", codec: "srt", language: "nob", isExternal: true)
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.matchingExternalSubtitle(for: externalTrack, in: mergedExt)?.id, "sub-2")
        XCTAssertNil(PlaybackSubtitleSyncActionPolicy.matchingExternalSubtitle(for: SmartTrackDescriptor(id: 0, name: "Norsk", codec: "subrip", language: "nob", isExternal: false), in: mergedExt))

        // 3-track ordinal collision & global stream-indexed embedded track matching
        let threeEmbeddedSameLang = [
            TvSessionEmbeddedSubtitleTrack(streamIndex: 2, codec: "subrip", language: "eng", displayTitle: "English SDH"),
            TvSessionEmbeddedSubtitleTrack(streamIndex: 3, codec: "subrip", language: "eng", displayTitle: "English Commentary"),
            TvSessionEmbeddedSubtitleTrack(streamIndex: 4, codec: "subrip", language: "eng", displayTitle: "English Forced"),
        ]
        let ordinalDescs = [
            SmartTrackDescriptor(id: 0, name: "English SDH", codec: "subrip", language: "eng", isExternal: false),
            SmartTrackDescriptor(id: 1, name: "English Commentary", codec: "subrip", language: "eng", isExternal: false),
            SmartTrackDescriptor(id: 2, name: "English Forced", codec: "subrip", language: "eng", isExternal: false),
        ]
        XCTAssertEqual(
            PlaybackSubtitleSyncActionPolicy.resolvedEmbeddedTrackIndex(for: ordinalDescs[2], embeddedSubtitles: threeEmbeddedSameLang, allDescriptors: ordinalDescs),
            4
        )
        let globalDescs = [
            SmartTrackDescriptor(id: 2, name: "English SDH", codec: "subrip", language: "eng", isExternal: false),
            SmartTrackDescriptor(id: 3, name: "English Commentary", codec: "subrip", language: "eng", isExternal: false),
            SmartTrackDescriptor(id: 4, name: "English Forced", codec: "subrip", language: "eng", isExternal: false),
        ]
        XCTAssertEqual(
            PlaybackSubtitleSyncActionPolicy.resolvedEmbeddedTrackIndex(for: globalDescs[2], embeddedSubtitles: threeEmbeddedSameLang, allDescriptors: globalDescs),
            4
        )
        XCTAssertEqual(PlaybackSubtitleSyncActionPolicy.friendlyAlignReasonMessage("invalid_extracted_srt"), "Kunne ikke lese innebygd undertekst")

        // PlaybackPreferenceStore clamping, explicit 0 reset & 24-task concurrency
        let suite = "luna.v1.test.prefstore.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = PlaybackPreferenceStore(suiteName: suite)
        store.setSubtitleDelayMs(15_000, forCandidateId: "cand-a")
        XCTAssertEqual(store.subtitleDelayMs(forCandidateId: "cand-a"), 10_000)
        store.setSubtitleDelayMs(0, forCandidateId: "cand-a")
        XCTAssertTrue(store.hasStoredSubtitleDelay(forCandidateId: "cand-a"))
        XCTAssertEqual(PlaybackSessionPolicy.resolvedInitialSubtitleDelayMs(candidateId: "cand-a", sessionDelayMs: 350, preferenceStore: store), 0)
        XCTAssertEqual(PlaybackSessionPolicy.resolvedInitialSubtitleDelayMs(candidateId: "cand-unseen", sessionDelayMs: 250, preferenceStore: store), 250)

        await withTaskGroup(of: Void.self) { group in
            for idx in 0..<24 {
                group.addTask {
                    store.setPreferNorwegianAudio(idx.isMultiple(of: 2), forItemId: "movie:tmdb:\(idx)")
                    store.setSubtitleDelayMs(idx * 50, forCandidateId: "cand-\(idx)")
                    _ = store.preferNorwegianAudio(forItemId: "movie:tmdb:\(idx)")
                    _ = store.subtitleDelayMs(forCandidateId: "cand-\(idx)")
                }
            }
        }
        XCTAssertTrue(store.preferNorwegianAudio(forItemId: "movie:tmdb:4"))
        XCTAssertEqual(store.subtitleDelayMs(forCandidateId: "cand-10"), 500)

        // LRU cap evicts oldest entries while promoting updated entries and sweeping legacy keys
        let lruSuite = "luna.v1.test.prefstore.lru.\(UUID().uuidString)"
        let lruDefaults = try XCTUnwrap(UserDefaults(suiteName: lruSuite))
        defer { lruDefaults.removePersistentDomain(forName: lruSuite) }
        lruDefaults.set(450, forKey: "\(SideloadSafeStorage.candidateSubtitleDelayPrefix)cand-legacy")
        let boundedStore = PlaybackPreferenceStore(suiteName: lruSuite, maxSubtitleDelayEntries: 3)
        boundedStore.setSubtitleDelayMs(100, forCandidateId: "cand-1")
        boundedStore.setSubtitleDelayMs(200, forCandidateId: "cand-2")
        XCTAssertTrue(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-legacy"))
        boundedStore.setSubtitleDelayMs(150, forCandidateId: "cand-1") // promote cand-1 to MRU
        boundedStore.setSubtitleDelayMs(300, forCandidateId: "cand-3")
        XCTAssertFalse(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-legacy"))
        boundedStore.setSubtitleDelayMs(250, forCandidateId: "cand-2") // promote cand-2 to MRU
        boundedStore.setSubtitleDelayMs(400, forCandidateId: "cand-4")
        XCTAssertFalse(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-1"))
        XCTAssertTrue(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-2"))
        XCTAssertTrue(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-3"))
        XCTAssertTrue(boundedStore.hasStoredSubtitleDelay(forCandidateId: "cand-4"))
        XCTAssertEqual(lruDefaults.stringArray(forKey: SideloadSafeStorage.candidateSubtitleDelayIndexKey), ["cand-3", "cand-2", "cand-4"])

        let chapters = [PlaybackChapter(id: "c1", index: 0, title: "Rulletekst", startSeconds: 5000, endSeconds: 5300, kind: .credits)]
        XCTAssertTrue(PlaybackSessionPolicy.isPlaybackCompleted(positionSeconds: 5100, durationSeconds: 5400, playbackEnded: false, chapters: chapters))
        XCTAssertEqual(PlaybackSessionPolicy.inferredMediaType(sessionMediaType: nil, requestItemId: "episode:tmdb:1:s1:e1", requestSeason: 1, requestEpisode: 1), "episode")
    }

    // MARK: - ComfortPreferences, UpscaleLoadPolicy & Audio Shaping Parameters

    @MainActor
    func testComfortPreferencesSyncNilPreservationTierGatingAndAudioShaping() throws {
        let suite = "luna.v1.test.comfort.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(HardwareProfilePreset.dvFel714.defaultRoomName, "Kjellerstua")
        XCTAssertEqual(HardwareProfilePreset.hdr10512.defaultRoomName, "Stua")
        XCTAssertEqual(SubtitleFontSizePreset.fromScale(1.2).pointSizeValue, 50)
        XCTAssertEqual(UpscaleLoadPolicy.resolve(lowResMode: .off, upscalesFullHDVideo: false), UpscaleLoadPolicy(upscalesLowResolutionVideo: false, scaler: .automatic, upscalesFullHDVideo: false))
        XCTAssertEqual(UpscaleLoadPolicy.resolve(lowResMode: .off, upscalesFullHDVideo: true), UpscaleLoadPolicy(upscalesLowResolutionVideo: false, scaler: .automatic, upscalesFullHDVideo: false))
        XCTAssertEqual(UpscaleLoadPolicy.resolve(lowResMode: .auto, upscalesFullHDVideo: false), UpscaleLoadPolicy(upscalesLowResolutionVideo: true, scaler: .automatic, upscalesFullHDVideo: true))
        XCTAssertEqual(UpscaleLoadPolicy.resolve(lowResMode: .animeLineArt, upscalesFullHDVideo: true), UpscaleLoadPolicy(upscalesLowResolutionVideo: true, scaler: .lineArt, upscalesFullHDVideo: false))

        XCTAssertEqual(SkipStepPreset.allCases.map(\.rawValue), [10, 15, 30])
        XCTAssertEqual(SkipStepPreset.defaultPreset, .ten)
        XCTAssertEqual(SkipStepPreset.thirty.stepSeconds, 30)
        XCTAssertEqual(SkipStepPreset.fifteen.displayTitle, "15 sek")
        XCTAssertEqual(SubtitlePlacementMode.defaultMode, .standard)
        XCTAssertEqual(SubtitlePlacementMode.fromStored("cinema_low"), .cinemaLow)
        XCTAssertEqual(SubtitlePlacementMode.cinemaLow.displayTitle, "Lavt i kinofelt")

        defaults.set("7.1", forKey: SideloadSafeStorage.speakerLayoutOverrideKey)
        defaults.set(false, forKey: SideloadSafeStorage.fullHDUpscaleEnabledKey)
        let a19Comfort = ComfortPreferences(defaults: defaults)
        XCTAssertEqual(a19Comfort.lowResUpscaleMode, .auto)
        XCTAssertTrue(a19Comfort.upscalesFullHDVideo)
        XCTAssertEqual(a19Comfort.skipStep, .ten)
        XCTAssertEqual(a19Comfort.subtitlePlacement, .standard)
        XCTAssertFalse(a19Comfort.hideEpisodeSpoilers)
        XCTAssertEqual(a19Comfort.speakerLayoutOverride, .auto)
        XCTAssertNil(a19Comfort.toDeviceOverrides().lowResUpscaleMode)
        XCTAssertTrue(a19Comfort.toDeviceOverrides().upscalesFullHDVideo == true)

        var syncCalls: [TvDeviceOverrides] = []
        a19Comfort.onSyncRequested = { syncCalls.append($0) }

        // Adopting nil or false upscale fields preserves A19 defaults & locked Lanczos without sync echo
        a19Comfort.adoptServerOverrides(
            TvDeviceOverrides(
                lowResUpscaleMode: nil,
                upscalesFullHDVideo: false,
                menuDisplayMode: "hdr_60hz_qms",
                audioEnhancement: "dialogue_lift",
                showNerdHUD: true,
                recognizesBitmapSubtitleText: true
            )
        )
        XCTAssertTrue(syncCalls.isEmpty)
        XCTAssertEqual(a19Comfort.lowResUpscaleMode, .auto)
        XCTAssertTrue(a19Comfort.upscalesFullHDVideo)
        XCTAssertEqual(a19Comfort.menuDisplayMode, .preserveHDR60HzQMS)
        XCTAssertEqual(a19Comfort.audioEnhancement, .dialogueLift)
        XCTAssertTrue(a19Comfort.recognizesBitmapSubtitleText)

        // Mutating synced keys emits onSyncRequested; locked upscalesFullHDVideo & local Del E prefs do not sync
        a19Comfort.lowResUpscaleMode = .off
        a19Comfort.upscalesFullHDVideo = false
        XCTAssertTrue(a19Comfort.upscalesFullHDVideo)
        a19Comfort.menuDisplayMode = .dolbyVision60Hz
        XCTAssertEqual(a19Comfort.menuDisplayMode.rawValue, "dv_60hz")
        XCTAssertEqual(a19Comfort.menuDisplayMode.effectiveMode(supportsDolbyVision: false), .preserveHDR60HzQMS)
        a19Comfort.menuDisplayMode = .preserveExactMatch
        a19Comfort.audioEnhancement = .reference
        a19Comfort.showNerdHUD = false
        a19Comfort.recognizesBitmapSubtitleText = false
        a19Comfort.skipStep = .thirty
        a19Comfort.subtitlePlacement = .cinemaLow
        a19Comfort.hideEpisodeSpoilers = true
        XCTAssertFalse(a19Comfort.recognizesBitmapSubtitleText)
        XCTAssertEqual(syncCalls.count, 6)
        let reloadedComfort = ComfortPreferences(defaults: defaults)
        XCTAssertEqual(reloadedComfort.skipStep, .thirty)
        XCTAssertEqual(reloadedComfort.subtitlePlacement, .cinemaLow)
        XCTAssertTrue(reloadedComfort.hideEpisodeSpoilers)
        XCTAssertTrue(reloadedComfort.upscalesFullHDVideo)
        a19Comfort.audioDelayMs = -5_000
        XCTAssertEqual(a19Comfort.audioDelayMs, -2_000)
        a19Comfort.adjustAudioDelay(byMs: 5_000)
        XCTAssertEqual(a19Comfort.audioDelayMs, 2_000)
        a19Comfort.resetAudioDelay()
        XCTAssertEqual(a19Comfort.audioDelayMs, 0)
        XCTAssertEqual(syncCalls.count, 6)

        // Stereo 2.0 auto speaker layout downmix vs 7.1.4 object layout
        let autoStereo = SpeakerLayoutOverrideMode.resolveAutoSpeakerLayout(speakerLayout: "2.0", equipmentLabel: "TV Stereo", hardwareProfile: "hdr10-512", roomName: "Soverom")
        let stereoNight = AudioEnhancementMode.nightMode.shapingParameters(effectiveSpeakerLayout: autoStereo)
        XCTAssertEqual(stereoNight.maxChannels, 2)
        XCTAssertEqual(stereoNight.lfeMixDB, -6.0)
        XCTAssertEqual(stereoNight.loudnessTargetLUFS, -20.0)
        XCTAssertTrue(stereoNight.usesNightCompressor)

        let atmosRef = AudioEnhancementMode.reference.shapingParameters(effectiveSpeakerLayout: "7.1.4")
        XCTAssertNil(atmosRef.maxChannels)
        XCTAssertNil(atmosRef.lfeMixDB)
        XCTAssertEqual(atmosRef.dialogueGainDB, 0)
        XCTAssertFalse(atmosRef.usesNightCompressor)

        // Presisering #1: Stua (5.1.2) .reference stays 0.0 dB so AudioShaping.isActive == false and .l512 spatial audio remains active
        let stuaRef = AudioEnhancementMode.reference.shapingParameters(effectiveSpeakerLayout: "5.1.2")
        XCTAssertEqual(stuaRef.dialogueGainDB, 0)
        XCTAssertNil(stuaRef.maxChannels)
        XCTAssertFalse(stuaRef.usesNightCompressor)
        XCTAssertNil(stuaRef.loudnessTargetLUFS)
        XCTAssertNil(stuaRef.lfeMixDB)
        let stuaLift = AudioEnhancementMode.dialogueLift.shapingParameters(effectiveSpeakerLayout: "5.1.2")
        XCTAssertEqual(stuaLift.dialogueGainDB, 4.0)
        XCTAssertFalse(stuaLift.usesNightCompressor)

        // RoomProfileLockMode persistence, invalid value normalization, and pure room resolution
        defaults.set("invalid_lock", forKey: SideloadSafeStorage.roomProfileLockKey)
        let lockComfort = ComfortPreferences(defaults: defaults)
        XCTAssertEqual(lockComfort.roomProfileLock, .auto)
        XCTAssertEqual(lockComfort.toDeviceOverrides().roomProfileLock, "auto")
        var lockSyncs: [TvDeviceOverrides] = []
        lockComfort.onSyncRequested = { lockSyncs.append($0) }
        lockComfort.adoptServerOverrides(TvDeviceOverrides(roomProfileLock: "stua"))
        XCTAssertEqual(lockComfort.roomProfileLock, .stua)
        XCTAssertTrue(lockSyncs.isEmpty)
        lockComfort.roomProfileLock = .kjellerstua
        XCTAssertEqual(lockSyncs.last?.roomProfileLock, "kjellerstua")

        let dvCaps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: true, supportsHdr10: true, supportsHlg: true)
        let hdr10Caps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: true, supportsDolbyVision: false, supportsHdr10: true, supportsHlg: true)
        let revokedCaps = TvDeviceCapabilities(supportsHardwareAv1: true, physicalMemoryGB: 8, supportsHdr: false, supportsDolbyVision: false, supportsHdr10: false, supportsHlg: false)

        XCTAssertEqual(
            RoomProfileLockMode.auto.resolveEffectiveRoomProfile(capabilities: dvCaps, pairedRoomName: "Stua", pairedHardwareProfile: "hdr10-512"),
            ResolvedRoomProfile(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", speakerLayout: "7.1.4")
        )
        XCTAssertEqual(
            RoomProfileLockMode.auto.resolveEffectiveRoomProfile(capabilities: hdr10Caps, pairedRoomName: "Kjellerstua", pairedHardwareProfile: "dv-fel-714"),
            ResolvedRoomProfile(roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2")
        )
        XCTAssertEqual(
            RoomProfileLockMode.auto.resolveEffectiveRoomProfile(capabilities: revokedCaps, pairedRoomName: "Kjellerstua", pairedHardwareProfile: "dv-fel-714"),
            ResolvedRoomProfile(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", speakerLayout: "7.1.4")
        )
        XCTAssertEqual(
            RoomProfileLockMode.stua.resolveEffectiveRoomProfile(capabilities: dvCaps, pairedRoomName: "Kjellerstua", pairedHardwareProfile: "dv-fel-714"),
            ResolvedRoomProfile(roomName: "Stua", hardwareProfile: "hdr10-512", speakerLayout: "5.1.2")
        )
        XCTAssertEqual(
            RoomProfileLockMode.kjellerstua.resolveEffectiveRoomProfile(capabilities: hdr10Caps, pairedRoomName: "Stua", pairedHardwareProfile: "hdr10-512"),
            ResolvedRoomProfile(roomName: "Kjellerstua", hardwareProfile: "dv-fel-714", speakerLayout: "7.1.4")
        )
    }

    func testQuickPanelSubtitlePartitioningSourceBadgesAudioSpacingAndUpscaleCopy() {
        let options: [PlayerDrawerSubtitleOption] = [
            PlayerDrawerSubtitleOption(id: 1, languageCode: "lit", rawTitle: "Litauisk", codec: "subrip"),
            PlayerDrawerSubtitleOption(id: 2, languageCode: "eng", rawTitle: "English SDH", codec: "subrip", isHearingImpaired: true),
            PlayerDrawerSubtitleOption(id: 3, languageCode: "lav", rawTitle: "Latvisk", codec: "subrip"),
            PlayerDrawerSubtitleOption(id: 4, languageCode: "nob", rawTitle: "Norsk (tvunget)", codec: "subrip", isForced: true),
            PlayerDrawerSubtitleOption(id: 5, languageCode: "eng", rawTitle: "English PGS", codec: "hdmv_pgs_subtitle", isOCRConverted: true),
            PlayerDrawerSubtitleOption(id: 6, languageCode: "nob", rawTitle: "Norsk", codec: "subrip", isExternal: true),
            PlayerDrawerSubtitleOption(id: 7, languageCode: "swe", rawTitle: "Svensk", codec: "ass"),
            PlayerDrawerSubtitleOption(id: 8, languageCode: "nob", rawTitle: "Norsk", codec: "subrip"),
            PlayerDrawerSubtitleOption(id: 9, languageCode: "dan", rawTitle: "Dansk", codec: "subrip"),
        ]

        let partitioned = PlayerDrawerSubtitleOption.partitionedForQuickPanel(options)
        XCTAssertEqual(partitioned.pinned.map(\.id), [6, 8, 4, 5, 2])
        XCTAssertEqual(partitioned.others.map(\.humanLanguageTitle), ["Dansk", "Latvisk", "Litauisk", "Svensk"])

        XCTAssertEqual(options.first(where: { $0.id == 8 })?.compactSourceBadge, "Innebygd")
        XCTAssertEqual(options.first(where: { $0.id == 6 })?.compactSourceBadge, "SRT")
        XCTAssertEqual(options.first(where: { $0.id == 5 })?.compactSourceBadge, "OCR")
        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 10, languageCode: "eng", codec: "hdmv_pgs_subtitle", isOCRConverted: false).compactSourceBadge,
            "PGS"
        )
        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 11, languageCode: "jpn", rawTitle: "Anime.ass", codec: "ass", isExternal: true).compactSourceBadge,
            "ASS"
        )

        XCTAssertNil(options.first(where: { $0.id == 8 })?.optionalSpecialSubtitle)
        XCTAssertNil(options.first(where: { $0.id == 6 })?.optionalSpecialSubtitle)
        XCTAssertEqual(options.first(where: { $0.id == 4 })?.optionalSpecialSubtitle, "Kun skilt")
        XCTAssertEqual(options.first(where: { $0.id == 2 })?.optionalSpecialSubtitle, "Hørselshemmede (SDH)")
        XCTAssertEqual(SpeakerLayoutOverrideMode.quickPanelCases, [.auto, .atmos512, .atmos714, .stereo])

        XCTAssertEqual(PlayerDrawerAudioOption.formatChannelLayout("5.1(side)"), "5.1 (side)")
        XCTAssertEqual(PlayerDrawerAudioOption.formatChannelLayout("7.1(wide)"), "7.1 (wide)")
        XCTAssertEqual(PlayerDrawerAudioOption.formatChannelLayout("5.1 (side)"), "5.1 (side)")
        XCTAssertEqual(PlayerDrawerAudioOption.formatChannelLayout("7.1.4"), "7.1.4")
        let sideTrack = PlayerDrawerAudioOption(id: 1, languageCode: "nob", codec: "eac3", channelLayout: "5.1(side)", channels: 6)
        XCTAssertEqual(sideTrack.humanFormatSubtitle, "Dolby Digital+ 5.1 (side)")
        XCTAssertEqual(sideTrack.quickPanelSingleLineTitle, "Norsk\u{00A0}· Dolby Digital+ 5.1 (side)")

        XCTAssertEqual(PlayerDrawerSubtitleOption.filteredForQuickPanel(options, activeTrackID: nil).map(\.id), [6, 8, 4, 5, 2])
        XCTAssertEqual(PlayerDrawerSubtitleOption.filteredForQuickPanel(options, activeTrackID: 7).map(\.id), [6, 8, 4, 5, 2, 7])
        XCTAssertEqual(
            PlayerDrawerSubtitleOption.filteredForQuickPanel([options[6], options[8]], activeTrackID: nil).map(\.humanLanguageTitle),
            ["Dansk", "Svensk"]
        )

        XCTAssertLessThanOrEqual(LowResUpscaleMode.auto.shortDescription.count, 48)
        for mode in LowResUpscaleMode.allCases {
            XCTAssertFalse(mode.shortDescription.hasSuffix("."))
            XCTAssertFalse(mode.shortDescription.localizedCaseInsensitiveContains("metalfx"))
        }
        XCTAssertTrue(AudioEnhancementMode.dialogueLift.subtitle.contains("Atmos"))
        XCTAssertTrue(AudioEnhancementMode.nightMode.subtitle.contains("Atmos"))

        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 20, languageCode: nil, rawTitle: "Norsk (Bokmål)", isForced: true).humanLanguageTitle,
            "Norsk (Bokmål)\u{00A0}· Kun skilt"
        )
        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 21, languageCode: nil, rawTitle: "Engelsk (SDH)", isForced: true).humanLanguageTitle,
            "Engelsk (SDH)\u{00A0}· Kun skilt"
        )
        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 22, languageCode: nil, rawTitle: "Norsk (tvunget)", isForced: true).humanLanguageTitle,
            "Norsk\u{00A0}· Kun skilt"
        )
        XCTAssertEqual(
            PlayerDrawerSubtitleOption(id: 24, languageCode: "nob", rawTitle: "Norsk (Kun skilt)", isForced: true).humanLanguageTitle,
            "Norsk\u{00A0}· Kun skilt"
        )
        let sdhTrack = PlayerDrawerSubtitleOption(id: 23, languageCode: "eng", isHearingImpaired: true)
        XCTAssertEqual(sdhTrack.humanLanguageTitle, "Engelsk")
        XCTAssertEqual(sdhTrack.quickPanelSingleLineTitle, "Engelsk (SDH)")
        XCTAssertEqual(sdhTrack.optionalSpecialSubtitle, "Hørselshemmede (SDH)")
    }

    func testSubtitleCodecClassifierDetectsBitmapAndTextCodecs() {
        for codec in ["hdmv_pgs_subtitle", "PGS", "dvd_subtitle", "vobsub", "dvb_teletext"] {
            XCTAssertTrue(SubtitleCodecClassifier.isBitmap(codec), "Expected bitmap for \(codec)")
        }
        for codec in ["subrip", "ass", "ssa", "webvtt", "", "   "] {
            XCTAssertFalse(SubtitleCodecClassifier.isBitmap(codec), "Expected text for '\(codec)'")
        }
        XCTAssertFalse(SubtitleCodecClassifier.isBitmap(nil))
    }

    func testSettingsAdvancedCompactDisplayTitlesAndDescriptions() {
        XCTAssertEqual(MenuDisplayMode.sdr60Hz.displayTitle, "SDR 60 Hz")
        XCTAssertEqual(MenuDisplayMode.preserveHDR60HzQMS.displayTitle, "HDR 60 Hz (QMS)")
        XCTAssertEqual(MenuDisplayMode.preserveExactMatch.displayTitle, "Filmens modus")
        for mode in MenuDisplayMode.allCases {
            XCTAssertFalse(mode.shortDescription.isEmpty)
            XCTAssertFalse(mode.shortDescription.hasSuffix("."))
        }

        XCTAssertEqual(DualLayerOverrideMode.auto.displayTitle, "Auto")
        XCTAssertEqual(DualLayerOverrideMode.forceOn.displayTitle, "Tving P7 FEL")
        XCTAssertEqual(DualLayerOverrideMode.forceOff.displayTitle, "HDR10-baselag")
        for mode in DualLayerOverrideMode.allCases {
            XCTAssertFalse(mode.shortDescription.isEmpty)
            XCTAssertFalse(mode.shortDescription.hasSuffix("."))
        }
    }

    func testPlaybackAudioTrackDescriptorFromLunaTrackInfo() {
        let track = LunaTrackInfo(
            id: 4, name: "English TrueHD Atmos", codec: "truehd", language: "eng",
            channels: 8, isAtmos: true, isDTSX: false, isCommentary: false, isDefault: true
        )
        let desc = PlaybackAudioTrackDescriptor(track: track)
        XCTAssertEqual(desc.id, 4)
        XCTAssertEqual(desc.codec, "truehd")
        XCTAssertEqual(desc.language, "eng")
        XCTAssertEqual(desc.channels, 8)
        XCTAssertTrue(desc.isAtmos)
        XCTAssertFalse(desc.isDTSX)
        XCTAssertTrue(desc.isDefault)
        let dtsx = PlaybackAudioTrackDescriptor(track: LunaTrackInfo(id: 5, name: "DTS:X", codec: "dts-hd", language: "eng", channels: 8, isDTSX: true, isCommentary: true))
        XCTAssertTrue(dtsx.isDTSX)
        XCTAssertTrue(dtsx.isCommentary)
    }
}
