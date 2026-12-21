import SwiftUI
import JuicyCore

/// The field where the Licenza is pasted, its button and the last error. Used by the Trial-ended window
/// (stacked, full width) and by Settings → Licenza (on one line).
struct LicenseEntry: View {
    @ObservedObject var license: LicenseModel
    let theme: Theme
    var stacked = false
    @State private var key = ""
    @FocusState private var focused: Bool

    private var checking: Bool { license.activation == .checking }
    private var blank: Bool { key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: stacked ? .center : .leading, spacing: 8) {
            if stacked {
                field
                button(.wide)
            } else {
                HStack(spacing: 10) { field; button(.small) }
            }
            if let error {
                Text(error).font(.system(size: 11.5)).foregroundStyle(theme.band(.bad))
                    .multilineTextAlignment(stacked ? .center : .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var field: some View {
        TextField("", text: $key, prompt: Text("license.field").foregroundColor(theme.text3))
            .labelsHidden().accessibilityLabel(Text("license.field"))
            .focused($focused).themedField(theme, focused: focused)
            .disabled(checking)
            .onSubmit(activate)
            .onChange(of: key) { license.clearError() }
    }

    private func button(_ size: ThemedButtonStyle.Size) -> some View {
        Button(action: activate) { Text(checking ? "license.checking" : "license.activate") }
            .buttonStyle(.themed(theme, size: size)).disabled(blank || checking)
    }

    private var error: LocalizedStringKey? {
        switch license.activation {
        case .notValid: return "license.error.notValid"
        case .unreachable: return "license.error.unreachable"
        case .idle, .checking: return nil
        }
    }

    private func activate() { Task { await license.activate(key) } }
}
