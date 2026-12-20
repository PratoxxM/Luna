import Foundation
import XCTest
@testable import LunaCore

final class AudioRouteAndBinauralTests: XCTestCase {
    func testSonosAceBluetoothAndUSBClassification() {
        let bt = AudioOutputRouteDescriptor(
            portUID: "bt-sonos-ace-1",
            portName: "Sonos Ace",
            portKind: .bluetoothA2DP
        )
        let btClass = AudioRouteClassifier.classify(outputs: [bt], overrideMode: .auto)
        XCTAssertTrue(btClass.isSonosAce)
        XCTAssertTrue(btClass.isHeadphoneOutput)
        XCTAssertTrue(btClass.isWirelessCompensated)
        XCTAssertTrue(btClass.autoBinauralEligible)
        XCTAssertTrue(btClass.effectiveBinauralEnabled)
        XCTAssertEqual(btClass.shortBadgeLabel, "Sonos Ace · BT · Romlyd")

        let usb = AudioOutputRouteDescriptor(
            portUID: "usb-sonos-ace-1",
            portName: "Sonos Ace Audio",
            portKind: .usbAudio
        )
        let usbClass = AudioRouteClassifier.classify(outputs: [usb], overrideMode: .auto)
        XCTAssertTrue(usbClass.isSonosAce)
        XCTAssertFalse(usbClass.isWirelessCompensated)
        XCTAssertTrue(usbClass.effectiveBinauralEnabled)
        XCTAssertEqual(usbClass.shortBadgeLabel, "Sonos Ace · USB-C · Romlyd")

        let offClass = AudioRouteClassifier.classify(outputs: [usb], overrideMode: .alwaysOff)
        XCTAssertFalse(offClass.effectiveBinauralEnabled)
        XCTAssertEqual(offClass.shortBadgeLabel, "Sonos Ace · USB-C")

        let speaker = AudioOutputRouteDescriptor(
            portUID: "speaker",
            portName: "iPad Speakers",
            portKind: .builtInSpeaker
        )
        let spkClass = AudioRouteClassifier.classify(outputs: [speaker], overrideMode: .auto)
        XCTAssertFalse(spkClass.isHeadphoneOutput)
        XCTAssertFalse(spkClass.effectiveBinauralEnabled)
        XCTAssertEqual(spkClass.shortBadgeLabel, "Høyttaler")
        XCTAssertTrue(
            AudioRouteClassifier.classify(outputs: [speaker], overrideMode: .alwaysOn).effectiveBinauralEnabled
        )
    }

    func testPerPortUIDPreferenceStorePersistsAndBoundsLRU() {
        let suite = "luna.test.binaural.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AudioBinauralPreferenceStore(defaults: defaults)

        XCTAssertEqual(store.override(forPortUID: "ace-bt"), .auto)
        store.setOverride(.alwaysOff, forPortUID: "ace-bt")
        store.setOverride(.alwaysOn, forPortUID: "bt-speaker")
        XCTAssertEqual(store.override(forPortUID: "ace-bt"), .alwaysOff)
        XCTAssertEqual(store.override(forPortUID: "bt-speaker"), .alwaysOn)

        store.setOverride(.auto, forPortUID: "ace-bt")
        XCTAssertEqual(store.override(forPortUID: "ace-bt"), .auto)
        XCTAssertFalse(store.allStoredPortUIDs().contains("ace-bt"))

        for i in 0..<(AudioBinauralPreferenceStore.maxStoredEntries + 5) {
            store.setOverride(.alwaysOff, forPortUID: "port-\(i)")
        }
        XCTAssertEqual(store.allStoredPortUIDs().count, AudioBinauralPreferenceStore.maxStoredEntries)
        XCTAssertEqual(store.override(forPortUID: "port-0"), .auto)
        XCTAssertEqual(
            store.override(forPortUID: "port-\(AudioBinauralPreferenceStore.maxStoredEntries + 4)"),
            .alwaysOff
        )
    }

    func testMobileProfileExcludedFromFallbackRoomsAndPreservedByRoomLock() {
        let rooms = HardwareProfilePreset.fallbackRooms
        XCTAssertEqual(rooms.count, 2)
        XCTAssertFalse(rooms.contains { $0.hardwareProfile == HardwareProfilePreset.mobileOledBinaural.rawValue })

        let resolved = RoomProfileLockMode.auto.resolveEffectiveRoomProfile(
            supportsHdr: true,
            supportsDolbyVision: true,
            fallbackRoomName: "",
            fallbackHardwareProfile: HardwareProfilePreset.mobileOledBinaural.rawValue
        )
        XCTAssertEqual(resolved.hardwareProfile, "mobile-oled-binaural")
        XCTAssertEqual(resolved.roomName, "")
    }
}
