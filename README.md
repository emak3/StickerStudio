# Sticker Studio

LINEとSignalのスタンプの読み込みと、自分の写真や画像からのスタンプ作成ができ、どちらもiMessageとWhatsAppで使えるようにする個人用のiOSアプリ。

- 必要なもの：Xcode 27、iOS 26以降のデバイス
- 依存：ZIPFoundation 0.9.21、libwebp 1.6.0（Swift Package Managerで自動取得）
- 調査結果と設計：[docs/DESIGN.md](docs/DESIGN.md)
- スタンプ作成（スタジオ）の設計：[docs/STUDIO.md](docs/STUDIO.md)、レイヤー・切り抜き・色補正：[docs/CREATIVE.md](docs/CREATIVE.md)
- 画面のデザインとテンプレート：[docs/UI.md](docs/UI.md)
- 読み込めるサービスの調査と選定：[docs/IMPORT_SOURCES.md](docs/IMPORT_SOURCES.md)

## 設定

`Config/Local.xcconfig` を作り、自分の値を書く。全ターゲットに反映される。

    USM_BUNDLE_ID = com.yourname.UniversalStickerManager
    DEVELOPMENT_TEAM = ABCDE12345

App Groupは既定で `group.<USM_BUNDLE_ID>` になる。変えるときは `USM_APP_GROUP` を書く。

## インストール

**Xcodeから**：デバイスを選んで実行する。Bundle IDとApp Groupは自動署名で登録される。

**AltStore Classic / Featherから**：IPAを作って読み込む。

    scripts/build-ipa.sh

GitHubでは、`Config/Base.xcconfig` の `MARKETING_VERSION` を上げて `main` にpushすると、IPAを作ってReleaseに載せる。Actionsの「IPAを作成」の「Run workflow」でも動く。Releaseがすでにあるバージョンは上書きせず、IPAを実行結果の画面に30日間だけ置く。

AltStore Classicでは、「Sources」に次のURLを追加すると、インストールと更新ができる。

    https://github.com/emak3/StickerStudio/releases/latest/download/apps.json

- Featherでは、App Groupを含むプロビジョニングプロファイルで署名する。拡張機能（MessagesExtension、ShareExtension）を削除しない。
- インストール後、ホーム右上の「設定」で「iMessageとの共有」が「利用可能」になっていることを確認する。

## テスト

    xcodebuild test -project UniversalStickerManager.xcodeproj -scheme UniversalStickerManager \
      -destination 'platform=iOS Simulator,name=iPhone 18 Pro'

実際のLINEとSignalのサーバーを使うテストは、`TEST_RUNNER_USM_LIVE=1` を付けたときだけ実行される。速さとメモリの計測は `TEST_RUNNER_USM_PERF=1` を付ける（`Tests/PerformanceTests.swift`）。レビューの結果は `docs/review/` にある。

## 実機での確認が必要な項目

- [ ] ホーム右上の「設定」で「iMessageとの共有」が「利用可能」になる
- [ ] iMessageでパックの一覧と切り替えができる
- [ ] iMessageで静止画とアニメーションを送信でき、相手側でも動く
- [ ] パックの追加と削除が、再ビルドなしでiMessageに反映される
- [ ] WhatsAppに静止画のパックを追加でき、名前・アイコン・一覧が正しく表示される
- [ ] WhatsAppにアニメーションのパックを追加でき、再生される
- [ ] WhatsAppに複数のパックを追加できる
- [ ] WhatsAppでの並びが、アプリ内の並びと一致する
- [ ] 余白（なし・小・中・大）がWhatsAppでの表示に反映され、余白が透明のままになる
- [ ] WhatsAppで追加したスタンプを送信できる
- [ ] Signalアプリの共有シートからリンクを受け取れる
- [ ] LINEアプリの共有シートからURLを受け取れる
- [ ] LINEアプリが実際に共有するURLの形式を読み取れる
- [ ] スタジオで、写真とファイルからスタンプを作れる
- [ ] スタジオで、被写体の自動切り抜きの結果が自然に見える（検出が動くことは実機テストで確認済み）
- [ ] スタジオで、消しゴムと囲んで切り抜く操作が、指とApple Pencilで思いどおりにできる
- [ ] 髪や毛のある写真、複数の人やものが写った写真を、自然に切り抜ける
- [ ] 編集画面で、1本の指で移動、2本の指で拡大・回転、長押しのメニューが思いどおりに動く
- [ ] 大きな写真やコマの多いスタンプでも、編集が重くならない
- [ ] ホーム・スタジオ・編集・ライブラリ・書き出しの表示が、ライトとダークで崩れない
- [ ] テンプレートで写真を選ぶと、被写体が切り抜かれた状態で追加される
- [ ] スタジオで作ったパックを、iMessageとWhatsAppに追加して送信できる
- [ ] ジェン文字を作り、画像として重ねられる
- [ ] キーボードで選んだジェン文字が、文章の中に入る
- [ ] AltStore Classic / Featherで再署名しても、上の項目が動く
