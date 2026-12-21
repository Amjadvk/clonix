import Foundation

/// Persists the list of clones Clonix has created to a JSON file.
@MainActor
final class CloneStore: ObservableObject {
    @Published private(set) var records: [CloneRecord] = []

    private let fileURL: URL

    init() {
        let support = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clonix", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.fileURL = support.appendingPathComponent("clones.json")
        load()
    }

    func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? decoder.decode([CloneRecord].self, from: data)
        else { return }
        records = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    func add(_ record: CloneRecord) {
        records.insert(record, at: 0)
        save()
    }

    func update(_ record: CloneRecord) {
        guard let i = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[i] = record
        save()
    }

    func remove(_ record: CloneRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
