# Задание для Cursor: тест на айфоне (этап 0)

**Зачем:** проверить два риска до основной разработки. Это одноразовое приложение, в проект `HebrewCards` код не переносить.

1. Читаются ли огласовки в виджете на lock screen.
2. Правильно ли голос Apple читает слова с огласовками.

Ничего сверх описанного не добавлять: ни базы, ни сети, ни настроек, ни тестов.

---

## Проект

Swift 6, SwiftUI, iOS 18.4+, только iPhone. Имя `NikudTest`. Два таргета: приложение и widget extension. App Group и другие capabilities не нужны.

Собрать проект через XcodeGen (`brew install xcodegen`, затем `xcodegen`). Перед сборкой подставить свой `DEVELOPMENT_TEAM` и префикс bundle id.

### project.yml
```yaml
name: NikudTest
options:
  bundleIdPrefix: com.example
  deploymentTarget:
    iOS: "18.4"
settings:
  base:
    SWIFT_VERSION: "6.0"
    DEVELOPMENT_TEAM: XXXXXXXXXX
    CODE_SIGN_STYLE: Automatic
    TARGETED_DEVICE_FAMILY: "1"
    MARKETING_VERSION: "1.0"
    CURRENT_PROJECT_VERSION: "1"
targets:
  NikudTest:
    type: application
    platform: iOS
    sources: [App]
    info:
      path: App/Info.plist
      properties:
        UILaunchScreen: {}
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.nikudtest
    dependencies:
      - target: NikudTestWidget
  NikudTestWidget:
    type: app-extension
    platform: iOS
    sources: [Widget]
    info:
      path: Widget/Info.plist
      properties:
        CFBundleDisplayName: NikudTest
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        NSExtension:
          NSExtensionPointIdentifier: com.apple.widgetkit-extension
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.nikudtest.widget
```

### Widget/NikudWidget.swift
```swift
import SwiftUI
import WidgetKit

private let words = ["קִיר", "תְּמוּנָה", "פְּרָחִים"]

struct WordEntry: TimelineEntry {
    let date: Date
    let word: String
}

struct WordProvider: TimelineProvider {
    func placeholder(in context: Context) -> WordEntry {
        WordEntry(date: .now, word: words[0])
    }

    func getSnapshot(in context: Context, completion: @escaping (WordEntry) -> Void) {
        completion(WordEntry(date: .now, word: words[1]))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WordEntry>) -> Void) {
        let start = Date.now
        let entries = (0..<36).map { i in
            WordEntry(date: start.addingTimeInterval(Double(i) * 300), word: words[i % words.count])
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct WordView: View {
    let word: String
    let size: CGFloat

    var body: some View {
        Text(word)
            .font(.system(size: size, weight: .semibold))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.layoutDirection, .rightToLeft)
            .containerBackground(.clear, for: .widget)
    }
}

struct LargeWordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "large", provider: WordProvider()) { entry in
            WordView(word: entry.word, size: 38)
        }
        .configurationDisplayName("Крупно, 38")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct SmallWordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "small", provider: WordProvider()) { entry in
            WordView(word: entry.word, size: 28)
        }
        .configurationDisplayName("Мельче, 28")
        .supportedFamilies([.accessoryRectangular])
    }
}

@main
struct NikudWidgets: WidgetBundle {
    var body: some Widget {
        LargeWordWidget()
        SmallWordWidget()
    }
}
```

### App/NikudTestApp.swift
```swift
import AVFoundation
import SwiftUI

struct Sample: Identifiable {
    let id = UUID()
    let text: String
    let expected: String
}

private let samples = [
    Sample(text: "סֵפֶר", expected: "сэ́фер, книга"),
    Sample(text: "סַפָּר", expected: "сапа́р, парикмахер"),
    Sample(text: "סִפֵּר", expected: "сипе́р, рассказал"),
    Sample(text: "ספר", expected: "без огласовок, для сравнения"),
    Sample(text: "קִירוֹת", expected: "киро́т, стены"),
    Sample(text: "חֲנוּת", expected: "хану́т, магазин"),
    Sample(text: "עוֹשֶׂה", expected: "осэ́, делает (он)"),
    Sample(text: "עוֹשָׂה", expected: "оса́, делает (она)"),
    Sample(text: "קִירוֹת גְּדוֹלִים", expected: "киро́т гдоли́м, большие стены"),
]

@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    func say(_ text: String, voice: AVSpeechSynthesisVoice?) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.4
        synthesizer.speak(utterance)
    }
}

@main
struct NikudTestApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var speaker = Speaker()
    @State private var voiceID = ""
    private let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("he") }

    var body: some View {
        List {
            Section("Голоса he: \(voices.count)") {
                if voices.isEmpty {
                    Text("Ивритских голосов нет. Скачать в настройках озвучивания iOS.")
                } else {
                    Picker("Голос", selection: $voiceID) {
                        ForEach(voices, id: \.identifier) { voice in
                            Text("\(voice.name), качество \(voice.quality.rawValue)").tag(voice.identifier)
                        }
                    }
                }
            }
            Section("Нажми и сравни") {
                ForEach(samples) { sample in
                    Button {
                        speaker.say(sample.text, voice: voices.first { $0.identifier == voiceID })
                    } label: {
                        HStack {
                            Text(sample.expected).font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Text(sample.text).font(.system(size: 30))
                        }
                    }
                    .disabled(voices.isEmpty)
                }
            }
        }
        .onAppear { voiceID = voices.first?.identifier ?? "" }
    }
}
```

---

## Что сделать руками

**Lock screen**
1. Запустить приложение один раз, заблокировать телефон, долго нажать на экран → «Настроить» → добавить под часы оба виджета: «Крупно» и «Мельче».
2. Слова меняются раз в 5 минут, всего три.
3. Посмотреть с расстояния вытянутой руки, не приближая: на обычных обоях, на пёстрых и на затемнённом экране, если модель его поддерживает.
4. Сделать снимки экрана всех трёх слов.

**Голос**
1. Нажать каждую строку, сравнить с подписью.
2. Если голосов несколько, проверить каждый.

## Как решать

| Результат | Решение для основного приложения |
|-----------|----------------------------------|
| Видно точку под ק и две точки под פ | огласовки в виджете оставляем |
| Видно только в крупном | крупный размер, длинные слова без огласовок |
| Не видно | в виджете без огласовок, омонимы на lock screen не показывать |
| Три варианта ספר звучат по-разному и верно | в голос подаём текст с огласовками |
| Звучат одинаково или невпопад | системный голос не использовать, звук из v1 убрать |

Результат записать в `NOTES.md` основного проекта.
