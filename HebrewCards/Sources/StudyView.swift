import HebrewCardsKit
import SwiftUI

struct StudyView: View {
    @Bindable var session: Session
    @State private var isAdding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if let card = session.card, let word = card.word {
                if session.isRevealed {
                    BackView(word: word, answer: session.answer).id(card.id)
                } else {
                    toolbar
                    FrontView(card: card, word: word) { session.isRevealed = true }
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
        .sheet(isPresented: $isAdding, onDismiss: session.refresh) { AddWordView(store: session.store) }
        .onChange(of: scenePhase) { if scenePhase == .active { session.refresh() } }
        .alert(session.error ?? "", isPresented: Binding(
            get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {}
    }

    private var toolbar: some View {
        HStack {
            Spacer()
            Button { isAdding = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(Color.panel, in: .circle)
            }
            .accessibilityLabel("Добавить слово")
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text(session.hasWords ? "На сегодня всё" : "Пока нет слов")
                .font(.title.weight(.semibold))
            if !session.hasWords {
                Button("Добавить слово") { isAdding = true }
                    .font(.title3)
                    .foregroundStyle(Color.link)
                    .frame(minHeight: 44)
            }
        }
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

    var body: some View {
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
    let answer: (Rating) -> Void
    @State private var speaker = Speaker()
    @State private var showsTranslit = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    heading
                    if let plural = word.plural { pluralPanel(plural) }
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
        HStack {
            Text("Много").foregroundStyle(Color.muted)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let translit = plural.translit { Text(translit) }
                HebrewText(plural.vocalized ?? plural.plain, size: 30, weight: .semibold, relativeTo: .title)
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
