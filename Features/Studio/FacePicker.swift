import SwiftUI

/// ポーズに使う顔と、服の色を選ぶ。顔を1つも登録していないときは出さない。
struct FacePicker: View {
    @Environment(FaceStore.self) private var faces
    @Environment(CreationFlow.self) private var creation
    @State private var deleting: StickerFace?
    @State private var editsMoods = false
    private let size: CGFloat = 60

    var body: some View {
        @Bindable var store = faces
        ScrollView(.horizontal) {
            HStack(spacing: DS.Space.s) {
                Menu { ForEach(ImagePickSource.photographs) { source in Button(source.title, systemImage: source.symbol) { creation.pickFace(source) } } } label: {
                    OpticalIcon("plus").font(.title3.weight(.medium)).foregroundStyle(.primary).frame(width: size, height: size).pressable(.circle).contentShape(.circle)
                }
                .tint(.primary).accessibilityLabel("顔を追加")
                Menu {
                    Picker("服の色", selection: $store.clothes) { ForEach(StickerPalette.Clothes.allCases) { Text($0.displayName).tag($0) } }
                } label: {
                    OpticalIcon("tshirt.fill").font(.title3).foregroundStyle(Color(cgColor: RGBAColor.hex(faces.clothes.hex).cgColor)).shadow(color: .black.opacity(0.35), radius: 0.6)
                        .frame(width: size, height: size).pressable(.circle).contentShape(.circle)
                }
                .accessibilityLabel("服の色").accessibilityValue(faces.clothes.displayName)
                Button { editsMoods = true } label: {
                    OpticalIcon("face.smiling").font(.title3.weight(.medium)).foregroundStyle(.primary).frame(width: size, height: size).pressable(.circle).contentShape(.circle)
                }
                .buttonStyle(TileButtonStyle()).accessibilityLabel("表情を追加")
                ForEach(faces.faces) { face in
                    let isSelected = face.id == faces.selected?.id
                    Button { faces.select(face) } label: {
                        StickerThumbnail(url: faces.thumbnail(face), maxPixel: 240).padding(DS.Space.s).frame(width: size, height: size).pressable(.circle)
                            .overlay { if isSelected { Circle().strokeBorder(DS.Palette.active, lineWidth: 3) } }
                            .contentShape(.circle)
                    }
                    .buttonStyle(TileButtonStyle())
                    .contextMenu { Button("削除", systemImage: "trash", role: .destructive) { deleting = face } }
                    .accessibilityLabel("顔 \((faces.faces.firstIndex(of: face) ?? 0) + 1)").accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, DS.Space.margin, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: faces.selected?.id)
        .sheet(isPresented: $editsMoods) { if let face = faces.selected { FaceMoodSheet(faceID: face.id) } }
        .alert("この顔を削除しますか？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { face in
            Button("削除", role: .destructive) { Task { await faces.remove(face) } }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in Text("作成したスタンプと、写真アプリの写真は消えません。") }
    }
}

/// 顔がなければ写真を選び、あれば作成する、いちばん目立つボタン。
struct PoseCreateButton: View {
    let title: String
    let create: (PoseLook) -> Void
    @Environment(FaceStore.self) private var faces
    @Environment(CreationFlow.self) private var creation

    var body: some View {
        Button { if faces.selected == nil { creation.pickFace(.photos) } else { create(faces.look) } } label: {
            Text(faces.isAdding ? "切り抜いています" : faces.selected == nil ? "写真を選ぶ" : title).frame(maxWidth: .infinity)
        }
        .createButton().disabled(faces.isAdding)
    }
}
