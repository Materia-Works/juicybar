import SwiftUI
import JuicyCore

/// Thin view over `AddDeviceState`: every decision (steps, notices, buttons) comes from JuicyCore.
@MainActor
final class AddDeviceModel: ObservableObject {
    @Published var state: AddDeviceState = .initial
    private let wizard: AddDeviceWizard?
    var onClose: () -> Void = {}
    /// Called once with the UDID when the wizard confirms a Wi-Fi read, so the panel can show the device now.
    var onDone: (String) -> Void = { _ in }

    init(wizard: AddDeviceWizard = .makeDefault()) {
        self.wizard = wizard
        wizard.onChange = { [weak self] s in
            Task { @MainActor in
                self?.state = s
                if case .done(let device) = s { self?.onDone(device.udid) }
            }
        }
    }

    /// A model frozen in `state`, with no wizard behind it: for developer snapshots.
    init(preview state: AddDeviceState) {
        wizard = nil
        self.state = state
    }

    func start(preferring udid: String?) { state = .initial; wizard?.start(preferring: udid) }
    func retry() { wizard?.retry() }
    func choose(_ udid: String) { wizard?.choose(udid: udid) }
    func cancel() { wizard?.cancel() }
}

struct AddDeviceView: View {
    @ObservedObject var model: AddDeviceModel
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var appearance: AppearanceSettings
    private var theme: Theme { Theme(scheme, accent: appearance.accent) }

    var body: some View {
        VStack(spacing: 0) {
            dots.padding(.bottom, 14)
            Text("wizard.title")
                .font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text)
            Text("wizard.subtitle")
                .font(.system(size: 12.5)).foregroundStyle(theme.text2).padding(.top, 4).padding(.bottom, 14)

            illustration.padding(.bottom, 16)

            VStack(spacing: 0) {
                ForEach(Array(AddDeviceStep.allCases.enumerated()), id: \.offset) { index, step in
                    if index > 0 { Rectangle().fill(theme.sep).frame(height: 0.5) }
                    stepRow(step, number: index + 1, status: model.state.steps[index])
                }
            }
            .card(theme)

            if case .choosingDevice(let list) = model.state {
                VStack(spacing: 6) {
                    ForEach(list, id: \.udid) { d in
                        Button { model.choose(d.udid) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: d.deviceClass == "iPad" ? "ipad" : "iphone")
                                    .font(.system(size: 14)).frame(width: 28, height: 28)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.fill2))
                                Text(verbatim: "\(d.name) · \(d.deviceClass == "iPad" ? "iPadOS" : "iOS") \(d.productVersion ?? "")")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.text3)
                            }
                            .foregroundStyle(theme.text)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .card(theme, radius: 14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
            }

            if let key = model.state.noticeKey {
                Text(LocalizedStringKey(key))
                    .font(.system(size: 12.5))
                    .foregroundStyle(isFailure ? theme.band(.bad) : theme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer()
                let closes = model.state.isFinished && !model.state.canRetry
                if model.state.canRetry {
                    Button(action: model.retry) { Text("wizard.button.retry") }
                        .buttonStyle(.themed(theme, .primary)).keyboardShortcut(.defaultAction)
                }
                Button(action: model.onClose) { Text(closes ? "wizard.button.close" : "wizard.button.cancel") }
                    .buttonStyle(.themed(theme, closes ? .primary : .secondary))
                    .keyboardShortcut(model.state.canRetry ? .cancelAction : .defaultAction)
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 24)
        .frame(width: 560)
    }

    private var isFailure: Bool { if case .failed = model.state { return true } else { return false } }

    /// Mockup `.dots`: one pill per step, the accent for steps done or running.
    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Array(model.state.steps.enumerated()), id: \.offset) { _, status in
                Capsule().fill(status == .done || status == .running ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(theme.fill2))
                    .frame(width: 22, height: 4)
            }
        }
    }

    private var illustration: some View {
        HStack(spacing: 26) {
            Image(systemName: model.state.device?.deviceClass == "iPad" ? "ipad" : "iphone").font(.system(size: 56, weight: .light))
            CableWave().stroke(theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 5]))
                .frame(width: 120, height: 20)
            Image(systemName: "laptopcomputer").font(.system(size: 56, weight: .light))
        }
        .foregroundStyle(theme.text)
        .frame(maxWidth: .infinity).frame(height: 150)
        .card(theme)
    }

    private func stepRow(_ step: AddDeviceStep, number: Int, status: StepStatus) -> some View {
        HStack(spacing: 12) {
            stepBadge(number, status)
            Text(Self.title(step)).font(.system(size: 13, weight: status == .running ? .bold : .regular))
                .foregroundStyle(status == .waiting ? theme.text2 : theme.text)
            Spacer()
            meta(step, status: status)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    /// Mockup `.sd`: 20 pt circle. Done = green tick, running = accent with the step number, waiting = empty ring.
    @ViewBuilder private func stepBadge(_ number: Int, _ status: StepStatus) -> some View {
        ZStack {
            switch status {
            case .done:
                Circle().fill(theme.band(.ok))
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            case .failed:
                Circle().fill(theme.band(.bad))
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            case .running:
                Circle().fill(theme.accentGradient)
                Text(verbatim: "\(number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            case .waiting:
                Circle().strokeBorder(theme.text3, lineWidth: 1.5)
            }
        }
        .frame(width: 20, height: 20)
    }

    @ViewBuilder private func meta(_ step: AddDeviceStep, status: StepStatus) -> some View {
        if step == .cable, status == .done, let d = model.state.device {
            Text(verbatim: "\(d.name) · \(d.deviceClass == "iPad" ? "iPadOS" : "iOS") \(d.productVersion ?? "")")
                .font(.system(size: 11.5)).foregroundStyle(theme.text2)
        } else if step == .authorize, status == .running {
            Text("wizard.status.waiting").font(.system(size: 11.5)).foregroundStyle(theme.text2)
        }
    }

    private static func title(_ step: AddDeviceStep) -> LocalizedStringKey {
        switch step {
        case .cable: return "wizard.step.cable"
        case .authorize: return "wizard.step.authorize"
        case .enableWiFi: return "wizard.step.wifi"
        case .unplug: return "wizard.step.unplug"
        }
    }
}

/// The wavy cable of the mockup illustration (`M2 10 C 30 -4, 50 24, 80 10 S 110 6, 118 10` in a 120 x 20 box).
private struct CableWave: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 120, sy = rect.height / 20
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(2, 10))
        path.addCurve(to: p(80, 10), control1: p(30, -4), control2: p(50, 24))
        path.addCurve(to: p(118, 10), control1: p(110, -4), control2: p(110, 6))
        return path
    }
}
