import SwiftUI
import PhotosUI
import CoreImage
import UIKit
import Combine
import UniformTypeIdentifiers

@main
struct SketchifyApp: App {
    @StateObject private var library = SketchLibraryStore()

    var body: some Scene {
        WindowGroup {
            RootTabView(library: library)
        }
    }
}

enum SketchStyle: String, CaseIterable, Identifiable, Codable {
    case charcoal = "Charcoal"
    case coloredPencil = "Colored Pencil"
    case watercolor = "Watercolor"
    case crosshatch = "Crosshatch"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .charcoal: "Bold strokes and deeper shadows"
        case .coloredPencil: "Layered colored strokes on paper"
        case .watercolor: "Soft washes with flowing edges"
        case .crosshatch: "Shadows built from intersecting lines"
        }
    }

    var symbol: String {
        switch self {
        case .charcoal: "scribble.variable"
        case .coloredPencil: "paintbrush.pointed"
        case .watercolor: "drop.fill"
        case .crosshatch: "line.3.horizontal.decrease"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let storedValue = try container.decode(String.self)
        self = SketchStyle(rawValue: storedValue) ?? (storedValue == "Graphite" ? .coloredPencil : .charcoal)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

@MainActor
final class SketchifyViewModel: ObservableObject {
    @Published var selectedItem: PhotosPickerItem?
    @Published var originalImage: UIImage?
    @Published var resultImage: UIImage?
    @Published var colorizedResultImage: UIImage?
    @Published var style: SketchStyle?
    @Published var imageRevision = UUID()
    @Published var isProcessing = false
    @Published var errorMessage: String?
    @Published var shouldShowEditor = false

    private var processingID = UUID()

    func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        processingID = UUID()
        let requestID = processingID
        isProcessing = true
        errorMessage = nil
        resultImage = nil
        colorizedResultImage = nil
        style = nil

        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    throw SketchifyError.invalidImage
                }
                guard requestID == processingID else { return }
                loadImage(image)
            } catch {
                guard requestID == processingID else { return }
                isProcessing = false
                errorMessage = "Couldn't load that photo. Please try another image."
            }
            selectedItem = nil
        }
    }

    func loadImage(_ image: UIImage) {
        processingID = UUID()
        imageRevision = UUID()
        originalImage = image
        resultImage = nil
        colorizedResultImage = nil
        style = nil
        isProcessing = false
        errorMessage = nil
        shouldShowEditor = true
    }

    func changeStyle(_ newStyle: SketchStyle) {
        guard style != newStyle || resultImage == nil else { return }
        style = newStyle
        processCurrentImage()
    }

    func processCurrentImage() {
        guard let originalImage, let chosenStyle = style else {
            isProcessing = false
            return
        }
        processingID = UUID()
        let requestID = processingID
        isProcessing = true
        errorMessage = nil

        Task.detached(priority: .userInitiated) {
            do {
                let rendered = try SketchEngine.render(image: originalImage, style: chosenStyle)
                let colorized = try SketchEngine.colorizedSketch(source: originalImage, sketch: rendered, style: chosenStyle)
                await MainActor.run {
                    guard requestID == self.processingID else { return }
                    self.resultImage = rendered
                    self.colorizedResultImage = colorized
                    self.isProcessing = false
                }
            } catch {
                await MainActor.run {
                    guard requestID == self.processingID else { return }
                    self.isProcessing = false
                    self.errorMessage = "The sketch couldn't be generated. Please try another photo."
                }
            }
        }
    }

    func returnHome() {
        processingID = UUID()
        shouldShowEditor = false
        originalImage = nil
        resultImage = nil
        colorizedResultImage = nil
        style = nil
        isProcessing = false
        errorMessage = nil
    }
}

enum SketchifyError: Error {
    case invalidImage
    case processingFailed
}

private struct RootTabView: View {
    @ObservedObject var library: SketchLibraryStore

    var body: some View {
        TabView {
            HomeView(library: library)
                .tabItem { Label("Home", systemImage: "house") }
                .tag(0)

            LibraryView(library: library)
                .tabItem { Label("Library", systemImage: "square.grid.2x2") }
                .tag(1)
        }
    }
}

private struct HomeView: View {
    @ObservedObject var library: SketchLibraryStore
    @StateObject private var model = SketchifyViewModel()
    @State private var showingImportOptions = false
    @State private var showingPhotoPicker = false
    @State private var showingFileImporter = false
    @State private var showingCamera = false
    @State private var capturedImage: UIImage?

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sketchify")
                            .font(.largeTitle.bold())
                        Text("Turn a photograph into pieces of art.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 12)

                    Spacer(minLength: 24)

                    VStack(spacing: 18) {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .overlay {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(Color(uiColor: .separator).opacity(0.25), lineWidth: 1)
                            }
                            .overlay {
                                VStack(spacing: 14) {
                                    Image(systemName: "paintbrush.pointed")
                                        .font(.system(size: 42, weight: .light))
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                    Text("Your canvas is waiting")
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Choose a photo and turn it into a sketch.")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(24)
                            }
                            .frame(height: min(320, geometry.size.height * 0.38))

                        Button {
                            showingImportOptions = true
                        } label: {
                            Label("Choose a photo", systemImage: "plus")
                                .font(.body.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .controlSize(.large)
                        .accessibilityHint("Choose a photo from your library or browse files.")
                    }
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometry.size.height)
                .padding(.horizontal, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $model.shouldShowEditor) {
                SketchEditorView(model: model, library: library)
            }
            .onChange(of: model.shouldShowEditor) { _, isShowing in
                if !isShowing { model.returnHome() }
            }
            .onChange(of: model.selectedItem) { _, item in model.load(item) }
            .confirmationDialog("Choose a photo source", isPresented: $showingImportOptions, titleVisibility: .visible) {
                Button("Take Photo", systemImage: "camera") {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        showingCamera = true
                    } else {
                        model.errorMessage = "A camera isn't available here. Choose a photo from Photos or Files."
                    }
                }
                Button("Photo Library", systemImage: "photo.on.rectangle") { showingPhotoPicker = true }
                Button("Browse Files", systemImage: "folder") { showingFileImporter = true }
                Button("Cancel", role: .cancel) { }
            }
            .photosPicker(isPresented: $showingPhotoPicker, selection: $model.selectedItem, matching: .images)
            .sheet(isPresented: $showingCamera, onDismiss: {
                if let capturedImage {
                    model.loadImage(capturedImage)
                    self.capturedImage = nil
                }
            }) {
                CameraCaptureView(
                    onCapture: { capturedImage = $0; showingCamera = false },
                    onCancel: { showingCamera = false }
                )
                .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let didAccess = url.startAccessingSecurityScopedResource()
                    defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url, options: .mappedIfSafe)
                        guard let image = UIImage(data: data) else { throw SketchifyError.invalidImage }
                        model.loadImage(image)
                    } catch {
                        model.errorMessage = "Couldn't load that image. Please try another file."
                    }
                case .failure:
                    model.errorMessage = "File selection failed. Please try another image."
                }
            }
            .alert("Unable to create sketch", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "Please try again.")
            }
        }
    }

}

private enum SketchPreviewMode: String {
    case original
    case monochrome
    case colorized
}

private struct SketchEditorView: View {
    @ObservedObject var model: SketchifyViewModel
    @ObservedObject var library: SketchLibraryStore
    @State private var previewMode: SketchPreviewMode = .monochrome
    @State private var saved = false
    @State private var saveError: String?
    @State private var isReplayingDrawing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if model.originalImage != nil {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        if model.style == nil {
                            Color.white
                        } else if isReplayingDrawing,
                           let monochrome = model.resultImage,
                           let colorized = model.colorizedResultImage,
                           let style = model.style {
                            SketchStrokeReplayView(
                                image: previewMode == .colorized ? colorized : monochrome,
                                style: style
                            ) {
                                isReplayingDrawing = false
                            }
                            .padding(8)
                        } else if let previewImage = imageForSelectedPreview {
                            Image(uiImage: previewImage).resizable().scaledToFit().padding(8)
                        }
                        if model.isProcessing {
                            Rectangle().fill(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 20))
                            ProgressView("Creating your sketch…")
                                .padding(18)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 350)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    if model.style != nil {
                        Picker("Preview", selection: $previewMode) {
                            Text("Original").tag(SketchPreviewMode.original)
                            Text("B&W").tag(SketchPreviewMode.monochrome)
                            Text("Color").tag(SketchPreviewMode.colorized)
                        }
                        .pickerStyle(.segmented)
                        .disabled(model.resultImage == nil)
                        .onChange(of: previewMode) { _, _ in
                            isReplayingDrawing = false
                            saved = false
                        }
                    }

                    if model.style != nil, model.resultImage != nil, model.colorizedResultImage != nil {
                        Button {
                            isReplayingDrawing = true
                        } label: {
                            Label(
                                isReplayingDrawing ? "Drawing…" : "Watch it draw",
                                systemImage: isReplayingDrawing ? "pencil.tip" : "play.fill"
                            )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .disabled(model.isProcessing || isReplayingDrawing)
                        .accessibilityHint("Watch the sketch build stroke by stroke.")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Drawing style").font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(SketchStyle.allCases) { style in
                                let selected = model.style == style
                                Button {
                                    model.changeStyle(style)
                                    saved = false
                                    isReplayingDrawing = false
                                } label: {
                                    VStack(alignment: .leading, spacing: 9) {
                                        Image(systemName: style.symbol).font(.title2)
                                        Text(style.rawValue).font(.headline)
                                        Text(style.subtitle).font(.caption).multilineTextAlignment(.leading)
                                            .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 105, alignment: .leading)
                                    .padding(14)
                                    .foregroundStyle(selected ? .white : .primary)
                                    .background(selected ? Color.primary : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }

                    if previewMode != .original, let image = imageForSelectedPreview, let style = model.style {
                        Button {
                            do {
                                try library.save(image, style: style)
                                saved = true
                            } catch {
                                saveError = "Couldn't save this sketch. Please try again."
                            }
                        } label: {
                            Label(saved ? "Saved to Library" : "Save to Library", systemImage: saved ? "checkmark" : "bookmark")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(saved || model.isProcessing)

                    }

                    if let message = model.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("New Sketch")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.imageRevision) { _, _ in
            previewMode = .monochrome
            saved = false
            isReplayingDrawing = false
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.style != nil, let image = imageForSelectedPreview {
                    ShareLink(
                        item: Image(uiImage: image),
                        preview: SharePreview("My Sketchify artwork", image: Image(uiImage: image))
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share sketch")
                }
            }
        }
        .alert("Save failed", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "Please try again.")
        }
    }

    private var imageForSelectedPreview: UIImage? {
        switch previewMode {
        case .original: model.originalImage
        case .monochrome: model.resultImage
        case .colorized: model.colorizedResultImage
        }
    }
}

private struct LibraryView: View {
    @ObservedObject var library: SketchLibraryStore
    @State private var pendingDeletion: LibrarySketch?

    var body: some View {
        NavigationStack {
            Group {
                if library.items.isEmpty {
                    ContentUnavailableView("No Sketches Yet", systemImage: "square.grid.2x2", description: Text("Sketches you save will appear here."))
                } else {
                    List {
                        ForEach(library.items) { item in
                            NavigationLink {
                                SavedSketchView(item: item, library: library)
                            } label: {
                                SketchRow(item: item, library: library)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { pendingDeletion = item } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Library")
            .alert("Delete this sketch?", isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            )) {
                Button("Delete Sketch", role: .destructive) {
                    if let pendingDeletion { library.delete(pendingDeletion) }
                    pendingDeletion = nil
                }
                Button("Cancel", role: .cancel) { pendingDeletion = nil }
            } message: {
                Text("This action can't be undone.")
            }
        }
    }
}

private struct SketchRow: View {
    let item: LibrarySketch
    @ObservedObject var library: SketchLibraryStore

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let image = library.thumbnail(for: item) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                        .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.style.rawValue).font(.headline)
                Text(item.createdAt, format: .dateTime.month(.abbreviated).day().year())
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct SavedSketchView: View {
    let item: LibrarySketch
    @ObservedObject var library: SketchLibraryStore

    var body: some View {
        Group {
            if let image = library.image(for: item) {
                ScrollView {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(16)
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: Image(uiImage: image), preview: SharePreview("My Sketchify artwork", image: Image(uiImage: image))) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            } else {
                ContentUnavailableView("Sketch Unavailable", systemImage: "photo", description: Text("This saved image couldn't be opened."))
            }
        }
        .navigationTitle(item.style.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    RootTabView(library: SketchLibraryStore())
}
