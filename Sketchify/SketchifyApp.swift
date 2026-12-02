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
    case graphite = "Graphite"
    case charcoal = "Charcoal"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .graphite: "Fine lines and soft pencil shading"
        case .charcoal: "Bold strokes and deeper shadows"
        }
    }

    var symbol: String {
        switch self {
        case .graphite: "pencil.tip"
        case .charcoal: "scribble.variable"
        }
    }
}

@MainActor
final class SketchifyViewModel: ObservableObject {
    @Published var selectedItem: PhotosPickerItem?
    @Published var originalImage: UIImage?
    @Published var resultImage: UIImage?
    @Published var style: SketchStyle = .graphite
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
        originalImage = image
        resultImage = nil
        errorMessage = nil
        shouldShowEditor = true
        processCurrentImage()
    }

    func changeStyle(_ newStyle: SketchStyle) {
        guard style != newStyle else { return }
        style = newStyle
        processCurrentImage()
    }

    func processCurrentImage() {
        guard let originalImage else { return }
        processingID = UUID()
        let requestID = processingID
        let chosenStyle = style
        isProcessing = true
        errorMessage = nil

        Task.detached(priority: .userInitiated) {
            do {
                let rendered = try SketchEngine.render(image: originalImage, style: chosenStyle)
                await MainActor.run {
                    guard requestID == self.processingID else { return }
                    self.resultImage = rendered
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

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sketchify")
                            .font(.largeTitle.bold())
                        Text("Turn a photograph into a piece of pencil art.")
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
                                    Image(systemName: "pencil.tip.crop.circle")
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
                Button("Photo Library", systemImage: "photo.on.rectangle") { showingPhotoPicker = true }
                Button("Browse Files", systemImage: "folder") { showingFileImporter = true }
                Button("Cancel", role: .cancel) { }
            }
            .photosPicker(isPresented: $showingPhotoPicker, selection: $model.selectedItem, matching: .images)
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

private struct SketchEditorView: View {
    @ObservedObject var model: SketchifyViewModel
    @ObservedObject var library: SketchLibraryStore
    @State private var showingResult = true
    @State private var saved = false
    @State private var saveError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let original = model.originalImage {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        if showingResult, let result = model.resultImage {
                            Image(uiImage: result).resizable().scaledToFit().padding(8)
                        } else {
                            Image(uiImage: original).resizable().scaledToFit().padding(8)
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

                    Picker("Preview", selection: $showingResult) {
                        Text("Original").tag(false)
                        Text("Sketch").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.resultImage == nil)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Drawing style").font(.headline)
                        HStack(spacing: 12) {
                            ForEach(SketchStyle.allCases) { style in
                                let selected = model.style == style
                                Button {
                                    model.changeStyle(style)
                                    showingResult = true
                                    saved = false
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

                    if let image = model.resultImage {
                        Button {
                            do {
                                try library.save(image, style: model.style)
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
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let image = model.resultImage {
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
