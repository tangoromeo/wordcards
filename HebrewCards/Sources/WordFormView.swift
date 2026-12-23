import HebrewCardsKit
import SwiftUI

struct WordFormView: View {
    enum Mode: Identifiable {
        case new(WordDraft)
        case edit(Word)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let word): word.id.uuidString
            }
        }
    }

    let store: Store
    let mode: Mode
    @State private var draft: WordDraft
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(store: Store, mode: Mode) {
        self.store = store
        self.mode = mode
        let start = switch mode {
        case .new(let draft): draft
        case .edit(let word): WordDraft(word: word)
        }
        _draft = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    hebrewField("Слово на иврите", $draft.hebrew)
                    TextField("Перевод, можно несколько через запятую", text: $draft.ru)
                        .textInputAutocapitalization(.never)
                } footer: {
                    if let error { Text(error).foregroundStyle(Color.exception) }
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
            .navigationTitle(isNew ? "Новое слово" : "Правка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Добавить" : "Сохранить", action: save).disabled(!draft.isValid)
                }
            }
            .interactiveDismissDisabled()
        }
    }

    private var isNew: Bool { if case .new = mode { true } else { false } }

    private func hebrewField(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text)
            .font(text.wrappedValue.isEmpty ? .body : .title2)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }

    private func save() {
        do {
            switch mode {
            case .new: try store.add(draft)
            case .edit(let word): try store.update(word, with: draft)
            }
            dismiss()
        } catch StoreError.duplicate {
            error = "Такое слово уже есть"
        } catch {
            self.error = "Не удалось сохранить. Попробуйте ещё раз."
        }
    }
}
