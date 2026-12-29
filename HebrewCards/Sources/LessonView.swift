import HebrewCardsKit
import SwiftUI

struct LessonsView: View {
    let importer: Importer
    @State private var lessons: [Row] = []

    /// Копия того, что в строке: само фото могут убрать, пока список ещё на экране.
    private struct Row: Identifiable {
        let id: UUID
        let name, state: String
        let lesson: Lesson
    }

    var body: some View {
        List(lessons) { row in
            NavigationLink { LessonView(importer: importer, lesson: row.lesson) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name)
                    Text(row.state).font(.subheadline).foregroundStyle(Color.muted)
                }
            }
        }
        .overlay { if lessons.isEmpty { ContentUnavailableView("Фото пока нет", systemImage: "camera") } }
        .navigationTitle("Фото")
        .onAppear(perform: load)
        .onChange(of: importer.active, load)
    }

    private func load() {
        lessons = ((try? importer.store.lessons()) ?? []).map { Row(id: $0.id, name: $0.name, state: $0.state, lesson: $0) }
    }
}

extension Lesson {
    var name: String {
        let day = date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru")))
        return title.isEmpty ? "\(text == nil ? "Фото" : "Текст"), \(day)" : "\(title), \(day)"
    }

    var state: String {
        switch status {
        case .sending: "Разбираю"
        case .failed: failure?.text ?? "Не удалось разобрать"
        case .done: waiting.isEmpty ? "Слов: \(words.count)" : "Слов: \(words.count), проверить: \(waiting.count)"
        }
    }
}

/// Необязательный экран: слова уже в очереди. Сверху спорные, ниже остальные.
struct LessonView: View {
    let importer: Importer
    let lesson: Lesson
    @State private var asksRemove = false
    @State private var showsSettings = false
    @State private var error: String?
    @State private var isRemoved = false
    /// Ответа нет дольше обычного.
    @State private var isSlow = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            // Удалённый объект читать нельзя: экран закрывается не мгновенно.
            if !isRemoved { content }
        }
        .navigationTitle(isRemoved || lesson.text == nil ? "Фото" : "Текст")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsSettings) { SettingsView(importer: importer) }
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {}
        .confirmationDialog("Убрать вместе со всеми словами, которые отсюда добавились?", isPresented: $asksRemove, titleVisibility: .visible) {
            Button("Убрать вместе со словами", role: .destructive) {
                attempt {
                    isRemoved = true
                    try importer.remove(lesson)
                    dismiss()
                }
            }
        }
    }

    private var resend: some View { Button("Повторить") { Task { await importer.resend(lesson) } } }

    @ViewBuilder private var content: some View {
        if lesson.status != .done {
            Section {
                Text(lesson.state)
                if let sent = importer.sentAt(lesson) {
                    LabeledContent("Отправлено", value: sent.formatted(date: .omitted, time: .shortened))
                        .task(id: sent) {
                            isSlow = false
                            try? await Task.sleep(for: .seconds(max(0, sent.addingTimeInterval(Importer.slow).timeIntervalSinceNow)))
                            if !Task.isCancelled { isSlow = true }
                        }
                    if lesson.attempts > 1 { Text("Первый ответ не разобрался, фото отправлено ещё раз") }
                    if isSlow { resend }
                }
                if lesson.status == .failed {
                    if lesson.failure?.needsSettings == true { Button("Открыть настройки") { showsSettings = true } }
                    resend
                }
            } footer: {
                Text("После «Повторить» не закрывайте приложение, пока слова не появятся.")
            }
        }
        ForEach(lesson.waiting.map(WordItem.init)) { item in
            let word = item.word
            if let check = item.check {
                Section {
                    VStack(spacing: 14) {
                        CropView(store: importer.store, word: word)
                        WrittenForms(forms: item.writtenForms).frame(maxWidth: .infinity, alignment: .leading)
                        CheckOptions(check: check) { option in attempt { try importer.store.resolve(word, with: option) } }
                            discard: { attempt { try importer.store.discard(word) } }
                    }
                    .padding(.vertical, 6)
                    .swipeActions { remove(word) }
                } header: { Text(check.reason) }
            }
        }
        if !lesson.ready.isEmpty {
            Section("Сошлись со словарём или проверены") {
                ForEach(lesson.ready.map(WordItem.init)) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        WordRow(hebrew: item.hebrew, reading: item.reading, ru: item.ru)
                        WrittenForms(forms: item.writtenForms)
                    }
                    .swipeActions { remove(item.word) }
                }
            }
        }
        if let reply = lesson.reply {
            if !reply.sentences.isEmpty {
                Section("Предложения") {
                    ForEach(Array(reply.sentences.enumerated()), id: \.offset) { _, sentence in
                        VStack(alignment: .leading, spacing: 4) {
                            HebrewText(sentence.best, size: 22, weight: .regular, relativeTo: .title3)
                            if !sentence.ru.isEmpty { Text(sentence.ru).foregroundStyle(Color.muted) }
                            if !sentence.corrected.isEmpty {
                                Text("На фото:").font(.subheadline).foregroundStyle(Color.exception)
                                HebrewText(sentence.hebrew, size: 20, weight: .regular, relativeTo: .title3)
                            }
                        }
                    }
                }
            }
            if !reply.notes.isEmpty {
                Section("Правила") { ForEach(reply.notes, id: \.self) { Text($0) } }
            }
        }
        Section { Button("Убрать вместе со словами", role: .destructive) { asksRemove = true } }
    }

    private func remove(_ word: Word) -> some View {
        Button("Убрать", role: .destructive) { attempt { try importer.store.discard(word) } }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { self.error = "Не удалось сохранить. Попробуйте ещё раз." }
    }
}

/// Формы из тетради, у которых нет своей карточки.
private struct WrittenForms: View {
    let forms: [String]

    var body: some View {
        if !forms.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("На фото также:").font(.subheadline).foregroundStyle(Color.muted)
                HebrewText(forms.joined(separator: ", "), size: 18, weight: .regular, relativeTo: .body)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
