import SwiftUI

/// 同じ人の表情を足す。ポーズを選ぶと、合う表情を自動で使う。
struct FaceMoodSheet: View {
    let faceID: UUID
    @Environment(FaceStore.self) private var faces
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var target = FaceMood.smile
    @State private var source: ImagePickSource?
    @State private var working: FaceMood?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    Text("表情を追加すると、ポーズに合うものを自動で使います。").font(.subheadline).foregroundStyle(.secondary)
                    if let face = faces.faces.first(where: { $0.id == faceID }) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.m), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: DS.Space.l) {
                            cell("普通") { StickerThumbnail(url: faces.thumbnail(face), maxPixel: 240) }.accessibilityElement(children: .combine)
                            ForEach(FaceMood.allCases) { mood in slot(mood, face) }
                        }
                    }
                }
                .padding(DS.Space.margin)
            }
            .navigationTitle("表情").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了", systemImage: "checkmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        .imagePicker($source, allowsMultiple: false) { urls in
            let mood = target
            working = mood
            Task {
                defer { working = nil; ImagePicking.discard(urls) }
                do { try await faces.set(mood, from: urls[0], for: faceID) } catch { errorMessage = (error as? SubjectDetectionError)?.title ?? error.localizedDescription }
            }
        }
        .alert(errorMessage ?? "", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) { Button("OK", role: .cancel) {} }
    }

    private func slot(_ mood: FaceMood, _ face: StickerFace) -> some View {
        let head = face.moods?[mood.rawValue]
        return Menu {
            ForEach(ImagePickSource.photographs) { item in Button(item.title, systemImage: item.symbol) { target = mood; source = item } }
            if head != nil { Button("削除", systemImage: "trash", role: .destructive) { Task { do { try await faces.remove(mood, for: faceID) } catch { errorMessage = error.localizedDescription } } } }
        } label: {
            cell(mood.displayName) {
                if working == mood { ProgressView() } else if let head { StickerThumbnail(url: faces.thumbnail(face, mood: mood), maxPixel: 240).id(head.frame.asset) } else { Image(systemName: "plus").font(.title3.weight(.medium)) }
            }
        }
        .tint(.primary).disabled(working != nil)
        .accessibilityLabel(mood.displayName).accessibilityValue(head == nil ? "未登録" : "登録済み")
    }

    private func cell(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: DS.Space.s) {
            content().padding(DS.Space.s).frame(width: 84, height: 84).pressable(.circle)
            Text(title).font(.subheadline)
        }
        .frame(maxWidth: .infinity).contentShape(.rect)
    }
}
