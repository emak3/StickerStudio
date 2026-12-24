# 読み込めるサービスの調査と選定

2026年12月24日時点。公開されているソースコードを読み、実際の共有リンクで応答を確かめた。「技術的にできるか」と「規約と権利の面で採用してよいか」は分けて判断している。規約の評価は原文を読んだ範囲の見解で、法的な助言ではない。

判定：A 実装できる、B 一部に限りできる、C 技術的にはできるが課題がある、D 採用しない。

| サービス | 認証 | 取得 | 規約と権利 | 判定 |
|---|---|---|---|---|
| Signal | 不要 | リンクだけで、名前、作者、表紙、画像を取得できる | 共有されたパックの読み取りを禁じる条項は見つからなかった。著作権は作者にある | A、実装済み |
| Misskey、Mastodonの絵文字 | 不要 | サーバー単位の一覧。パックの単位はない | 絵文字ごとに権利が違い、多くは作者もライセンスも書かれていない | B、候補 |
| 7TV | 不要 | セット単位で取得できる | 規約が、書面の許可のない複製と利用を禁じている | D |
| KakaoTalk | 不要 | 名前と画像を取得できる | 有料の商品も、購入せずに取得できてしまう | D |
| Naver BAND | 不要 | 名前とZIPを取得できる | 有料か無料かが応答から分からない。自動アクセスの制限があり、規約は確認していない | D |
| OGQ Market | 不要 | 商品ページの解析が必要 | 有料と無料が混ざる。規約は、購入した素材の利用を前提にしている | D |
| Viber | 不要 | 商品ページの解析が必要。公式の動くスタンプはSVG | 規約が、内容の複製と自動アクセスを禁じている | D |
| Telegram | Bot Tokenかログインが必要 | 公式の方法では、認証なしで取得できない | 初期実装の条件に合わない | D |
| DCcon | 不要 | 参照元のページを装うヘッダーが必要 | 規約は確認していない。アクセス制限の回避にあたるおそれがある | D |
| Discord、WhatsApp | 利用者のトークンやログインが必要 | 自動操作が前提になる | 条件に合わない | D |

## 確認したソースコード

| リポジトリ | ライセンス | 取得処理 |
|---|---|---|
| [signalstickers/signalstickers-client](https://github.com/signalstickers/signalstickers-client) | LGPL-3.0 | `classes/downloader.py` の `get_pack`、`get_sticker`、`classes/signalcrypto.py` の `decrypt`、`derive_key` |
| [FHPythonUtils/SigStickers](https://github.com/FHPythonUtils/SigStickers) | MIT | `sigstickers/downloader.py` の `download_pack` |
| [laggykiller/sticker-convert](https://github.com/laggykiller/sticker-convert) | GPL-2.0 | `downloaders/download_{signal,kakao,band,ogq,viber,telegram,misskey,mastodon,discord,whatsapp}.py` |
| [star-39/moe-sticker-bot](https://github.com/star-39/moe-sticker-bot) | GPL-3.0 | `pkg/msbimport/import_kakao.go` の `parseKakaoLink`、`fetchKakaoMetadata` |
| [maunium/stickerpicker](https://github.com/maunium/stickerpicker) | AGPL-3.0 | `sticker/stickerimport.py` の `main`、`reupload_pack` |
| [cereme/dccon-downloader](https://github.com/cereme/dccon-downloader) | 記載なし | `main.rb` の `getDCConData`、`downloadSingleDCCon` |
| [Daniel2193/EmoteDownloader](https://github.com/Daniel2193/EmoteDownloader) | 記載なし | `Program.cs` の `Main` |
| [SevenTV/SevenTV](https://github.com/SevenTV/SevenTV) | Apache-2.0とCommons Clause | `apps/api/src/http/v3` |

GPLやLGPLのコードは写していない。通信の形式だけを参考に、Swiftで独自に書いた。

## Signalの形式

- リンク：`https://signal.art/addstickers/#pack_id=<16バイト>&pack_key=<32バイト>`。`sgnl://addstickers/?…` も同じ値を持つ。
- 一覧：`https://cdn-ca.signal.org/stickers/<pack_id>/manifest.proto`、画像：同じ場所の `full/<番号>`。存在しないパックはHTTP 403。
- `cdn.signal.org` はSignal独自の認証局を使うため、iOSの標準の検証を通らない。公式の共有ページが使う `cdn-ca.signal.org` なら、例外設定なしで接続できる。
- ファイル：初期化ベクトル16バイト、AES-256-CBCの本体、HMAC-SHA256の32バイト。鍵はリンクの鍵からHKDF-SHA256（情報は `Sticker Pack`）で作る。
- 画像はPNG、APNG、WebPを確認した。すべてImageIOで読めるので、ライブラリは追加していない。
- 配信元の仕様は公開APIとして保証されていない。変わった場合は読み込めなくなる。保存済みのスタンプには影響しない。

## サービスを増やすとき

1. 規約と権利を確認し、この表に書く。
2. `StickerLink` にリンクの見分け方を足す。
3. `StickerSourceRepository` に沿った取得処理を書き、`StickerSourceRouter` につなぐ。
4. `StickerSource.Platform` に名前を足す。画面、検査、保存、書き出しは変えない。
5. 実際のリンクで確かめてから、対応サービスとして画面に出す。
