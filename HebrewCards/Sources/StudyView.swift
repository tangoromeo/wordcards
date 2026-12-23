import HebrewCardsKit
import SwiftUI

struct StudyView: View {
    @Bindable var session: Session
    @State private var showsDictionary = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if let card = session.card, let word = card.word {
                if session.isRevealed {
                    BackView(word: word, dictionary: session.store.dictionary, answer: session.answer).id(card.id)
                } else {
                    toolbar
                    FrontView(card: card, word: word, reveal: { session.isRevealed = true }, know: session.markKnown)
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
        .sheet(isPresented: $showsDictionary, onDismiss: session.dictionaryClosed) { DictionaryView(store: session.store) }
        .onChange(of: scenePhase) { if scenePhase == .active { session.refresh() } }
        .alert(session.error ?? "", isPresented: Binding(
            get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {}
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
            Spacer()
        }
    }

    private var empty: some View {
        Text("На сегодня всё")
            .font(.title.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity)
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
    let reveal: () -> Void
    let know: () -> Void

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
        .simultaneousGesture(DragGesture(minimumDistance: 60).onEnded { drag in
            if drag.translation.height < -80, abs(drag.translation.width) < 80 { know() }
        })
    }

    private var question: some View {
        Button(action: reveal) {
            VStack(spacing: 28) {
                if card.type == .recall {
                    Text(word.ru.joined(separator: ", "))
                        .font(.system(.largeTitle, weight: .semibold))
                        .multilineTextAlignment(.center)
                } else {
                    HebrewText(word.hidesHints ? word.plain : word.vocalized ?? word.plain, size: 124)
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
                    ForEach(word.examples, id: \.self) { HebrewText($0, size: 28, weight: .regular, relativeTo: .title) }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 12) { buttons }
        }
        .padding(.top, 12)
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
                    Button { speaker.say(word.vocalized ?? word.plain) } label: {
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
                Text("Много").foregroundStyle(Color.muted)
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
