import HebrewCardsKit
import SwiftUI

struct SettingsView: View {
    let importer: Importer
    @State private var key = ""
    @State private var hasKey = Keychain.apiKey != nil
    @State private var model = Importer.model
    @State private var result: String?
    @State private var isChecking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(hasKey ? "Ключ сохранён, можно вставить новый" : "Ключ, начинается с sk-or-", text: $key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !key.isEmpty { Button("Сохранить и проверить", action: save).disabled(isChecking) }
                    if !hasKey, key.isEmpty { Button("Взять ключ из LLMTranslate", action: borrow).disabled(isChecking) }
                    if hasKey, key.isEmpty {
                        Button("Проверить ключ") { check() }.disabled(isChecking)
                        Button("Удалить ключ", role: .destructive) {
                            Keychain.setKey("")
                            hasKey = false
                            result = nil
                        }
                    }
                    if isChecking { ProgressView() } else if let result { Text(result) }
                } header: { Text("API-ключ OpenRouter") } footer: {
                    Text("Каждая страница оплачивается с вашего счёта OpenRouter. Ключ хранится в Keychain этого телефона. Фото уроков идут через OpenRouter в Anthropic, там они могут храниться до 30 дней.")
                }
                Section("Модель") {
                    Picker("Модель", selection: $model) {
                        ForEach(LessonModel.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .onChange(of: model) { Importer.model = model }
        }
    }

    private func borrow() {
        guard let found = Keychain.translatorKey else {
            result = "В LLMTranslate нет ключа OpenRouter"
            return
        }
        key = found
        save()
    }

    private func save() {
        guard Keychain.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            result = "Не удалось сохранить ключ"
            return
        }
        key = ""
        hasKey = true
        check()
    }

    private func check() {
        guard let saved = Keychain.apiKey else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            guard let (data, response) = try? await URLSession.shared.data(for: LessonRequest.check(key: saved)),
                  let status = (response as? HTTPURLResponse)?.statusCode else {
                result = "Ключ сохранён, но проверить не удалось: нет сети"
                return
            }
            result = status == 200 ? "Ключ работает" : LessonRequest.failure(data, status: status).text
            if status == 200 { importer.settingsChanged() }
        }
    }
}
