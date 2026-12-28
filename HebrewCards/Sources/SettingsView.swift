import HebrewCardsKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let importer: Importer
    @State private var key = ""
    @State private var hasKey = Keychain.apiKey != nil
    @State private var model = Importer.model
    @State private var result: String?
    @State private var isChecking = false
    @State private var export: ArchiveFile?
    @State private var showsImport = false
    @State private var archive: Archive?
    @State private var fileMessage: String?
    @State private var isDownloading = false
    @State private var cloudMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(hasKey ? "Ключ сохранён, можно вставить новый" : "Ключ, начинается с sk-or-", text: $key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !key.isEmpty { Button("Сохранить и проверить", action: save).disabled(isChecking) }
                    if !hasKey, key.isEmpty { Button("Взять ключ из LLMTranslate", action: borrow).disabled(isChecking) }
                    if hasKey, key.isEmpty {
                        Button("Проверить ключ") { check() }.disabled(isChecking)
                        Button("Удалить ключ", role: .destructive) {
                            Keychain.setKey("")
                            hasKey = false
                            result = nil
                        }
                    }
                    if isChecking { ProgressView() } else if let result { Text(result) }
                } header: { Text("API-ключ OpenRouter") } footer: {
                    Text("Каждое фото и каждое слово, найденное через нейросеть, оплачиваются с вашего счёта OpenRouter. Ключ хранится в Keychain этого телефона. Фото идут через OpenRouter в Anthropic, там они могут храниться до 30 дней. При поиске слова уходит только само слово.")
                }
                Section("Модель") {
                    Picker("Модель", selection: $model) {
                        ForEach(LessonModel.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
                Section {
                    Button("Сохранить в файл", action: makeExport)
                    Button("Восстановить из файла") { showsImport = true }
                    if let fileMessage { Text(fileMessage) }
                } header: { Text("Копия карточек") } footer: {
                    Text("В файле все слова, прогресс и вырезки с фото. Ключа в нём нет. Храните его не только в этом телефоне.")
                }
                Section {
                    if let last = importer.cloud.copies.first {
                        LabeledContent("Последняя копия", value: name(last))
                        Menu("Восстановить из iCloud") {
                            ForEach(importer.cloud.copies) { copy in Button(name(copy)) { download(copy) } }
                        }
                        .disabled(isDownloading)
                    } else {
                        Text(importer.cloud.isAvailable == false ? "iCloud Drive выключен" : "Копий пока нет")
                    }
                    if isDownloading { ProgressView() } else if let cloudMessage { Text(cloudMessage) }
                } header: { Text("Копии в iCloud") } footer: {
                    Text("Раз в день, когда вы выходите из приложения, слова, прогресс и вырезки с фото сохраняются в ваш iCloud Drive, в папку «Карточки». Хранятся 7 последних копий. Ключа в них нет.")
                }
            }
            .task { await importer.cloud.start() }
            .fileExporter(
                isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }),
                document: export, contentType: .json, defaultFilename: "Карточки \(Date.now.formatted(.iso8601.year().month().day()))"
            ) { result in
                switch result {
                case .success: fileMessage = "Файл сохранён"
                case .failure: fileMessage = "Не удалось сохранить файл"
                }
            }
            .fileImporter(isPresented: $showsImport, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { read(url) }
            }
            .alert("Заменить все карточки?", isPresented: Binding(get: { archive != nil }, set: { if !$0 { archive = nil } }), presenting: archive) { archive in
                Button("Заменить", role: .destructive) { importer.onRestore(archive) }
                Button("Отмена", role: .cancel) {}
            } message: { Text("Слов в копии: \($0.wordCount). Всё, что сейчас в приложении, будет заменено.") }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .onChange(of: model) { Importer.model = model }
        }
    }

    private func makeExport() {
        do { export = ArchiveFile(data: try importer.store.archive().data()) } catch { fileMessage = "Не удалось собрать файл" }
    }

    private func read(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do { archive = try Archive(data: Data(contentsOf: url)) } catch Archive.Failure.newer {
            fileMessage = "Файл сделан в более новой версии приложения"
        } catch { fileMessage = "Это не копия карточек или файл повреждён" }
    }

    private func name(_ copy: CloudCopy) -> String { copy.date.formatted(date: .abbreviated, time: .shortened) }

    private func download(_ copy: CloudCopy) {
        isDownloading = true
        cloudMessage = nil
        Task {
            defer { isDownloading = false }
            do { archive = try await Task.detached { try copy.archive() }.value } catch Archive.Failure.newer {
                cloudMessage = "Копия сделана в более новой версии приложения"
            } catch { cloudMessage = "Не удалось прочитать копию. Проверьте сеть и попробуйте ещё раз." }
        }
    }

    private func borrow() {
        guard let found = Keychain.translatorKey else {
            result = "В LLMTranslate нет ключа OpenRouter"
            return
        }
        key = found
        save()
    }

    private func save() {
        guard Keychain.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            result = "Не удалось сохранить ключ"
            return
        }
        key = ""
        hasKey = true
        check()
    }

    private func check() {
        guard let saved = Keychain.apiKey else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            guard let (data, response) = try? await URLSession.shared.data(for: LessonRequest.check(key: saved)),
                  let status = (response as? HTTPURLResponse)?.statusCode else {
                result = "Ключ сохранён, но проверить не удалось: нет сети"
                return
            }
            result = status == 200 ? "Ключ работает" : LessonRequest.failure(data, status: status).text
            if status == 200 { importer.settingsChanged() }
        }
    }
}

struct ArchiveFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
