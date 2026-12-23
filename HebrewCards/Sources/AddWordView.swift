import HebrewCardsKit
import SwiftUI

struct AddWordView: View {
    let store: Store
    @State private var draft = WordDraft()
    @State private var message: String?
    @State private var isError = false
    @FocusState private var hebrewFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    hebrewField("Слово на иврите", $draft.hebrew).focused($hebrewFocused)
                    TextField("Перевод, можно несколько через запятую", text: $draft.ru)
                        .textInputAutocapitalization(.never)
                } footer: {
                    if let message {
                        Text(message).foregroundStyle(isError ? Color.exception : Color.muted)
                    }
                }
                Section("Необязательно") {
                    TextField("Чтение русскими буквами", text: $draft.translit)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Часть речи", selection: $draft.kind) {
                        Text("Существительное").tag(WordKind.noun)
                        Text("Прилагательное").tag(WordKind.adjective)
                        Text("Глагол").tag(WordKind.verb)
                        Text("Другое").tag(WordKind.other)
                    }
                    if draft.kind == .noun {
                        Picker("Род", selection: $draft.gender) {
                            Text("Не указан").tag(Gender?.none)
                            Text("Мужской").tag(Gender?.some(.masculine))
                            Text("Женский").tag(Gender?.some(.feminine))
                        }
                        hebrewField("Множественное число", $draft.plural)
                    }
                }
            }
            .navigationTitle("Новое слово")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить", action: save).disabled(!draft.isValid)
                }
            }
            .interactiveDismissDisabled(!draft.hebrew.isEmpty || !draft.ru.isEmpty)
            .onAppear { hebrewFocused = true }
        }
    }

    private func hebrewField(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text)
            .font(text.wrappedValue.isEmpty ? .body : .title2)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }

    /// Форма остаётся открытой: слова с урока вводят подряд.
    private func save() {
        do {
            let word = try store.add(draft)
            message = "Добавлено: \(word.ru.joined(separator: ", "))"
            isError = false
            draft = WordDraft()
            hebrewFocused = true
        } catch StoreError.duplicate {
            message = "Такое слово уже есть"
            isError = true
        } catch {
            message = "Не удалось сохранить. Попробуйте ещё раз."
            isError = true
        }
    }
}
