# 調査結果と設計

2026年12月23日時点の調査に基づく。実際の応答やSDKのヘッダーで確認した事実と、未確認の事項を分けて記す。

## LINE

| 項目 | 確認した内容 |
|---|---|
| 商品情報 | `productInfo.meta` はJSON（`application/json`）。`packageId`・`title`・`author`・`stickers[]` は確認した全商品にあった |
| 任意項目 | `hasAnimation`・`hasSound`・`stickerResourceType` は古い商品（1、1000、3000など）にない |
| 種別 | 確認できたのは `STATIC`・`ANIMATION`・`ANIMATION_SOUND`・`POPUP_SOUND` |
| 静止画 | `stickers@2x.zip` の `{ID}@2x.png`。`{ID}_key@2x.png` は一覧用の縮小画像 |
| アニメーション | `stickerpack@2x.zip` の `animation@2x/{ID}@2x.png`（APNG） |
| ポップアップ | 同じZIPの `popup/{ID}.png`（480×480のAPNG、最大約487KB） |
| 音声 | 同じZIPの `sound/{ID}.m4a` |
| 存在しない商品 | HTTP 404 |
| 言語キー | 日本語が `ja` ではなく `jp` の商品がある（22000） |

- `line.me/S/sticker/{ID}` はWebで開くと404になる。リダイレクトを追わず、パスからIDを読む。
- `lin.ee` はLINE以外へも転送される。転送先のホストを1段ずつ確認し、LINE以外なら接続前に止める。
- `NAME_TEXT` など文字を差し込むタイプは実物を確認していない。元画像だけを取り込む想定で実装した。

## iMessage

- `MSSticker.h` の要件：PNG / GIF / JPEG、500KB以下、300×300〜618×618。APNGは `public.png` として扱われる。
- 外部アプリからシステムにスタンプを登録する公開APIはない。Messages Extensionが、本体の公開したファイルを読む。
- LINEのスタンプは短辺が300px未満のものが多い。ImageIOで書き直すと差分フレームの最適化が失われるため、
  `PNGCanvasPadder` がチャンクを直接書き換えて透明の余白を足す。フレーム・間隔・ループ回数は変わらない。

## WhatsApp

公式の `WhatsApp/stickers` リポジトリ（2026年12月14日の版）による。

| 項目 | 要件 |
|---|---|
| 画像 | 512×512のWebP。静止画100KB以下、アニメーション500KB以下 |
| アニメーション | 1コマ8ms以上、全体で10秒以下 |
| 枚数 | 1パック3〜30個。静止画とアニメーションは混在不可 |
| アイコン | 96×96のPNG、50KB以下 |
| 文字数 | パック名・作者名は128文字以下 |

### 受け渡し方式の比較

| 方式 | 判定 |
|---|---|
| ペーストボード＋`whatsapp://stickerPack` | **採用。** 公式READMEに記載されたiOSの連携方式 |
| Sticker Pack Extension | 公式リポジトリのiOS版にExtensionはなく、該当する仕組みを確認できなかった |
| 共有シート | 公式資料にパックを受け取る記載がない |

- パックは1つずつ、ユーザーがWhatsAppの画面で追加を確定する。結果はアプリに返らず、追加済みのパックを調べる公式の手段もない。
- 渡しただけのパックは「確認できません」と記録し、成功とは扱わない（`WhatsAppPackRecords`）。「追加済み」になるのは、ユーザーが自分で印を付けたときだけ。
- 画面の並びと逆の順に渡す（`WhatsAppExportModel.sendOrder`）。前のパックを渡してWhatsAppから戻るまで、次には進めない。失敗しても残りは続けられる。順番は履歴に残す。
- 公式READMEは、まとめて追加する操作を作らず、パックごとに追加の操作を設けるよう求めている。そのため自動では続けず、1パックにつき1回ボタンを押す。
- 余白は512px四方に対して上下左右それぞれ、なし0・小32・中56・大88・カスタム0〜128ピクセル。初期値はなし。余白が違えば識別子も変え、別のパックとして渡す。
- libwebpは余白を切り落として保存するため、絵が不透明な長方形だと透過フラグが立たず、余白が不透明に表示されることがある。`WebPEncoder` が必ずフラグを立てる。
- 上限を超えるアニメーションは、静止画に置き換えず「書き出せない」と表示する。
- WhatsAppはループ後に第1フレームで止まる。先頭が完全に透明なら、そのフレームを末尾へ回す。それ以外で、第1フレームが完成した絵でないスタンプは、途中の絵で止まって見える。
- スタンプの音声（WhatsApp 2.26.48.23以降）には対応していない。音声ファイルは元データとして保存している。
- ImageIOはWebPを書き出せないため、libwebp 1.6.0を使う。

## App Groupとサイドロード

再署名でグループIDが変わることがあるため、`AppGroup` が実行時に解決する。

1. `ALTAppGroups`（AltStoreが再署名時にInfo.plistに書く）
2. `embedded.mobileprovision` のエンタイトルメント
3. ビルド時の `USM_APP_GROUP`

どれも使えない場合も本体は動くが、iMessageと共有シートは使えない。設定画面に状態を表示する。

## 実現できないこと

| 要件 | 理由 | 代替 |
|---|---|---|
| 共有シートから本体を自動で起動する | Share Extensionから本体を開く公開APIがない | URLを預かり、次に本体を開いたときに自動で読み込む |
| `line.me` のUniversal Links | リンク先ドメインの管理者（LINE）による設定が必要 | 共有シート、ペースト、`universalstickermanager://import?url=` |
| WhatsAppへの追加が完了したかの確認 | WhatsAppが結果を返さない | 「確認できません」と表示する。ユーザーが「追加済み」の印を付けることはできる |

## 構成

    UI (Features) → UseCase / ExportManager → Protocol ← LINE / Signal / Storage / Exporter

- 元データは `Packs/`、変換結果は `iMessage/` と `Prepared/` に分ける。変換は元データを書き換えない。
- 読み込みはステージング領域で完成させ、ディレクトリの移動だけで反映する。
- リンクは `StickerLink` が見分け、`StickerSourceRouter` がサービスごとの取得処理に渡す。検査、縮小、保存、書き出しは共通。
- `pack.json` が壊れたら、バックアップ、元画像からの再構築の順に復旧する。
