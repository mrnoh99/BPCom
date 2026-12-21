import SwiftUI

/// Settings › AI Food Recognition — the same set-up as the PlaceCards app: a key per AI
/// provider (Claude, ChatGPT, Gemini, Gateway), the order they are tried in (the next one is
/// used when one fails), a model per provider and the language of the answer.
struct AISettingsSection: View {
    /// Result line owned by Settings, which clears it when Settings is opened again.
    @Binding var message: String?

    @State private var priority = AIProviderChain.priority()
    @State private var keyInput: [AIProviderType: String] = [:]
    @State private var saved = Set(AIProviderType.allCases.filter { $0.apiKey != nil })
    @State private var models = Dictionary(uniqueKeysWithValues: AIProviderType.allCases.map { ($0, $0.model) })
    @State private var language = ScanResultLanguage.current()
    @State private var keysExpanded = false

    var body: some View {
        Section {
            // Priority: tried from the top; a provider without a key is skipped.
            ForEach(Array(priority.enumerated()), id: \.element) { index, provider in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(index + 1). \(provider.displayName)")
                        Text(saved.contains(provider) ? "Key saved · \(models[provider] ?? provider.model)" : "No key")
                            .font(.caption)
                            .foregroundStyle(saved.contains(provider) ? Theme.normal : Theme.secondaryText)
                    }
                    Spacer()
                    Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(index == 0)
                        .buttonStyle(.borderless)
                    Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(index == priority.count - 1)
                        .buttonStyle(.borderless)
                }
            }

            DisclosureGroup("API Keys & Models", isExpanded: $keysExpanded) {
                ForEach(AIProviderType.allCases) { editor($0) }
            }

            Picker("Answer language", selection: $language) {
                ForEach(ScanResultLanguage.allCases) { Text($0.displayName).tag($0) }
            }
            .onChange(of: language) { _, v in v.save() }

            if let message {
                Text(message).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        } header: {
            Text("AI Food Recognition")
        }
    }

    private func editor(_ p: AIProviderType) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(p.displayName).font(.subheadline.weight(.semibold))
            SecureField(p.keyPlaceholder, text: Binding(
                get: { keyInput[p] ?? "" }, set: { keyInput[p] = $0 }))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                Button("Save Key") {
                    let key = (keyInput[p] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    Keychain.save(key, account: p.keychainAccount)
                    keyInput[p] = ""
                    saved.insert(p)
                    message = "\(p.shortName) key saved on this device."
                }
                .disabled((keyInput[p] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
                .buttonStyle(.borderless)
                Spacer()
                if saved.contains(p) {
                    Button("Remove", role: .destructive) {
                        Keychain.delete(p.keychainAccount)
                        saved.remove(p)
                        message = "\(p.shortName) key removed."
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                Text("Model").foregroundStyle(Theme.secondaryText)
                TextField(p.defaultModel, text: Binding(
                    get: { models[p] ?? p.defaultModel },
                    set: { models[p] = $0; p.model = $0 }))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                if !p.presetModels.isEmpty {
                    Menu {
                        ForEach(p.presetModels, id: \.id) { preset in
                            Button(preset.name) { models[p] = preset.id; p.model = preset.id }
                        }
                    } label: { Image(systemName: "list.bullet") }
                }
            }
            Text(p.costNote).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .padding(.vertical, 4)
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard priority.indices.contains(target) else { return }
        withAnimation { priority.swapAt(index, target) }
        AIProviderChain.savePriority(priority)
    }
}
