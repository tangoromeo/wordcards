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
                    SecureField(hasKey ? "Ключ сохранён, можно вставить новый" : "Ключ, начинается с sk-ant-", text: $key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !key.isEmpty { Button("Сохранить и проверить", action: save).disabled(isChecking) }
                    if hasKey, key.isEmpty {
                        Button("Проверить ключ") { check() }.disabled(isChecking)
                        Button("Удалить ключ", role: .destructive) {
                            Keychain.setKey("")
                            hasKey = false
                            result = nil
                        }
                    }
                    if isChecking { ProgressView() } else if let result { Text(result) }
                } header: { Text("API-ключ Anthropic") } footer: {
                    Text("Создаётся на platform.claude.com, оплата за каждую страницу идёт с вашего счёта. Ключ хранится в Keychain этого телефона. Фото уроков отправляются в Anthropic, там они могут храниться до 30 дней.")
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
            guard let (data, response) = try? await URLSession.shared.data(for: LessonRequest.check(key: saved, model: model)),
                  let status = (response as? HTTPURLResponse)?.statusCode else {
                result = "Ключ сохранён, но проверить не удалось: нет сети"
                return
            }
            result = status == 200 ? "Ключ работает" : LessonRequest.failure(data, status: status).text
            if status == 200 { importer.settingsChanged() }
        }
    }
}
