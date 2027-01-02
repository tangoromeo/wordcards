import HebrewCardsKit
import SwiftUI

struct StudyView: View {
    @Bindable var session: Session
    @State private var showsDictionary = false
    @State private var showsSettings = false
    @State private var showsNumbers = false
    @State private var lesson: OpenLesson?

    /// Номер отдельно от фото: его спрашивают и тогда, когда фото уже убрали.
    private struct OpenLesson: Identifiable {
        let id: UUID
        let lesson: Lesson

        init(_ lesson: Lesson) {
            id = lesson.id
            self.lesson = lesson
        }
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if let card = session.card, let word = card.word {
                if let check = word.needsCheck {
                    toolbar
                    CheckView(store: session.store, word: word, check: check, choose: session.resolve) { session.resolve(nil) }
                        .id(card.id)
                } else if let result = session.result {
                    QuizResultView(result: result, undo: session.undoPick, next: session.load)
                } else if let quiz = session.quiz {
                    toolbar
                    QuizView(quiz: quiz, pick: session.pick).id(card.id)
                } else if session.isRevealed, let phrase = session.phrase {
                    PhraseBackView(phrase: phrase, answer: session.answer).id(card.id)
                } else if session.isRevealed {
                    BackView(word: word, dictionary: session.store.dictionary, answer: session.answer).id(card.id)
                } else {
                    toolbar
                    FrontView(card: card, word: word, phrase: session.phrase, reveal: { session.isRevealed = true }, know: session.markKnown)
                }
            } else {
                toolbar
                empty
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .overlay(alignment: .top) { undoBanner }
        .animation(.default, value: session.undoable == nil)
        .sheet(isPresented: $showsDictionary, onDismiss: session.dictionaryClosed) { DictionaryView(importer: session.importer) }
        .sheet(isPresented: $showsNumbers) { NumbersView(store: session.store) }
        .sheet(isPresented: $showsSettings) { SettingsView(importer: session.importer) }
        .sheet(item: $lesson, onDismiss: session.dictionaryClosed) { open in
            NavigationStack {
                LessonView(importer: session.importer, lesson: open.lesson)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { self.lesson = nil } } }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { session.resume() }
            if scenePhase == .background {
                session.updateWidget()
                session.importer.cloud.save(session.store)
            }
        }
        .onOpenURL { url in
            guard let id = WidgetWords.card(from: url) else { return }
            showsDictionary = false
            showsSettings = false
            showsNumbers = false
            lesson = nil
            session.open(id)
        }
        .alert(session.error ?? "", isPresented: Binding(
            get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {}
        .alert("Вернуть карточки из iCloud?", isPresented: Binding(
            get: { session.offered != nil }, set: { if !$0 { session.offered = nil } }), presenting: session.offered) { copy in
            Button("Вернуть") { session.restore(copy) }
            Button("Не сейчас", role: .cancel) {}
        } message: { Text("Копия от \($0.date.formatted(date: .long, time: .shortened)). Вернуть её можно и позже, в настройках.") }
    }

    private var toolbar: some View {
        HStack {
            Button { showsDictionary = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(Color.panel, in: .circle)
            }
            .accessibilityLabel("Словарь")
            Button { showsNumbers = true } label: {
                Image(systemName: "textformat.123")
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(Color.panel, in: .circle)
            }
            .accessibilityLabel("Числа")
            Spacer()
            status
            Spacer()
            CaptureButton(importer: session.importer)
        }
    }

    /// Плашка урока. Тап по ней не обязателен.
    @ViewBuilder private var status: some View {
        let importer = session.importer
        if let notice = importer.notice {
            Button {
                importer.notice = nil
                if notice.failure?.needsSettings == true { showsSettings = true } else {
                    lesson = notice.lesson.flatMap { try? session.store.lesson($0) }.map(OpenLesson.init)
                }
            } label: {
                Text(notice.text)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(notice.failure == nil ? Color.link : Color.exception)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .background(Color.panel, in: .capsule)
            }
            .task(id: [notice.id.uuidString, "\(scenePhase)"]) {
                // Ответ мог прийти, пока приложение закрыто: плашка дождётся человека.
                guard scenePhase == .active else { return }
                AccessibilityNotification.Announcement(notice.text).post()
                // Ошибка ждёт ответа, остальное уходит само.
                guard notice.failure == nil else { return }
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled, importer.notice?.id == notice.id { importer.notice = nil }
            }
        } else if importer.active > 0 {
            Button { lesson = importer.sending.map(OpenLesson.init) } label: {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Разбираю фото").font(.callout).foregroundStyle(Color.muted)
                }
                .frame(minHeight: 48)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var empty: some View {
        VStack(spacing: 24) {
            Text("На сегодня всё")
                .font(.title.weight(.semibold))
                .multilineTextAlignment(.center)
            VStack(spacing: 12) {
                if session.hasOwnNewWords { portion("Ещё \(Config.newWordsPerDay) слов", session.more) }
                portion("Слова из словаря", session.moreFromDictionary)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func portion(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.link)
                .padding(.horizontal, 24)
                .frame(minHeight: 48)
                .background(Color.panel, in: .capsule)
        }
    }

    @ViewBuilder private var undoBanner: some View {
        if session.undoable != nil {
            Button(action: session.undo) {
                Label("Отменить", systemImage: "arrow.uturn.backward")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.link)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 48)
                    .background(Color.panel, in: .capsule)
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            }
            .accessibilityHint("Вернуть карточку и поставить другую оценку")
            .padding(.top, 12)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

struct FrontView: View {
    let card: Card
    let word: Word
    let phrase: Phrase?
    let reveal: () -> Void
    let know: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var phraseSize = 52.0

    var body: some View {
        VStack(spacing: 0) {
            question
            if card.state.status != .known {
                Button(action: know) {
                    VStack(spacing: 4) {
                        Image(systemName: "chevron.up").accessibilityHidden(true)
                        Text("Уже знаю")
                    }
                    .font(.callout)
                    .foregroundStyle(Color.muted)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Спросить снова через 10 дней или позже")
            }
        }
        .highPriorityGesture(DragGesture(minimumDistance: 30).onEnded { drag in
            if drag.translation.height < -80, abs(drag.translation.width) < 80 { know() }
        })
    }

    private var question: some View {
        Button(action: reveal) {
            VStack(spacing: 28) {
                if let phrase {
                    Text("Скажи на иврите").font(.callout).foregroundStyle(Color.muted)
                    Text(phrase.ru)
                        .font(.system(size: phraseSize, weight: .semibold))
                        .minimumScaleFactor(0.5)
                        .multilineTextAlignment(.center)
                } else if card.type == .recall {
                    Text(word.ru.joined(separator: ", "))
                        .font(.system(.largeTitle, weight: .semibold))
                        .multilineTextAlignment(.center)
                } else {
                    HebrewText(word.front, size: 124)
                        .lineLimit(1)
                }
                Text("Вспомни и нажми")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Показать ответ")
    }
}

struct BackView: View {
    let word: Word
    let dictionary: WordDictionary?
    let answer: (Rating) -> Void
    @State private var speaker = Speaker()
    @State private var showsTranslit = false
    @State private var showsForms = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    heading
                    if let plural = word.plural { pluralPanel(plural) }
                    if !forms.isEmpty {
                        Button("Все формы") { showsForms = true }
                            .font(.callout)
                            .foregroundStyle(Color.link)
                            .frame(minHeight: 44)
                    }
                    if let antonym = word.antonym {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("Противоположное").foregroundStyle(Color.muted)
                            HebrewText(antonym, size: 28, relativeTo: .title)
                        }
                        .font(.callout)
                        .accessibilityElement(children: .combine)
                    }
                    ForEach(word.examples, id: \.self) { example in
                        let lines = example.split(separator: "\n", maxSplits: 1).map(String.init)
                        VStack(spacing: 4) {
                            HebrewText(lines[0], size: 28, weight: .regular, relativeTo: .title).multilineTextAlignment(.center)
                            if lines.count > 1 { Text(lines[1]).font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        RatingButtons(answer: answer)
        .sheet(isPresented: $showsForms) { FormsView(word: word, forms: forms) }
    }

    /// У существительного форма одна, и она уже на обороте.
    private var forms: [WordForm] {
        guard word.kind != .noun, let ref = word.lemmaRef else { return [] }
        return dictionary?.forms(ref) ?? []
    }

    private var pluralNote: String? {
        if word.isException == true {
            return word.gender == .masculine
                ? "Исключение: у мужского рода обычно окончание «-им»" : "Исключение: у женского рода обычно окончание «-от»"
        }
        return word.lemmaRef.flatMap { dictionary?.lemma($0) }?.vowelChange == true ? "Меняются гласные" : nil
    }

    private var heading: some View {
        VStack(spacing: 8) {
            HebrewText(word.vocalized ?? word.plain, size: 80).lineLimit(1)
            HStack(spacing: 4) {
                if let translit = word.translit {
                    if word.hidesHints && !showsTranslit {
                        Button("Показать чтение") { showsTranslit = true }
                            .foregroundStyle(Color.link)
                            .frame(minHeight: 44)
                    } else {
                        Text(translit).foregroundStyle(Color.muted)
                    }
                }
                if speaker.isAvailable {
                    Button { speaker.say(word.vocalized ?? word.plain, reading: word.translit) } label: {
                        Image(systemName: "speaker.wave.1")
                            .foregroundStyle(Color.link)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Послушать")
                }
            }
            .font(.body)
            Text(word.ru.joined(separator: ", "))
                .font(.system(.largeTitle, weight: .semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func pluralPanel(_ plural: WordForm) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(word.lemmaRef.flatMap { dictionary?.lemma($0) }?.pluralLabel ?? "Много").foregroundStyle(Color.muted)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if let translit = plural.translit { Text(translit) }
                    HebrewText(plural.vocalized ?? plural.plain, size: 30, weight: .semibold, relativeTo: .title).lineLimit(1)
                }
                .foregroundStyle(word.isException == true ? Color.exception : Color.ink)
            }
            if let pluralNote {
                Text(pluralNote)
                    .font(.subheadline)
                    .foregroundStyle(word.isException == true ? Color.exception : Color.muted)
            }
        }
        .font(.callout)
        .padding(20)
        .background(Color.panel, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

}

struct RatingButtons: View {
    let answer: (Rating) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 12) { buttons }
        }
        .padding(.top, 12)
    }

    @ViewBuilder private var buttons: some View {
        rate("Не помню", .again, fill: .panel, text: .ink)
        rate("Помню", .good, fill: .primaryFill, text: .white)
    }

    private func rate(_ title: String, _ rating: Rating, fill: Color, text: Color) -> some View {
        Button { answer(rating) } label: {
            Text(title)
                .font(.title3.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(fill, in: .rect(cornerRadius: 20))
                .foregroundStyle(text)
        }
    }
}
