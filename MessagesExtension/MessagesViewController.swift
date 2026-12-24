import Messages
import UIKit

/// アプリで公開したパックを表示するスタンプブラウザ。
/// 変換は本体で済ませてあるので、ここではファイルを読むだけにしてメモリを抑える。
final class MessagesViewController: MSMessagesAppViewController {
    private let catalog = IMessageCatalog(layout: .shared)
    private let browser = PackBrowserViewController(stickerSize: .regular)
    private let packBar = PackBar()
    private var packs: [IMessageCatalog.Pack] = []
    private static let selectionKey = "selectedPackID"

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(browser)
        for subview in [browser.view!, packBar] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        browser.didMove(toParent: self)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            packBar.topAnchor.constraint(equalTo: guide.topAnchor),
            packBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            packBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            packBar.heightAnchor.constraint(equalToConstant: 56),
            browser.view.topAnchor.constraint(equalTo: packBar.bottomAnchor),
            browser.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browser.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browser.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        packBar.onSelect = { [weak self] in self?.select($0) }
    }

    /// 拡張のプロセスは使い回されることがあるため、表示のたびに読み直す。
    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        reload()
    }

    private func reload() {
        let latest = catalog.packs()
        if latest != packs || packs.isEmpty {
            packs = latest
            packBar.show(packs, thumbnail: catalog.thumbnailURL)
        }
        let isEmpty = packs.isEmpty
        packBar.isHidden = isEmpty
        browser.view.isHidden = isEmpty
        contentUnavailableConfiguration = isEmpty ? emptyConfiguration : nil
        guard !isEmpty else { return }
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey).flatMap(UUID.init)
        select(packs.firstIndex { $0.id == saved } ?? 0)
    }

    private func select(_ index: Int) {
        guard packs.indices.contains(index) else { return }
        let pack = packs[index]
        UserDefaults.standard.set(pack.id.uuidString, forKey: Self.selectionKey)
        packBar.setSelected(index)
        browser.show(pack, catalog: catalog)
    }

    private var emptyConfiguration: UIContentUnavailableConfiguration {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "face.smiling")
        configuration.text = "スタンプがありません"
        configuration.secondaryText = AppGroup.current.isShared
            ? "Sticker Studioアプリでパックを開き、「書き出す」からiMessageに追加してください。"
            : "この署名ではアプリとデータを共有できません。アプリの「設定」を確認してください。"
        return configuration
    }
}

final class PackBrowserViewController: MSStickerBrowserViewController {
    private var stickers: [MSSticker] = []
    private var shown: IMessageCatalog.Pack?

    func show(_ pack: IMessageCatalog.Pack, catalog: IMessageCatalog) {
        guard pack != shown else { return }
        shown = pack
        // 要件を満たさないファイルがあっても、その1枚を除いて表示を続ける。
        stickers = pack.entries.compactMap {
            try? MSSticker(contentsOfFileURL: catalog.url(for: $0, in: pack), localizedDescription: $0.label)
        }
        stickerBrowserView.reloadData()
        stickerBrowserView.contentOffset = .zero
    }

    override func numberOfStickers(in stickerBrowserView: MSStickerBrowserView) -> Int { stickers.count }

    override func stickerBrowserView(_ stickerBrowserView: MSStickerBrowserView, stickerAt index: Int) -> MSSticker { stickers[index] }
}

/// 横スクロールのパック切り替えバー。
private final class PackBar: UIView, UICollectionViewDelegate {
    var onSelect: ((Int) -> Void)?
    private var packs: [IMessageCatalog.Pack] = []
    private var thumbnail: ((IMessageCatalog.Pack) -> URL)?
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: Self.layout())
    private lazy var dataSource = makeDataSource()

    override init(frame: CGRect) {
        super.init(frame: frame)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = false
        collection.delegate = self
        collection.frame = bounds
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(collection)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func layout() -> UICollectionViewLayout {
        let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .fractionalHeight(1)))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .absolute(48), heightDimension: .absolute(48)), subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = 8
        section.contentInsets = .init(top: 4, leading: 16, bottom: 4, trailing: 16)
        return UICollectionViewCompositionalLayout(section: section)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Int, UUID> {
        let registration = UICollectionView.CellRegistration<PackCell, UUID> { [weak self] cell, index, _ in
            guard let self, packs.indices.contains(index.item) else { return }
            let pack = packs[index.item]
            cell.imageView.image = thumbnail.flatMap { UIImage(contentsOfFile: $0(pack).path) } ?? UIImage(systemName: "face.smiling")
            cell.configurationUpdateHandler = { cell, state in
                var background = UIBackgroundConfiguration.clear()
                background.cornerRadius = 10
                background.backgroundColor = state.isSelected ? .secondarySystemFill : .clear
                cell.backgroundConfiguration = background
                cell.accessibilityTraits = state.isSelected ? [.button, .selected] : .button
            }
            cell.isAccessibilityElement = true
            cell.accessibilityLabel = pack.title
        }
        return UICollectionViewDiffableDataSource(collectionView: collection) { collection, index, id in
            collection.dequeueConfiguredReusableCell(using: registration, for: index, item: id)
        }
    }

    func show(_ packs: [IMessageCatalog.Pack], thumbnail: @escaping (IMessageCatalog.Pack) -> URL) {
        self.packs = packs
        self.thumbnail = thumbnail
        var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
        snapshot.appendSections([0])
        snapshot.appendItems(packs.map(\.id))
        dataSource.applySnapshotUsingReloadData(snapshot)
    }

    func setSelected(_ index: Int) {
        collection.layoutIfNeeded()
        collection.selectItem(at: IndexPath(item: index, section: 0), animated: false, scrollPosition: .centeredHorizontally)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) { onSelect?(indexPath.item) }
}

private final class PackCell: UICollectionViewCell {
    let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = contentView.bounds.insetBy(dx: 5, dy: 5)
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(imageView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
