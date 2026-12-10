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
        case .charcoal: "Bold strokes and deeper shadows."
        case .coloredPencil: "Layered colored strokes on paper."
        case .watercolor: "Soft washes with flowing edges."
        case .crosshatch: "Shadows built from intersecting lines."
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
    @Published var startsWithColorPreview = false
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
        startsWithColorPreview = false
        originalImage = image
        resultImage = nil
        colorizedResultImage = nil
        style = nil
        isProcessing = false
        errorMessage = nil
        shouldShowEditor = true
    }

    func loadDemo(_ image: UIImage, style demoStyle: SketchStyle) {
        loadImage(image)
        startsWithColorPreview = true
        style = demoStyle
        processCurrentImage()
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
                let rendered = try await SketchEngine.render(image: originalImage, style: chosenStyle)
                let colorized = try await SketchEngine.colorizedSketch(source: originalImage, sketch: rendered, style: chosenStyle)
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
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(library: library, selectedTab: $selectedTab)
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
    @Binding var selectedTab: Int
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
                            .frame(height: min(420, geometry.size.height * 0.5))

                        if let demoImage = UIImage(named: "DemoPhotograph") {
                            Button {
                                model.loadDemo(demoImage, style: .watercolor)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(uiImage: demoImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 62, height: 62)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Demo Mode")
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text("Sketch the photo in real-time.")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.right.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(.tint)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(uiColor: .secondarySystemGroupedBackground),
                                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the sample photo with Watercolor selected and starts creating the sketch.")
                        }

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
                SketchEditorView(model: model, library: library, selectedTab: $selectedTab)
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
    @Binding var selectedTab: Int
    @State private var previewMode: SketchPreviewMode = .monochrome
    @State private var isNamingDrawing = false
    @State private var drawingName = ""
    @State private var artistName = ""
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
                                image: replayImage ?? (previewMode == .colorized ? colorized : monochrome),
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

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 11) {
                            Image(systemName: "signature")
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .frame(width: 38, height: 38)
                                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Artist's Signature")
                                    .font(.headline)
                                Text("Appears as a monogram on your sketch.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 10) {
                            TextField("Artist's name (Optional)", text: $artistName)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .accessibilityHint("Your initials will appear at the bottom right of the finished sketch.")
                            if !artistName.isEmpty {
                                Button {
                                    artistName = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear artist name")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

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
                        Text("Drawing Style").font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(SketchStyle.allCases) { style in
                                let selected = model.style == style
                                Button {
                                    model.changeStyle(style)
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

                    if let message = model.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.red)
                    }
                    if let saveError {
                        Label(saveError, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("New Sketch")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.imageRevision, initial: true) { _, _ in
            previewMode = model.startsWithColorPreview ? .colorized : .monochrome
            drawingName = ""
            artistName = ""
            saveError = nil
            isReplayingDrawing = false
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if model.style != nil, let image = imageForSelectedPreview {
                    ShareLink(
                        item: Image(uiImage: image),
                        preview: SharePreview("My Sketchify artwork", image: Image(uiImage: image))
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share sketch")
                }
                if imageToSave != nil, model.style != nil {
                    Button {
                        drawingName = ""
                        saveError = nil
                        isNamingDrawing = true
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .accessibilityLabel("Save to Library")
                    .disabled(model.isProcessing)
                }
            }
        }
        .alert("Name this drawing", isPresented: $isNamingDrawing) {
            TextField("Drawing name", text: $drawingName)
                .textInputAutocapitalization(.sentences)
            Button("Cancel", role: .cancel) { }
            Button("Done", action: saveNamedDrawing)
                .disabled(drawingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Enter a name to save this drawing to your Library.")
        }
    }

    private var imageToSave: UIImage? {
        guard let style = model.style else { return nil }
        let baseImage = previewMode == .colorized ? model.colorizedResultImage : model.resultImage
        guard let baseImage else { return nil }
        return SketchImageUtilities.signedArtwork(baseImage, artist: artistName, style: style)
    }

    private var replayImage: UIImage? {
        guard let style = model.style else { return nil }
        let baseImage = previewMode == .colorized ? model.colorizedResultImage : model.resultImage
        guard let baseImage else { return nil }
        return SketchImageUtilities.signedArtwork(baseImage, artist: artistName, style: style)
    }

    private func saveNamedDrawing() {
        guard let image = imageToSave, let style = model.style else { return }
        let name = drawingName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try library.save(image, style: style, name: name)
            isNamingDrawing = false
            model.returnHome()
            selectedTab = 1
        } catch {
            isNamingDrawing = false
            saveError = "Couldn't save this drawing. Please try again."
        }
    }

    private var imageForSelectedPreview: UIImage? {
        guard let style = model.style else { return nil }
        let baseImage: UIImage?
        switch previewMode {
        case .original: return model.originalImage
        case .monochrome: baseImage = model.resultImage
        case .colorized: baseImage = model.colorizedResultImage
        }
        guard let baseImage else { return nil }
        return SketchImageUtilities.signedArtwork(baseImage, artist: artistName, style: style)
    }
}

private struct LibraryView: View {
    @ObservedObject var library: SketchLibraryStore
    @State private var pendingDeletion: LibrarySketch?
    @State private var isSelecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var showingBulkDeleteConfirmation = false
    @State private var editingItem: LibrarySketch?

    private var selectedItems: [LibrarySketch] {
        library.items.filter { selectedIDs.contains($0.id) }
    }

    private var selectedFileURLs: [URL] {
        selectedItems.map(library.fileURL(for:))
    }

    var body: some View {
        NavigationStack {
            Group {
                if library.items.isEmpty {
                    ContentUnavailableView("No Sketches Yet", systemImage: "square.grid.2x2", description: Text("Sketches you save will appear here."))
                } else {
                    List {
                        ForEach(library.items) { item in
                            if isSelecting {
                                Button {
                                    toggleSelection(for: item)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(selectedIDs.contains(item.id) ? Color.accentColor : Color.secondary)
                                        SketchRow(item: item, library: library)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            } else {
                                NavigationLink {
                                    SavedSketchView(item: item, library: library)
                                } label: {
                                    SketchRow(item: item, library: library)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button {
                                        editingItem = item
                                    } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    .tint(.blue)

                                    Button(role: .destructive) {
                                        pendingDeletion = item
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(isSelecting ? "\(selectedIDs.count) Selected" : "Library")
            .toolbar {
                if isSelecting {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            isSelecting = false
                            selectedIDs.removeAll()
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Select All", systemImage: "checkmark.circle") {
                                selectedIDs = Set(library.items.map(\.id))
                            }
                            Button("Deselect All", systemImage: "circle") {
                                selectedIDs.removeAll()
                            }
                            Divider()
                            ShareLink(items: selectedFileURLs) {
                                Label("Export", systemImage: "square.and.arrow.up")
                            }
                            .disabled(selectedIDs.isEmpty)
                            Button("Delete Selected", systemImage: "trash", role: .destructive) {
                                showingBulkDeleteConfirmation = true
                            }
                            .disabled(selectedIDs.isEmpty)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .accessibilityLabel("More selection actions")
                        }
                    }
                } else if !library.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Select") {
                            isSelecting = true
                            selectedIDs.removeAll()
                        }
                    }
                }
            }
            .sheet(item: $editingItem) { item in
                EditSketchNameView(item: item, library: library)
            }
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
            .confirmationDialog("Delete selected sketches?", isPresented: $showingBulkDeleteConfirmation, titleVisibility: .visible) {
                Button(selectedItems.count == 1 ? "Delete 1 Sketch" : "Delete \(selectedItems.count) Sketches", role: .destructive) {
                    let itemsToDelete = selectedItems
                    for item in itemsToDelete { library.delete(item) }
                    selectedIDs.removeAll()
                    isSelecting = false
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This action can't be undone.")
            }
        }
    }

    private func toggleSelection(for item: LibrarySketch) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }
}

private struct EditSketchNameView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var library: SketchLibraryStore
    let item: LibrarySketch
    @State private var name: String
    @State private var errorMessage: String?

    init(item: LibrarySketch, library: SketchLibraryStore) {
        self.item = item
        self.library = library
        _name = State(initialValue: item.displayName)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Drawing name", text: $name)
                    .textInputAutocapitalization(.sentences)
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .navigationTitle("Edit Name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: saveName)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func saveName() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try library.rename(item, to: trimmedName)
            dismiss()
        } catch {
            errorMessage = "Couldn't update this drawing's name. Please try again."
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
                Text(item.displayName).font(.headline)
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
                        ShareLink(item: Image(uiImage: image), preview: SharePreview(item.displayName, image: Image(uiImage: image))) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            } else {
                ContentUnavailableView("Sketch Unavailable", systemImage: "photo", description: Text("This saved image couldn't be opened."))
            }
        }
        .navigationTitle(item.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    RootTabView(library: SketchLibraryStore())
}
