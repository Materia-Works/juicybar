import AVFoundation
import JuicyCore

/// Continuity Cameras that another app is using right now. Public API only: discovery lists the
/// phone's camera, `isInUseByAnotherApplication` says whether some app has it running. Neither needs
/// camera permission, because JuicyBar never opens the camera.
struct AVCameraMonitor: CameraMonitoring {
    func camerasInUse() -> [ActiveCamera] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.continuityCamera], mediaType: .video, position: .unspecified)
            .devices
            .filter { $0.isConnected && $0.isInUseByAnotherApplication }
            .map { ActiveCamera(uniqueID: $0.uniqueID, name: $0.localizedName) }
    }
}
