import SwiftUI
import ScribeCore

struct SettingsView: View {
    @State private var showAdvanced = false
    @State private var token = ""
    @State private var hasStored = TokenStore.stored() != nil
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("No user settings available.")
                .foregroundStyle(.secondary)
            Button(showAdvanced ? "Hide advanced" : "Advanced…") { showAdvanced.toggle() }

            if showAdvanced {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hugging Face access token").font(.headline)
                    Text("Optional. Models are downloaded from Hugging Face. A token can help if downloads are rate-limited. It is stored in your Keychain and only sent to huggingface.co.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    SecureField(hasStored ? "Token saved (enter a new one to replace)" : "hf_…", text: $token)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button("Save") {
                            message = TokenStore.save(token) ? "Saved." : "Could not save to the Keychain."
                            hasStored = TokenStore.stored() != nil
                            token = ""
                        }.disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button("Remove") {
                            message = TokenStore.remove() ? "Removed." : "Could not remove."
                            hasStored = TokenStore.stored() != nil
                        }.disabled(!hasStored)
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Applies to the next download. Use Retry in the main window after saving.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 440, height: showAdvanced ? 330 : 110, alignment: .topLeading)
        .animation(.default, value: showAdvanced)
    }
}
