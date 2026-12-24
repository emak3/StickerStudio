import Foundation

struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case importPack, exportPack }
    enum Outcome: String, Codable, Sendable { case success, failure }

    var id = UUID()
    var date = Date()
    var kind: Kind
    var outcome: Outcome
    var platform: ExportPlatform?
    var title: String
    var detail: String
}
