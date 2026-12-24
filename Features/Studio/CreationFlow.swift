import Observation
import SwiftUI

struct EditorRequest: Identifiable {
    let pack: LocatedPack
    let stickerID: String
    /// 開いたらすぐに、文字の入力を始めるか。
    var startsTyping = false
    var id: String { stickerID }
}

/// 画像を選んでからパックに入れるまでの内容。
struct NewPackRequest: Identifiable {
    enum Kind { case stickers, animation }
    let id = UUID()
    var images: [URL] = []
    /// 動くスタンプにする動画。
    var video: URL?
    var kind = Kind.stickers
    var source = StickerSource.Platform.userCreated
    var template: StickerTemplate?
    var cutsOut = false
    /// 写真を使わず、文字から作るか。
    var startsWithText = false
    /// 絵も言葉も決まっていて、テンプレートの見本がそのまま仕上がりになるか。
    var isFinished = false
    /// `template` がポーズのときに乗せる、登録した顔。
    var look = PoseLook()

    var isEmpty: Bool { images.isEmpty && video == nil && look.face == nil }
    var jobs: [StudioJob] {
        guard let face = look.face, let folder = look.folder else { return images.map { StudioJob(source: .file($0), template: template) } }
        return [StudioJob(source: .head(face.head(for: template?.pose), folder: folder), template: template, clothes: look.clothes)]
    }
}

/// スタンプを作る流れ。どの画面から始めても、画像の選択、保存先の指定、編集へと同じように進む。
@MainActor @Observable
final class CreationFlow {
    var imageSource: ImagePickSource?
    var request: NewPackRequest?
    /// ポーズに使う顔の写真を選んでいるか。
    @ObservationIgnored fileprivate var picksFace = false
    var editing: EditorRequest?
    /// 画像の選択から編集までの、どれかの画面を開いているか。
    var isBusy: Bool { imageSource != nil || request != nil || editing != nil }
    @ObservationIgnored fileprivate var pending = NewPackRequest()
    /// 写真のほかに、動画も選べるか。
    fileprivate var allowsVideo: Bool { !picksFace && pending.kind == .animation }
    @ObservationIgnored fileprivate var images: [URL] = []

    func start(_ source: ImagePickSource, kind: NewPackRequest.Kind = .stickers, template: StickerTemplate? = nil, cutsOut: Bool = false) {
        picksFace = false
        pending = NewPackRequest(kind: kind, source: source == .files ? .fileImported : .userCreated, template: template, cutsOut: cutsOut)
        imageSource = source
    }

    /// ポーズに使う顔の写真を選ぶ。
    func pickFace(_ source: ImagePickSource) {
        picksFace = true
        imageSource = source
    }

    /// 顔を乗せたスタンプを作る。
    func make(_ template: StickerTemplate, look: PoseLook) { request = NewPackRequest(template: template, isFinished: true, look: look) }

    func createEmptyPack() { request = NewPackRequest() }

    /// すでにある画像から作り始める。渡したファイルは、終わったら消す。
    func start(with urls: [URL], template: StickerTemplate? = nil, isFinished: Bool = false) {
        pending = NewPackRequest(template: template, isFinished: isFinished)
        pick(urls)
    }

    /// 読み込んだスタンプを、自作のパックに写して編集する。元のスタンプは変えない。
    func start(copying sticker: Sticker, of located: LocatedPack) throws { start(with: [try ImagePicking.copy(located.originalURL(sticker))]) }

    /// 写真を使わずに、文字だけのスタンプを作り始める。
    func startWithText() throws {
        pending = NewPackRequest(template: StickerTemplate(id: "text", name: "", category: .typography, art: .flower, backdrop: .white, cutsOutSubject: false) {
            $0.layers = [.subject, .text(TextStyle(size: TextStyle.aloneSize), at: CGPoint(x: 0.5, y: 0.5))]
        }, startsWithText: true)
        pick([try ImagePicking.blank()])
    }

    fileprivate func pick(_ urls: [URL]) {
        images = urls
        var next = pending
        if pending.kind == .animation, urls.count == 1, VideoClip.isVideo(urls[0]) { next.video = urls[0] } else { next.images = urls }
        request = next
    }

    fileprivate func cleanUp() {
        ImagePicking.discard(images)
        images = []
    }
}

private struct CreationFlowModifier: ViewModifier {
    @Bindable var flow: CreationFlow
    let environment: AppEnvironment
    let router: AppRouter

    func body(content: Content) -> some View {
        content
            .imagePicker($flow.imageSource, allowsVideo: flow.allowsVideo) { urls in if flow.picksFace { Task { await environment.faces.add(urls) } } else { flow.pick(urls) } }
            .alert(environment.faces.errorMessage ?? "", isPresented: Binding(get: { environment.faces.errorMessage != nil }, set: { if !$0 { environment.faces.errorMessage = nil } })) { Button("OK", role: .cancel) {} }
            // 片付けをシートのonDisappearで行うと、写真の選択画面から切り替わる途中にも呼ばれて画像が消える。
            .sheet(item: $flow.request, onDismiss: flow.cleanUp) { request in
                NewPackSheet(studio: environment.studio, request: request) { pack, added in
                    router.open(pack.id, in: .studio)
                    // 1つだけ作ったときは、続けて編集できるようにそのまま開く。
                    if added.count == 1 { flow.editing = EditorRequest(pack: pack, stickerID: added[0], startsTyping: request.startsWithText) }
                }
                .environment(environment.library)
                .environment(environment.faces)
            }
            .stickerEditor($flow.editing, studio: environment.studio, library: environment.library)
    }
}

/// 編集画面を開き、閉じたあとにライブラリへ反映する。
private struct StickerEditorCover: ViewModifier {
    @Binding var request: EditorRequest?
    let studio: StudioRepository
    let library: LibraryStore
    let onClose: (LocatedPack) -> Void
    @State private var savedCount = 0

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $request) { request in
                StickerEditorView(request: request, studio: studio) { pack, isSaved in
                    library.apply(pack)
                    onClose(pack)
                    if isSaved { savedCount += 1 }
                }
                .environment(library)
            }
            .actionFeedback("スタンプを保存しました", trigger: savedCount, alignment: .top)
    }
}

extension View {
    func stickerEditor(_ request: Binding<EditorRequest?>, studio: StudioRepository, library: LibraryStore, onClose: @escaping (LocatedPack) -> Void = { _ in }) -> some View {
        modifier(StickerEditorCover(request: request, studio: studio, library: library, onClose: onClose))
    }

    func creationFlow(_ flow: CreationFlow, environment: AppEnvironment, router: AppRouter) -> some View {
        modifier(CreationFlowModifier(flow: flow, environment: environment, router: router))
    }
}

/// 選んだ画像をどのパックに入れるかを決める。
struct NewPackSheet: View {
    let studio: StudioRepository
    let request: NewPackRequest
    let onCreate: (LocatedPack, [String]) -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("studioAuthor") private var savedAuthor = ""
    /// 追加先。nilなら新しいパックを作る。
    @State private var target: UUID?
    @State private var title = ""
    @State private var author = ""
    @State private var task: Task<Void, Never>?
    @State private var progress = 0.0
    @State private var clip: VideoClip?
    @State private var selection = VideoSelection()
    @State private var detent = PresentationDetent.medium
    @State private var report: String?
    /// 同じ画像があるとき、追加するかの返事を待つ。
    @State private var duplicateQuestion: (count: Int, answer: CheckedContinuation<Bool, Never>)?
    @State private var finished: (pack: LocatedPack, added: [String])?

    private var isNew: Bool { target == nil }
    private var isReady: Bool { (request.video == nil || clip != nil) && namesAreReady }
    private var namesAreReady: Bool { !isNew || (!title.trimmed.isEmpty && !author.trimmed.isEmpty) }

    var body: some View {
        NavigationStack {
            Form {
                if request.video != nil {
                    if let clip { VideoTrimmer(clip: clip, selection: $selection) } else { Section { ProgressView().frame(maxWidth: .infinity).frame(height: 240).listRowBackground(Color.clear) } }
                    if task != nil { Section { ProgressView(value: progress) { Text("スタンプを作成しています") } } }
                } else if !request.isEmpty, !request.startsWithText { pictures }
                if !request.isEmpty, !library.editable.isEmpty {
                    Section {
                        Picker("追加先", selection: $target) {
                            Text("新しいパック").tag(UUID?.none)
                            ForEach(library.editable) { Text($0.pack.title).tag(Optional($0.id)) }
                        }
                    }
                }
                if isNew {
                    Section {
                        LabeledContent("パックの名前") { TextField("必須", text: $title).multilineTextAlignment(.trailing) }
                        LabeledContent("作者の名前") { TextField("必須", text: $author).textContentType(.nickname).multilineTextAlignment(.trailing) }
                    }
                }
            }
            .disabled(task != nil)
            .navigationTitle(request.isEmpty ? "新しいパック" : request.kind == .animation ? "動くスタンプを作成" : "スタンプを作成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") { task?.cancel(); if task == nil { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("作成", systemImage: "checkmark", action: create).disabled(task != nil || !isReady)
                }
            }
            .alert(finished == nil ? "作成できませんでした" : "確認してください", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
                Button("OK") { finish() }
            } message: { Text(report ?? "") }
            .alert("同じ画像がパックにあります", isPresented: Binding(get: { duplicateQuestion != nil }, set: { _ in })) {
                Button("追加する") { answer(true) }
                Button("追加しない", role: .cancel) { answer(false) }
            } message: { Text("\(duplicateQuestion?.count ?? 0)個の画像は、同じものがすでに入っています。") }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .task {
            guard let video = request.video else { return }
            do { clip = try await VideoClip(video) } catch { report = error.localizedDescription }
        }
        .presentationBackground(Color(uiColor: .systemGroupedBackground)) // 後ろの鮮やかな見本が透けると読みにくい。
        .interactiveDismissDisabled(task != nil)
        .onAppear {
            // 名前を考えなくても作り始められるよう、仮の名前を入れておく。あとから変えられる。
            if request.video != nil { detent = .large } // 動画と場面の選択が、続けて見えるようにする。
            author = savedAuthor.isEmpty ? "自分" : savedAuthor
            title = Self.freeTitle(library.packs.map(\.pack.title), base: "マイスタンプ")
            if !request.isEmpty { target = library.editable.first?.id }
        }
    }

    static func freeTitle(_ used: [String], base: String = "マイスタンプ") -> String {
        used.contains(base) ? (2...).lazy.map { "\(base)\($0)" }.first { !used.contains($0) } ?? base : base
    }

    private var pictures: some View {
        Section {
            ScrollView(.horizontal) {
                LazyHStack(spacing: DS.Space.s) {
                    if request.isFinished, let template = request.template {
                        TemplateImage(template: template).aspectRatio(1, contentMode: .fit)
                    } else {
                        ForEach(request.images, id: \.self) { url in
                            StickerThumbnail(url: url, maxPixel: 400).aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            .frame(height: 132).scrollIndicators(.hidden)
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            .accessibilityElement().accessibilityLabel(request.isFinished ? "作成するスタンプ" : "選んだ画像、\(request.images.count)個")
        } footer: {
            if task != nil {
                ProgressView(value: progress) { Text("スタンプを作成しています") }
            } else if !request.isFinished, let template = request.template {
                Text("テンプレート「\(template.name)」を使います")
            }
        }
    }

    private func create() {
        if isNew { savedAuthor = author.trimmed }
        task = Task {
            defer { task = nil }
            var created: LocatedPack? // やめたり失敗したりしたら消す、作りかけのパック。
            do {
                let pack: LocatedPack
                if let target, let existing = library.pack(target) { pack = existing } else {
                    pack = try await studio.createPack(title: title.trimmed, author: author.trimmed, source: request.source)
                    created = pack
                }
                var added: [String] = [], message: String?
                if request.kind == .animation {
                    let show: @Sendable (Double) -> Void = { value in Task { @MainActor in progress = value } }
                    if let clip {
                        let files = try await clip.write(from: selection.start, length: selection.length) { show($0 * 0.2) }
                        defer { ImagePicking.discard(files) }
                        let result = try await studio.addAnimation(files, to: pack, delay: 1 / VideoClip.rate, tracksSubject: selection.cutsOut) { show(0.2 + $0 * 0.8) }
                        added = [result.id]
                        if result.isUncut { message = "被写体を自動で切り抜けなかったため、背景を残しました。" }
                    } else { added = [try await studio.addAnimation(request.images, to: pack, progress: show).id] }
                } else if !request.isEmpty {
                    // テンプレートを使うときは、同じ写真から別のスタンプを作りたい場合が多いので、尋ねない。
                    var result = try await studio.add(request.jobs, to: pack, allowsDuplicates: request.template != nil, cutsOut: request.cutsOut, isSample: request.isFinished) { value in
                        Task { @MainActor in progress = value }
                    }
                    if !result.duplicates.isEmpty, await confirmsDuplicates(result.duplicates.count) {
                        let more = try await studio.addImages(result.duplicates, to: library.pack(pack.id) ?? pack, allowsDuplicates: true, cutsOut: request.cutsOut)
                        result.addedIDs += more.addedIDs
                        result.failures += more.failures
                        result.uncut += more.uncut
                    }
                    result.duplicates = [] // 返事をもらったので、改めて伝えない。
                    added = result.addedIDs
                    message = result.message
                    guard !added.isEmpty else {
                        if let created { await library.delete(created.id) }
                        if message == nil { dismiss() } else { report = message }
                        return
                    }
                }
                await library.reload()
                finished = (library.pack(pack.id) ?? pack, added)
                if message == nil { finish() } else { report = message } // finishedを決めてから伝える。題名が成否で変わるため。
            } catch where error.isCancellation {
                await discard(created)
                dismiss()
            } catch {
                await discard(created)
                report = error.localizedDescription
            }
        }
    }

    private func confirmsDuplicates(_ count: Int) async -> Bool {
        await withCheckedContinuation { duplicateQuestion = (count, $0) }
    }

    private func answer(_ adds: Bool) {
        duplicateQuestion?.answer.resume(returning: adds)
        duplicateQuestion = nil
    }

    private func discard(_ created: LocatedPack?) async {
        if let created { await library.delete(created.id) } else { await library.reload() }
    }

    private func finish() {
        guard let finished else { return }
        dismiss()
        onCreate(finished.pack, finished.added)
    }
}

extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

extension StudioImportResult {
    /// 思ったとおりにならなかった画像の説明。すべて問題なければnil。
    var message: String? {
        var lines = failures.prefix(5).map { "\($0.name)：\($0.reason)" }
        if failures.count > 5 { lines.append("ほか\(failures.count - 5)個") }
        if !duplicates.isEmpty { lines.append("同じ画像があるため、\(duplicates.count)個は追加しませんでした。") }
        if uncut > 0 { lines.append("\(uncut)個は被写体を自動で切り抜けませんでした。編集画面の「切り抜き」にある「指で囲む」で切り抜けます。") }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
