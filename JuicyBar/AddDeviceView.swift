import SwiftUI
import JuicyCore

/// Thin view over `AddDeviceState`: every decision (steps, notices, buttons) comes from JuicyCore.
@MainActor
final class AddDeviceModel: ObservableObject {
    @Published var state: AddDeviceState = .initial
    private let wizard: AddDeviceWizard
    var onClose: () -> Void = {}

    init(wizard: AddDeviceWizard = .makeDefault()) {
        self.wizard = wizard
        wizard.onChange = { [weak self] s in Task { @MainActor in self?.state = s } }
    }

    func start(preferring udid: String?) { state = .initial; wizard.start(preferring: udid) }
    func retry() { wizard.retry() }
    func choose(_ udid: String) { wizard.choose(udid: udid) }
    func cancel() { wizard.cancel() }
}

struct AddDeviceView: View {
    @ObservedObject var model: AddDeviceModel
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }
    private static let table = "AddDevice"

    var body: some View {
        VStack(spacing: 0) {
            Text("wizard.title", tableName: Self.table)
                .font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text)
            Text("wizard.subtitle", tableName: Self.table)
                .font(.system(size: 12.5)).foregroundStyle(theme.text2).padding(.top, 4).padding(.bottom, 14)

            illustration.padding(.bottom, 16)

            VStack(spacing: 0) {
                ForEach(Array(AddDeviceStep.allCases.enumerated()), id: \.offset) { index, step in
                    if index > 0 { Rectangle().fill(theme.sep).frame(height: 0.5) }
                    stepRow(step, status: model.state.steps[index])
                }
            }
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.tile))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.tileLine, lineWidth: 0.5))

            if case .choosingDevice(let list) = model.state {
                VStack(spacing: 6) {
                    ForEach(list, id: \.udid) { d in
                        Button { model.choose(d.udid) } label: {
                            HStack {
                                Image(systemName: d.deviceClass == "iPad" ? "ipad" : "iphone")
                                Text("\(d.name) · \(d.deviceClass == "iPad" ? "iPadOS" : "iOS") \(d.productVersion ?? "")")
                                Spacer()
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 12)
            }

            if let key = model.state.noticeKey {
                Text(LocalizedStringKey(key), tableName: Self.table)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isFailure ? theme.band(.bad) : theme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer()
                if model.state.canRetry {
                    Button(action: model.retry) { Text("wizard.button.retry", tableName: Self.table) }
                        .keyboardShortcut(.defaultAction)
                }
                Button(action: model.onClose) {
                    Text(model.state.isFinished && !model.state.canRetry ? "wizard.button.close" : "wizard.button.cancel",
                         tableName: Self.table)
                }
                .keyboardShortcut(model.state.canRetry ? .cancelAction : .defaultAction)
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 24)
        .frame(width: 560)
    }

    private var isFailure: Bool { if case .failed = model.state { return true } else { return false } }

    private var illustration: some View {
        HStack(spacing: 26) {
            Image(systemName: model.state.device?.deviceClass == "iPad" ? "ipad" : "iphone").font(.system(size: 56))
            Image(systemName: "cable.connector").font(.system(size: 30)).foregroundStyle(theme.band(.ok))
            Image(systemName: "laptopcomputer").font(.system(size: 56))
        }
        .foregroundStyle(theme.text)
        .frame(maxWidth: .infinity).frame(height: 130)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.tile))
    }

    private func stepRow(_ step: AddDeviceStep, status: StepStatus) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(badge(status)).frame(width: 20, height: 20)
                if status == .done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
                else if status == .failed { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
                else if status == .running { ProgressView().controlSize(.mini).colorScheme(.dark) }
                else { Circle().strokeBorder(theme.text2, lineWidth: 1.5).frame(width: 20, height: 20) }
            }
            Text(Self.title(step)).font(.system(size: 13, weight: status == .running ? .bold : .regular))
                .foregroundStyle(status == .waiting ? theme.text2 : theme.text)
            Spacer()
            meta(step, status: status)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder private func meta(_ step: AddDeviceStep, status: StepStatus) -> some View {
        if step == .cable, status == .done, let d = model.state.device {
            Text("\(d.name) · \(d.deviceClass == "iPad" ? "iPadOS" : "iOS") \(d.productVersion ?? "")")
                .font(.system(size: 11.5)).foregroundStyle(theme.text2)
        } else if step == .authorize, status == .running {
            Text("wizard.status.waiting", tableName: Self.table).font(.system(size: 11.5)).foregroundStyle(theme.text2)
        }
    }

    private func badge(_ status: StepStatus) -> Color {
        switch status {
        case .done: return theme.band(.ok)
        case .failed: return theme.band(.bad)
        case .running: return Color.accentColor
        case .waiting: return .clear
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
