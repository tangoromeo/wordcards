import HebrewCardsKit
import SwiftUI

/// Раздел «Числа»: отдельно от карточек и дневного предела.
struct NumbersView: View {
    let store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("numberLevel") private var level = NumberLevel.ten
    @AppStorage("letterLevel") private var letters = LetterLevel.singles
    @AppStorage("itemLevel") private var itemLevel = ItemLevel.ten
    @AppStorage("clockLevel") private var clockLevel = ClockLevel.quarters
    @State private var items: [Countable] = []
    @State private var speaker = Speaker()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Числа", selection: $level) { ForEach(NumberLevel.allCases, id: \.self) { Text($0.title).tag($0) } }
                    row(.say) { Text("17") }
                    if speaker.isAvailable { row(.hear) { Image(systemName: "speaker.wave.1") } }
                    row(.sums) { Text("7 + 5") }
                } header: { Text("Счёт") } footer: { Text("Женский род: в нём считают, решают примеры и называют номера.") }
                Section {
                    Picker("Сколько", selection: $itemLevel) { ForEach(ItemLevel.allCases, id: \.self) { Text($0.title).tag($0) } }
                    row(.items) { Text("3 · книга") }.disabled(items.count < Countable.needed)
                    row(.ordinals) { Text("3-я · книга") }.disabled(items.filter(\.hasOrdinal).count < Countable.needed)
                    row(.mixed) { Text("3 или 3-я") }.disabled(items.count < Countable.needed)
                } header: { Text("С предметами") } footer: {
                    Text(items.count < Countable.needed
                        ? "Нужны хотя бы три существительных в карточках, у которых известны род и множественное."
                        : "Род числа зависит от предмета. Предметы из ваших карточек: \(items.count).")
                }
                Section {
                    Picker("Минуты", selection: $clockLevel) { ForEach(ClockLevel.allCases, id: \.self) { Text($0.title).tag($0) } }
                    row(.clock) { Text("7:30") }
                    if speaker.isAvailable { row(.hearClock) { Image(systemName: "speaker.wave.1") } }
                } header: { Text("Время") } footer: { Text("Часы в женском роде, минуты в мужском: слово «минут» в разговоре опускают.") }
                Section("Даты") {
                    row(.weekday) { Text("вторник") }
                    row(.date) { Text("5 марта") }
                }
                Section("Буквы-цифры") {
                    Picker("Буквы", selection: $letters) { ForEach(LetterLevel.allCases, id: \.self) { Text($0.title).tag($0) } }
                    row(.readLetters) { HebrewText("כ״ג", size: 17, weight: .regular, relativeTo: .body) }
                    row(.writeLetters) { Text("23") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.page)
            .navigationTitle("Числа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .navigationDestination(for: NumberExercise.self) { exercise in
                NumberDrillView(exercise: exercise, level: level, letters: letters, items: items, itemLevel: itemLevel, clockLevel: clockLevel,
                                speaker: speaker)
            }
            .onAppear { items = (try? store.countables()) ?? [] }
        }
    }

    private func row(_ exercise: NumberExercise, @ViewBuilder sample: () -> some View) -> some View {
        NavigationLink(value: exercise) {
            HStack {
                Text(exercise.title)
                Spacer()
                sample().foregroundStyle(Color.muted).accessibilityHidden(true)
            }
        }
    }
}

private extension NumberExercise {
    var title: String {
        switch self {
        case .say: "Сказать число"
        case .hear: "Число на слух"
        case .sums: "Примеры"
        case .items: "Число с предметом"
        case .ordinals: "Который по счёту"
        case .mixed: "Вперемешку"
        case .clock: "Который час"
        case .hearClock: "Время на слух"
        case .weekday: "День недели"
        case .date: "Дата"
        case .readLetters: "Буквы в число"
        case .writeLetters: "Число в буквы"
        }
    }

    var hint: String {
        switch self {
        case .say: "Скажи на иврите"
        case .hear: "Послушай и набери цифрами"
        case .sums: "Скажи пример с ответом на иврите"
        case .items: "Скажи на иврите, сколько"
        case .ordinals: "Скажи на иврите, который"
        case .mixed: "Скажи на иврите, сколько или который"
        case .clock: "Скажи время на иврите"
        case .hearClock: "Послушай и набери время, 7:30 это 730"
        case .weekday, .date: "Скажи на иврите"
        case .readLetters: "Набери цифрами"
        case .writeLetters: "Вспомни, как пишется буквами"
        }
    }
}

private extension NumberLevel {
    var title: String {
        switch self {
        case .ten: "0–10"
        case .teens: "11–19"
        case .tens: "20–99"
        case .hundreds: "Сотни"
        case .thousands: "Тысячи"
        }
    }
}

private extension ItemLevel {
    var title: String {
        switch self {
        case .ten: "1–10"
        case .teens: "11–19"
        case .tens: "20–99"
        }
    }
}

private extension ClockLevel {
    var title: String {
        switch self {
        case .quarters: "Четверти"
        case .fives: "По пять"
        }
    }
}

private extension LetterLevel {
    var title: String {
        switch self {
        case .singles: "По одной"
        case .tens: "11–99"
        case .hundreds: "101–799"
        }
    }
}

struct NumberDrillView: View {
    let exercise: NumberExercise
    let speaker: Speaker
    @State private var drill: NumberDrill
    @State private var task: NumberTask
    @State private var isRevealed = false
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    init(exercise: NumberExercise, level: NumberLevel, letters: LetterLevel, items: [Countable], itemLevel: ItemLevel, clockLevel: ClockLevel,
         speaker: Speaker) {
        self.exercise = exercise
        self.speaker = speaker
        var drill = NumberDrill(exercise, level: level, letters: letters, items: items, itemLevel: itemLevel, clockLevel: clockLevel)
        _task = State(initialValue: drill.next())
        _drill = State(initialValue: drill)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isRevealed {
                answer
                if exercise.isTyped { button("Дальше", action: next) } else {
                    RatingButtons { rating in
                        if rating == .again { drill.miss(task) }
                        next()
                    }
                }
            } else if exercise.isTyped {
                typing
            } else {
                recall
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .navigationTitle(exercise.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: ask)
    }

    // MARK: Вопрос

    private var recall: some View {
        Button { isRevealed = true } label: {
            VStack(spacing: 28) {
                Text(exercise.hint).font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                question
                Text("Вспомни и нажми").font(.callout).foregroundStyle(Color.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Показать ответ")
    }

    private var typing: some View {
        VStack(spacing: 20) {
            Text(exercise.hint).font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            if exercise.isHeard {
                Button(action: say) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.link)
                        .frame(width: 112, height: 112)
                        .background(Color.panel, in: .circle)
                }
                .accessibilityLabel("Послушать ещё раз")
            } else {
                question
            }
            TextField(exercise.isClock ? "Время" : "Число", text: $typed)
                .keyboardType(.numberPad)
                .focused($isTyping)
                .font(.system(.largeTitle, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.vertical, 10)
                .background(Color.panel, in: .rect(cornerRadius: 20))
                .onChange(of: typed) { if exercise.isClock { typed = ClockInput.format(typed) } }
            button("Проверить") {
                if typedNumber != task.number { drill.miss(task) }
                isTyping = false
                isRevealed = true
            }
            .disabled(typedNumber == nil)
            .opacity(typedNumber == nil ? 0.5 : 1)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var question: some View {
        if exercise == .readLetters {
            HebrewText(task.question, size: 96).lineLimit(1)
        } else if exercise.isAboutItems {
            // Перевод бывает длинным: «директор (женщина)».
            Text(task.question).font(.system(size: 44, weight: .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.5)
        } else {
            Text(task.question).font(.system(size: 72, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.3)
        }
    }

    // MARK: Ответ

    private var answer: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 20) {
                    if exercise.isTyped {
                        Text(verdict).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                            .onAppear { AccessibilityNotification.Announcement(verdict).post() }
                    } else {
                        Text(exercise == .sums ? task.note ?? "" : task.question).font(.title2).foregroundStyle(Color.muted)
                    }
                    HebrewText(exercise.isAboutLetters ? LetterNumber.text(task.number) : task.said.hebrew, size: exercise.isAboutLetters ? 96 : 48)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 4) {
                        Text(task.said.reading).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        if speaker.isAvailable {
                            Button(action: say) {
                                Image(systemName: "speaker.wave.1").foregroundStyle(Color.link).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Послушать")
                        }
                    }
                    if let item = task.item {
                        VStack(spacing: 8) {
                            HebrewText(item.one.hebrew, size: 28, relativeTo: .title)
                            Text(item.one.reading).foregroundStyle(Color.muted)
                            Text(task.note ?? "").multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .background(Color.panel, in: .rect(cornerRadius: 20))
                    }
                    if exercise.isAboutLetters || exercise.isClock || exercise == .date, let note = task.note {
                        Text(note).foregroundStyle(Color.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var verdict: String {
        func text(_ number: Int) -> String { exercise.isClock ? HebrewClock.text(number) : String(number) }
        return typedNumber == task.number ? "Верно: \(text(task.number))" : "Это \(text(task.number)), а не \(text(typedNumber ?? 0))"
    }

    private var typedNumber: Int? { exercise.isClock ? ClockInput.number(typed) : Int(typed) }

    // MARK: Действия

    private func next() {
        task = drill.next()
        typed = ""
        isRevealed = false
        ask()
    }

    private func ask() {
        guard exercise.isTyped, !isRevealed else { return }
        isTyping = true
        if exercise.isHeard { say() }
    }

    private func say() { speaker.say(task.said.voice, reading: task.said.reading) }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.title3.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Color.primaryFill, in: .rect(cornerRadius: 20))
                .foregroundStyle(.white)
        }
        .padding(.top, 12)
    }
}
