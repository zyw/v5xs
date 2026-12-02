import AppKit
import AudioToolbox
import CoreAudio
import Foundation

struct AudioState: Equatable, Sendable {
    var volume: Double
    var isMuted: Bool
    var deviceName: String?
    var available: Bool
}

/// 读取并控制当前默认音频输出设备的音量、静音状态与设备名称。
final class AudioMonitor: @unchecked Sendable {
    func snapshot() -> AudioState {
        guard let deviceID = defaultOutputDeviceID() else {
            return AudioState(volume: 0, isMuted: false, deviceName: nil, available: false)
        }
        let volume = readVolume(of: deviceID) ?? 0
        let muted = readMuted(of: deviceID) ?? false
        let name = readDeviceName(of: deviceID)
        return AudioState(volume: volume, isMuted: muted, deviceName: name, available: true)
    }

    func setVolume(_ volume: Double) {
        guard let deviceID = defaultOutputDeviceID() else { return }
        let clamped = Float32(min(1, max(0, volume)))
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var mutable = clamped
            let status = AudioObjectSetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                UInt32(MemoryLayout<Float32>.size),
                &mutable
            )
            if status == noErr && clamped > 0 {
                setMuted(false, on: deviceID)
                return
            }
        }
        for channel: UInt32 in [1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &chAddr) {
                var mutable = clamped
                _ = AudioObjectSetPropertyData(
                    deviceID,
                    &chAddr,
                    0,
                    nil,
                    UInt32(MemoryLayout<Float32>.size),
                    &mutable
                )
            }
        }
        if clamped > 0 {
            setMuted(false, on: deviceID)
        }
    }

    func setMuted(_ muted: Bool) {
        guard let deviceID = defaultOutputDeviceID() else { return }
        setMuted(muted, on: deviceID)
    }

    static func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setMuted(_ muted: Bool, on deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return }
        var value: UInt32 = muted ? 1 : 0
        _ = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        )
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != AudioDeviceID(kAudioObjectUnknown) else { return nil }
        return deviceID
    }

    private func readVolume(of deviceID: AudioDeviceID) -> Double? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var volume: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr {
                return Double(min(1, max(0, volume)))
            }
        }
        var channelValues: [Float32] = []
        for channel: UInt32 in [1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &chAddr) {
                var volume: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &chAddr, 0, nil, &size, &volume) == noErr {
                    channelValues.append(volume)
                }
            }
        }
        guard !channelValues.isEmpty else { return nil }
        let avg = channelValues.reduce(0, +) / Float32(channelValues.count)
        return Double(min(1, max(0, avg)))
    }

    private func readMuted(of deviceID: AudioDeviceID) -> Bool? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr else { return nil }
        return muted != 0
    }

    private func readDeviceName(of deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfValue: Unmanaged<CFTypeRef>?
        var size = UInt32(MemoryLayout<Unmanaged<CFTypeRef>?>.size)
        let status = withUnsafeMutablePointer(to: &cfValue) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let unmanaged = cfValue else { return nil }
        let ref = unmanaged.takeRetainedValue()
        guard CFGetTypeID(ref) == CFStringGetTypeID() else { return nil }
        return (ref as! CFString) as String
    }
}
