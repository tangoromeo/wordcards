import HebrewCardsKit
import SwiftUI

/// Спорное слово на месте карточки: один тап, и оно начинает учиться.
struct CheckView: View {
    let store: Store
    let word: Word
    let check: NeedsCheck
    let choose: (WordDraft) -> Void
    let discard: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    CropView(store: store, word: word)
                    Text(check.reason)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    CheckOptions(check: check, choose: choose, discard: discard)
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct CheckOptions: View {
    let check: NeedsCheck
    let choose: (WordDraft) -> Void
    /// Ни один вариант не нужен: слово не учить.
    let discard: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ForEach(check.options, id: \.self) { option in
                Button { choose(option) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let origin = check.origin(option) {
                                Text(origin).font(.footnote.weight(.semibold)).foregroundStyle(Color.muted)
                            }
                            Text(option.ru).multilineTextAlignment(.leading)
                            if !option.translit.isEmpty {
                                Text(option.translit).font(.subheadline).foregroundStyle(Color.muted)
                            }
                        }
                        Spacer()
                        HebrewText(option.hebrew, size: 30, relativeTo: .title).lineLimit(1)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .background(Color.panel, in: .rect(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.muted.opacity(0.25)) }
                    .foregroundStyle(Color.ink)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
            }
            Button(action: discard) {
                Label("Не добавлять", systemImage: "xmark")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Color.exception)
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.exception.opacity(0.4)) }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Слово не попадёт в карточки")
        }
    }
}

/// Вырезка строки, а если её нет, вся страница. По тапу страница открывается крупно.
struct CropView: View {
    let store: Store
    let word: Word
    @State private var showsPage = false
    // Картинки читаются один раз. В `body` слово не трогать: после «Не добавлять» экран может
    // перерисоваться, когда слова уже нет, и на iOS 27 такое чтение роняет приложение.
    @State private var crop: UIImage?
    @State private var page: UIImage?

    var body: some View {
        // Пустая группа не появляется на экране, и `onAppear` у неё не сработал бы.
        VStack(spacing: 0) { picture }
            .onAppear {
                crop = word.crop.flatMap(UIImage.init)
                page = word.lesson.flatMap { lesson in word.page.flatMap { store.photo(lesson, page: $0) } }.flatMap(UIImage.init)
            }
    }

    @ViewBuilder private var picture: some View {
        if let image = crop ?? page {
            Button { showsPage = true } label: {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    // Ограничена ширина, а не высота: иначе под узкой строкой остаётся пустое место.
                    .frame(maxWidth: (crop == nil ? 320 : 160) * image.size.width / image.size.height)
                    .clipShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(page == nil)
            .accessibilityLabel("Строка с фото")
            .accessibilityHint("Показать всю страницу")
            .fullScreenCover(isPresented: $showsPage) { if let page { PageView(image: page) } }
        }
    }
}

private struct PageView: View {
    let image: UIImage
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width * min(5, max(1, zoom * pinch)))
                        .frame(minHeight: proxy.size.height)
                        .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5 } }
                }
                .gesture(MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { zoom = min(5, max(1, zoom * $0.magnification)) })
            }
            .background(Color.page)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
    }
}
