import SwiftUI
import UIKit

struct ProfileAISettingsView: View {
    @Bindable var profile: UserProfile
    @State private var openAIKey: String = ""
    @State private var openAISaved: Bool = false
    @State private var pasteMessage: String?

    var body: some View {
        Form {
            // MARK: OpenAI
            Section {
                apiKeyEditor(text: $openAIKey, placeholder: "sk-...")

                Button {
                    pasteKey(UIPasteboard.general.string, saveImmediately: true)
                } label: {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                }
            } header: {
                Text("OpenAI API Key")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Used for podcast transcripts, translations, and word lookup. Pasting saves immediately. Stored on-device only.")
                    if let pasteMessage {
                        Text(pasteMessage)
                    }
                }
            }

            Section {
                Button(action: saveOpenAIKey) {
                    HStack {
                        Text(openAISaved ? "Key Saved" : "Save Key")
                        if openAISaved {
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                        }
                    }
                }
                .disabled(cleanKey(openAIKey).isEmpty)

                Button("Clear Key", role: .destructive) {
                    OpenAIAPIKeyStorage.remove()
                    openAIKey = ""
                    openAISaved = false
                }
            }

        }
        .navigationTitle("AI Settings")
        .onAppear {
            if let existing = OpenAIAPIKeyStorage.apiKey {
                openAIKey = existing
                openAISaved = true
            }
        }
        .onChange(of: openAIKey) { _, _ in
            openAISaved = OpenAIAPIKeyStorage.apiKey == cleanKey(openAIKey)
        }
    }

    private func apiKeyEditor(text: Binding<String>, placeholder: String) -> some View {
        ZStack(alignment: .topLeading) {
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
            }

            TextEditor(text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 72)
                .scrollContentBackground(.hidden)
                .textSelection(.enabled)
        }
    }

    private func saveOpenAIKey() {
        let cleaned = cleanKey(openAIKey)
        guard !cleaned.isEmpty else { return }
        OpenAIAPIKeyStorage.save(cleaned)
        openAIKey = cleaned
        openAISaved = true
    }


    private func pasteKey(_ value: String?, saveImmediately: Bool) {
        let pasted = extractKey(from: value)
        guard !pasted.isEmpty else {
            pasteMessage = "Clipboard is empty or does not contain text."
            return
        }

        openAIKey = pasted
        if saveImmediately {
            saveOpenAIKey()
        }
        pasteMessage = "OpenAI key pasted and saved."
    }

    private func cleanKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractKey(from value: String?) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "" }

        let pattern = #"sk-[A-Za-z0-9_-]+"#

        if let range = trimmed.range(of: pattern, options: .regularExpression) {
            return String(trimmed[range])
        }

        return trimmed
    }
}
