import Observation
import SwiftUI

/// ポーズに使う顔と服の色。どの画面の見本も、ここで選んだ顔で描く。
@MainActor @Observable
final class FaceStore {
    private(set) var faces: [StickerFace] = []
    /// 写真から探している間はtrue。
    private(set) var isAdding = false
    var errorMessage: String?
    var clothes: StickerPalette.Clothes { didSet { defaults.set(clothes.rawValue, forKey: "poseClothes") } }
    private var selectedID: UUID? { didSet { defaults.set(selectedID?.uuidString, forKey: "poseFace") } }
    @ObservationIgnored private let repository: FaceRepository
    @ObservationIgnored private let defaults: UserDefaults

    init(repository: FaceRepository, defaults: UserDefaults = .standard) {
        (self.repository, self.defaults) = (repository, defaults)
        clothes = defaults.string(forKey: "poseClothes").flatMap(StickerPalette.Clothes.init) ?? .blue
        selectedID = defaults.string(forKey: "poseFace").flatMap(UUID.init)
    }

    var selected: StickerFace? { faces.first { $0.id == selectedID } ?? faces.first }
    /// 見本や作成に使う、今の顔と服。顔がまだなければ、見本の頭になる。
    var look: PoseLook { PoseLook(face: selected, folder: selected.map { repository.folder($0.id) }, clothes: clothes) }

    func load() async { faces = await repository.all() }
    func select(_ face: StickerFace) { selectedID = face.id }
    func thumbnail(_ face: StickerFace) -> URL { repository.thumbnail(face.id) }

    /// 写真から顔を探して登録し、最初の1つを選ぶ。渡したファイルは、終わったら消す。
    func add(_ urls: [URL]) async {
        isAdding = true
        defer { isAdding = false; ImagePicking.discard(urls) }
        var added: [StickerFace] = [], failure: (any Error)?
        for url in urls { do { added += try await repository.add(url) } catch { failure = error } }
        if let first = added.first {
            faces = await repository.all()
            selectedID = first.id
        }
        if let failure {
            errorMessage = added.isEmpty ? (failure as? SubjectDetectionError)?.title ?? failure.localizedDescription : "切り抜けなかった写真があります"
        }
    }

    func thumbnail(_ face: StickerFace, mood: FaceMood) -> URL { repository.thumbnail(face.id, mood: mood) }

    /// 選んだ顔に、別の表情を足す。
    func set(_ mood: FaceMood, from url: URL, for id: UUID) async throws {
        guard let face = faces.first(where: { $0.id == id }) else { return }
        replace(try await repository.set(mood, from: url, for: face))
    }

    func remove(_ mood: FaceMood, for id: UUID) async throws {
        guard let face = faces.first(where: { $0.id == id }) else { return }
        replace(try await repository.remove(mood, for: face))
    }

    private func replace(_ face: StickerFace) { if let index = faces.firstIndex(where: { $0.id == face.id }) { faces[index] = face } }

    func remove(_ face: StickerFace) async {
        do {
            try await repository.remove(face.id)
            faces.removeAll { $0.id == face.id }
        } catch { errorMessage = error.localizedDescription }
    }
}

/// ポーズに乗せる顔と服の色。
struct PoseLook: Hashable, Sendable {
    var face: StickerFace?
    /// 顔の写真とマスクがある場所。
    var folder: URL?
    var clothes = StickerPalette.Clothes.blue

    var key: String {
        let moods = (face?.moods ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.frame.asset)" }.joined(separator: ",")
        return "\(face?.id.uuidString ?? "")-\(clothes.rawValue)-\(moods)"
    }
}
