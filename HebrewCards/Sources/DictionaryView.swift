import HebrewCardsKit
import SwiftUI

/// Свои слова, поиск по справочнику, правка и удаление.
struct DictionaryView: View {
    let importer: Importer
    private var store: Store { importer.store }
    @State private var showsSettings = false
    @State private var words: [Word] = []
    @State private var query = ""
    @State private var found: [Lemma] = []
    @State private var form: WordFormView.Mode?
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { NavigationLink("Уроки") { LessonsView(importer: importer) } }
                if !mine.isEmpty {
                    Section("Мои слова") {
                        ForEach(mine) { word in
                            Button { form = .edit(word) } label: {
                                WordRow(hebrew: word.vocalized ?? word.plain, reading: word.translit, ru: word.ru.joined(separator: ", "))
                            }
                            .accessibilityHint("Изменить")
                        }
                        .onDelete(perform: delete)
                    }
                }
                if !newLemmas.isEmpty {
                    Section("Добавить из справочника") {
                        ForEach(newLemmas) { lemma in
                            Button { add(lemma) } label: {
                                HStack {
                                    WordRow(hebrew: lemma.vocalized ?? lemma.plain, reading: lemma.reading,
                                            ru: lemma.ru ?? "англ. " + lemma.en.prefix(2).joined(separator: "; "))
                                    Image(systemName: "plus.circle").foregroundStyle(Color.link)
                                }
                            }
                            .accessibilityHint(lemma.ru == nil ? "Добавить, перевод нужно вписать" : "Добавить")
                        }
                    }
                }
                Section {
                    Button("Ввести слово вручную") { form = .new(typed) }
                } footer: {
                    if query.isEmpty {
                        Text("Справочник: Викисловарь через kaikki.org и частоты hermitdave/FrequencyWords, лицензия CC BY-SA 4.0. Русские переводы сделаны моделью и могут ошибаться.")
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Иврит, перевод или чтение")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle("Словарь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Настройки", systemImage: "gearshape") { showsSettings = true }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .sheet(isPresented: $showsSettings) { SettingsView(importer: importer) }
            .onChange(of: query) { found = store.dictionary?.search(query) ?? [] }
            .onAppear(perform: load)
            .sheet(item: $form, onDismiss: load) { WordFormView(store: store, mode: $0) }
            .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {}
        }
    }

    private var mine: [Word] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return words }
        let plain = Hebrew.plain(text)
        return words.filter { word in
            Hebrew.hasLetters(text)
                ? word.plain.contains(plain) || word.forms.contains { $0.plain.contains(plain) }
                : word.ru.contains { $0.lowercased().contains(text) } || Self.sound(word.translit ?? "").contains(Self.sound(text))
        }
    }

    private var newLemmas: [Lemma] {
        let have = Set(words.compactMap(\.lemmaRef))
        return found.filter { !have.contains($0.ref) }
    }

    /// То, что набрано в поиске, сразу попадает в форму.
    private var typed: WordDraft {
        var draft = WordDraft()
        if Hebrew.hasLetters(query) { draft.hebrew = query } else { draft.ru = query }
        return draft
    }

    private static func sound(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "\u{301}", with: "").replacingOccurrences(of: "э", with: "е")
    }

    private func load() {
        do { words = try store.words() } catch { self.error = "Не удалось прочитать слова" }
    }

    private func add(_ lemma: Lemma) {
        guard let dictionary = store.dictionary else { return }
        let draft = WordDraft(lemma: lemma, dictionary: dictionary)
        guard draft.isValid else {
            form = .new(draft)
            return
        }
        do {
            try store.add(draft)
            load()
        } catch StoreError.duplicate {
            error = "Такое слово уже есть"
        } catch {
            self.error = "Не удалось сохранить. Попробуйте ещё раз."
        }
    }

    private func delete(_ offsets: IndexSet) {
        do {
            for word in offsets.map({ mine[$0] }) { try store.delete(word) }
        } catch {
            self.error = "Не удалось удалить. Попробуйте ещё раз."
        }
        load()
    }
}

struct WordRow: View {
    let hebrew: String
    let reading: String?
    let ru: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ru).foregroundStyle(Color.ink).lineLimit(2)
                if let reading { Text(reading).font(.subheadline).foregroundStyle(Color.muted) }
            }
            Spacer()
            HebrewText(hebrew, size: 24, relativeTo: .title2).foregroundStyle(Color.ink).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
