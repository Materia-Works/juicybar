import Foundation
import JuicyCore

/// Reads connected AirPods levels via `system_profiler -json SPBluetoothDataType`.
/// Measured on a real Mac: 0.07-0.23 s, run at the 5-minute refresh cadence.
/// Failure to run or parse yields no Letture (the row simply does not show).
struct AirPodsSource: BatterySource {
    func readings(at now: Date) async -> [Reading] {
        guard let data = await Self.run() else { return [] }
        return AirPodsReading.readings(fromSystemProfiler: data, at: now)
    }

    private static func run() async -> Data? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
                p.arguments = ["-json", "SPBluetoothDataType"]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: nil); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: p.terminationStatus == 0 ? data : nil)
            }
        }
    }
}
