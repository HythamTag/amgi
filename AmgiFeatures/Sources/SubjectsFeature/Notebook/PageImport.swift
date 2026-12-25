//
//  PageImport.swift
//  SubjectsFeature
//

import PhotosUI
import SwiftUI
import Theme
import UniformTypeIdentifiers
import VisionKit

/// Where a printed page can come from.
enum PageSource: Identifiable {
    case files, photos, camera

    var id: Self { self }

    @MainActor static var canScan: Bool { VNDocumentCameraViewController.isSupported }
}

/// A PDF or a picture that someone chose.
struct PickedPage: Sendable {
    var name: String
    var data: Data
}

/// The same three choices wherever a page can come from outside.
struct PageSourceButtons: View {
    /// For a picture on a page, not for whole pages.
    var isPicture = false
    let onChoose: (PageSource) -> Void

    var body: some View {
        Button(isPicture ? L("From Files…") : L("PDF or Picture…"), systemImage: isPicture ? "folder" : "doc") { onChoose(.files) }
        Button(L("Photo…"), systemImage: "photo") { onChoose(.photos) }
        if PageSource.canScan {
            Button(L("Scan Paper…"), systemImage: "doc.viewfinder") { onChoose(.camera) }
        }
    }
}

extension View {
    func pageImporter(
        _ source: Binding<PageSource?>, isPicture: Bool = false, onPick: @escaping ([PickedPage]) -> Void, onError: @escaping (any Error) -> Void
    ) -> some View {
        modifier(PageImporter(source: source, isPicture: isPicture, onPick: onPick, onError: onError))
    }
}

private struct PageImporter: ViewModifier {
    @Binding var source: PageSource?
    let isPicture: Bool
    let onPick: ([PickedPage]) -> Void
    let onError: (any Error) -> Void

    @State private var photos: [PhotosPickerItem] = []

    private func shows(_ wanted: PageSource) -> Binding<Bool> {
        Binding(get: { source == wanted }, set: { if !$0, source == wanted { source = nil } })
    }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: shows(.files), allowedContentTypes: isPicture ? [.image] : [.pdf, .image], allowsMultipleSelection: true) { result in
                do {
                    onPick(try result.get().map(Self.read))
                } catch {
                    onError(error)
                }
            }
            .photosPicker(isPresented: shows(.photos), selection: $photos, matching: .images)
            .onChange(of: photos) { _, new in
                guard !new.isEmpty else { return }
                photos = []
                Task { await load(new) }
            }
            .fullScreenCover(isPresented: shows(.camera)) {
                PaperScanner { result in
                    source = nil
                    switch result {
                    case .success(let data?): onPick([PickedPage(name: L("Scan"), data: data)])
                    case .success: break
                    case .failure(let error): onError(error)
                    }
                }
                .ignoresSafeArea()
            }
    }

    private static func read(_ url: URL) throws -> PickedPage {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return PickedPage(name: url.deletingPathExtension().lastPathComponent, data: try Data(contentsOf: url))
    }

    private func load(_ items: [PhotosPickerItem]) async {
        var pages: [PickedPage] = []
        do {
            for item in items {
                if let data = try await item.loadTransferable(type: Data.self) {
                    pages.append(PickedPage(name: L("Photo"), data: data))
                }
            }
        } catch {
            onError(error)
        }
        if !pages.isEmpty { onPick(pages) }
    }
}

/// Finds the edges of a sheet in the camera and makes it flat.
private struct PaperScanner: UIViewControllerRepresentable {
    /// A PDF with all scanned sheets, or `nil` when nothing was scanned.
    let onEnd: (Result<Data?, any Error>) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onEnd: onEnd) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onEnd: (Result<Data?, any Error>) -> Void

        init(onEnd: @escaping (Result<Data?, any Error>) -> Void) { self.onEnd = onEnd }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onEnd(.success(PrintedPages.pdf(from: (0..<scan.pageCount).map { scan.imageOfPage(at: $0) })))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onEnd(.success(nil))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            onEnd(.failure(error))
        }
    }
}
