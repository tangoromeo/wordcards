import HebrewCardsKit
import PhotosUI
import SwiftUI
import VisionKit

/// Камера на экране карточки: снимок, «Фото» или вставленный текст.
struct CaptureButton: View {
    let importer: Importer
    @State private var showsCamera = false
    @State private var showsPhotos = false
    @State private var showsText = false
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        Menu {
            if VNDocumentCameraViewController.isSupported {
                Button("Снять страницу", systemImage: "camera") { showsCamera = true }
            }
            Button("Выбрать из Фото", systemImage: "photo.on.rectangle") { showsPhotos = true }
            Button("Вставить текст", systemImage: "doc.on.clipboard") { showsText = true }
        } label: {
            Image(systemName: "camera")
                .font(.system(size: 20, weight: .medium))
                .frame(width: 48, height: 48)
                .background(Color.panel, in: .circle)
        }
        .accessibilityLabel("Добавить урок")
        .fullScreenCover(isPresented: $showsCamera) {
            PageCamera { photos in
                showsCamera = false
                if !photos.isEmpty { Task { await importer.add(photos: photos) } }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showsPhotos, selection: $picked, maxSelectionCount: 8, matching: .images)
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            Task {
                var photos: [Data] = []
                for item in items { if let data = try? await item.loadTransferable(type: Data.self) { photos.append(data) } }
                await importer.add(photos: photos)
            }
        }
        .sheet(isPresented: $showsText) { PasteTextView(send: importer.add(text:)) }
    }
}

private struct PasteTextView: View {
    let send: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 16)
                .accessibilityLabel("Текст урока")
                .navigationTitle("Текст урока")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Разобрать") {
                            send(text)
                            dismiss()
                        }
                        .disabled(!Hebrew.hasLetters(text))
                        .opacity(Hebrew.hasLetters(text) ? 1 : 0.35)
                    }
                }
        }
    }
}

/// Системный сканер: сам находит страницу, выравнивает и снимает несколько подряд.
private struct PageCamera: UIViewControllerRepresentable {
    let done: ([Data]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let done: ([Data]) -> Void
        init(done: @escaping ([Data]) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<min(scan.pageCount, 8)).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.95) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}
