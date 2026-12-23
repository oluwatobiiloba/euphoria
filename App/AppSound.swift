import AppKit
import CoreAudio
import EuphoriaKit

/// Hears what one app plays, by way of a Core Audio "tap": no other app, and not the microphone. macOS asks the
/// person first. Until they agree, it gives silence.
final class AppSound {
    let processes: [AudioObjectID]
    let sampleRate: Double
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?

    /// `hear` is called on `queue`.
    init?(of processes: [AudioObjectID], on queue: DispatchQueue, hear: @escaping (UnsafeBufferPointer<Float>) -> Void) {
        self.processes = processes
        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.name = "Euphoria"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var status = AudioHardwareCreateProcessTap(description, &tap)
        let format = status == noErr ? Self.read(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()) : nil
        sampleRate = format?.mSampleRate ?? 0
        guard let format, format.mSampleRate >= 8000, format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mChannelsPerFrame == 1 else {
            log.error("no tap: \(status, privacy: .public)")
            stop()
            return nil
        }
        // A tap can only be read as part of a device. This one is private to Euphoria, and has nothing else in it.
        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Euphoria", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &device)
        if status == noErr {
            status = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue) { _, input, _, _, _ in
                let buffer = input.pointee.mBuffers
                guard let data = buffer.mData else { return }
                hear(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size))
            }
        }
        if status == noErr { status = AudioDeviceStart(device, procedure) }
        guard status == noErr else {
            log.error("could not listen: \(status, privacy: .public)")
            stop()
            return nil
        }
    }

    deinit { stop() }

    func stop() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procedure = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: Which programs make an app's sound

    /// Apple's own apps hand their sound to this part of macOS when it goes to AirPlay speakers, even if this Mac is
    /// one of them. It also plays what other devices send here.
    private static let airPlayHelper = "com.apple.AirPlayXPCHelper"
    private static let airPlayApps: Set = [MacSong.airPlay, "com.apple.Music", "com.apple.podcasts", "com.apple.TV"]

    /// An app's sound can come from a helper, such as a web page's. macOS knows which app a helper works for.
    static func processes(of app: String) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter { object in
            let own = read(object, kAudioProcessPropertyBundleID, "" as CFString) as String?
            if own == app || own == airPlayHelper && airPlayApps.contains(app) { return true }
            guard let process = read(object, kAudioProcessPropertyPID, pid_t(0)), let owner = responsible?(process), owner > 0, owner != process else { return false }
            return NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == app
        }.sorted()
    }

    /// Whether any of them is making sound on this Mac.
    static func areMakingSound(_ processes: [AudioObjectID]) -> Bool {
        processes.contains { read($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 }
    }

    private static let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") // -2: any library
        .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: Value) -> Value? {
        var address = address(selector), value = initial, size = UInt32(MemoryLayout<Value>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? value : nil
    }
}
