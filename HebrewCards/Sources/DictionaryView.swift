import HebrewCardsKit
import SwiftUI

/// Поиск по своим словам и справочнику, правка и удаление.
struct DictionaryView: View {
    let importer: Importer
    private var store: Store { importer.store }
    @State private var showsSettings = false
    @State private var words: [Word] = []
    @State private var query = ""
    @State private var found: [Lemma] = []
    @State private var lookup = Lookup.idle
    @State private var lookupTask: Task<Void, Never>?
    @State private var form: WordFormView.Mode?
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private enum Lookup {
        case idle, loading, found([WordDraft]), failed(LessonFailure)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { NavigationLink("Фото") { LessonsView(importer: importer) } }
                if !mine.isEmpty {
                    Section("Мои слова") {
                        ForEach(mine.map(WordItem.init)) { item in
                            Button { form = .edit(item.word) } label: {
                                WordRow(hebrew: item.hebrew, reading: item.reading, ru: item.ru)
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
                if let word = WordLookup.query(query) { neural(word) }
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
            .onChange(of: query) {
                found = store.dictionary?.search(query) ?? []
                stopLookup()
            }
            .onDisappear(perform: stopLookup)
            .onAppear(perform: load)
            .sheet(item: $form, onDismiss: load) { WordFormView(store: store, mode: $0) }
            .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {}
        }
    }

    /// Запрос платный, поэтому только по кнопке.
    private func neural(_ word: String) -> some View {
        Section {
            switch lookup {
            case .idle:
                Button("Найти через нейросеть", systemImage: "sparkle.magnifyingglass") { ask(word) }
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Ищу «\(word)»").foregroundStyle(Color.muted)
                }
            case .found(let drafts) where drafts.isEmpty:
                Text("В справочнике такого слова нет. Его можно ввести вручную.")
            case .found(let drafts):
                ForEach(drafts, id: \.lemmaRef) { draft in
                    let isMine = words.contains { $0.lemmaRef == draft.lemmaRef }
                    Button { add(draft) } label: {
                        HStack {
                            WordRow(hebrew: draft.hebrew, reading: draft.translit.isEmpty ? nil : draft.translit, ru: draft.ru)
                            Image(systemName: isMine ? "checkmark" : "plus.circle").foregroundStyle(isMine ? Color.muted : Color.link)
                        }
                    }
                    .disabled(isMine)
                    .accessibilityHint(isMine ? "Уже в моих словах" : "Добавить")
                }
            case .failed(let failure):
                Text(failure == .network ? "Нет связи с сервисом" : failure == .unreadable ? "Не удалось разобрать ответ" : failure.text)
                if failure.needsSettings { Button("Открыть настройки") { showsSettings = true } }
                Button("Повторить") { ask(word) }
            }
        } footer: {
            if case .found(let drafts) = lookup, !drafts.isEmpty {
                Text("Перевод подобрала нейросеть, иврит и огласовки из справочника.")
            }
        }
    }

    private func ask(_ word: String) {
        lookup = .loading
        lookupTask = Task {
            let result: Lookup
            do throws(LessonFailure) { result = .found(try await importer.lookUp(word)) } catch { result = .failed(error) }
            if !Task.isCancelled { lookup = result }
        }
    }

    private func stopLookup() {
        lookupTask?.cancel()
        lookup = .idle
    }

    private var mine: [Word] {
        let text = Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        // Без запроса весь список не показываем: он длинный, а нужное слово быстрее найти.
        guard !text.isEmpty else { return [] }
        let plain = Hebrew.plain(text)
        return words.filter { word in
            Hebrew.hasLetters(text)
                ? word.plain.contains(plain) || word.forms.contains { $0.plain.contains(plain) }
                : word.ru.contains { Self.fold($0).contains(text) } || Self.sound(word.translit ?? "").contains(Self.sound(text))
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

    private static func fold(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "ё", with: "е") }

    private static func sound(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "\u{301}", with: "").replacingOccurrences(of: "э", with: "е")
    }

    private func load() {
        do { words = try store.words() } catch { self.error = "Не удалось прочитать слова" }
    }

    private func add(_ lemma: Lemma) {
        guard let dictionary = store.dictionary else { return }
        add(WordDraft(lemma: lemma, dictionary: dictionary))
    }

    private func add(_ draft: WordDraft) {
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

/// Копия того, что показано в строке. Само слово нужно только для действий: после удаления читать его нельзя,
/// а строка ещё может перерисоваться.
struct WordItem: Identifiable {
    let id: UUID
    let hebrew: String
    let reading: String?
    let ru: String
    let check: NeedsCheck?
    let writtenForms: [String]
    let word: Word

    @MainActor
    init(_ word: Word) {
        id = word.id
        hebrew = word.vocalized ?? word.plain
        reading = word.translit
        ru = word.ru.joined(separator: ", ")
        check = word.needsCheck
        writtenForms = word.writtenForms ?? []
        self.word = word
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
