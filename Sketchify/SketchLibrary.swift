import Combine
import Foundation
import UIKit

struct LibrarySketch: Codable, Identifiable, Hashable {
    let id: UUID
    let createdAt: Date
    let style: SketchStyle
    let fileName: String

    init(id: UUID = UUID(), createdAt: Date = .now, style: SketchStyle) {
        self.id = id
        self.createdAt = createdAt
        self.style = style
        self.fileName = "\(id.uuidString).jpg"
    }
}

@MainActor
final class SketchLibraryStore: ObservableObject {
    @Published private(set) var items: [LibrarySketch] = []

    private let fileManager = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var directory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SketchLibrary", isDirectory: true)
    }

    private var indexURL: URL {
        directory.appendingPathComponent("index.json")
    }

    init() {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Data(contentsOf: indexURL)
            items = try decoder.decode([LibrarySketch].self, from: data)
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            items = []
        }
    }

    func save(_ image: UIImage, style: SketchStyle) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let item = LibrarySketch(style: style)
        let imageURL = directory.appendingPathComponent(item.fileName)
        guard let data = image.jpegData(compressionQuality: 0.96) else {
            throw SketchifyError.processingFailed
        }
        try data.write(to: imageURL, options: .atomic)
        items.insert(item, at: 0)
        do {
            try persistIndex()
        } catch {
            items.removeAll { $0.id == item.id }
            try? fileManager.removeItem(at: imageURL)
            throw error
        }
    }

    func delete(_ item: LibrarySketch) {
        let imageURL = directory.appendingPathComponent(item.fileName)
        do {
            if fileManager.fileExists(atPath: imageURL.path) {
                try fileManager.removeItem(at: imageURL)
            }
            let previousItems = items
            items.removeAll { $0.id == item.id }
            do {
                try persistIndex()
            } catch {
                items = previousItems
            }
        } catch {
            // Keep the item visible if the file could not be removed.
        }
    }

    func image(for item: LibrarySketch) -> UIImage? {
        UIImage(contentsOfFile: directory.appendingPathComponent(item.fileName).path)
    }

    func thumbnail(for item: LibrarySketch) -> UIImage? {
        guard let image = image(for: item) else { return nil }
        let maxSide: CGFloat = 240
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func persistIndex() throws {
        let data = try encoder.encode(items)
        try data.write(to: indexURL, options: .atomic)
    }
}
