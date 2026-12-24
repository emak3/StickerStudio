# HIGレビュー

2026年12月24日に、Apple Human Interface Guidelines（HIG）の公式ページと、コード、画面を照らし合わせた結果。HIGは設計の推奨で、App Reviewの要件とは別のもの。

| 画面 | 機能 | 現状 | Apple公式の根拠 | 判定 | 改善と修正状況 | 検証 |
|---|---|---|---|---|---|---|
| 共通 | タブバー | 3つのタブ。システムの部品で、スクロールしても縮まない | [tab-bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)：タブは移動に使い、5つ以内 | 準拠 | なし | iPhone、iPadのシミュレーター |
| パック、特集の画面 | タブバーを隠す | 下に書き出しや作成のボタンを置くため、開いた画面では隠す | [tab-bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)：画面を移っても表示を保つ | 不整合 | 変更なし。主要な配置の変更になるため、判断が必要 | シミュレーター |
| ホーム、スタジオ、ライブラリ | 見出し | 自作の `ScreenHeader`。スクロールすると一緒に消える | [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)：題名と操作はツールバーに置く | 例外（ご希望の仕様） | なし | シミュレーター |
| ライブラリ | 検索欄 | 自作の検索欄。入力するとすぐに結果が変わる | [search-fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)：プレースホルダーと、すぐに始まる検索 | 推奨に沿うが改善可能 | 外観はご希望の仕様。標準の `.searchable` ではない | シミュレーター |
| ライブラリ | 結果なし | 文字を最大にすると、案内が検索欄と切り替えに重なっていた | [typography](https://developer.apple.com/design/human-interface-guidelines/typography)：大きな文字でも内容が読める | 修正して準拠 | 案内を一覧と同じ場所に置いた | 特大文字のシミュレーター |
| ホーム | 特集のカード | 文字を最大にすると、題名が絵の言葉を覆っていた | [typography](https://developer.apple.com/design/human-interface-guidelines/typography)：大きな文字でも内容が読める | 修正して準拠 | 特大文字では、絵と題名を上下に分けた | 特大文字のシミュレーター |
| パック | 表紙の補足の文字 | 色の面の上で約3.6:1だった（計算値） | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)：17pt以下の文字は4.5:1以上 | 修正 | 文字を濃くした（`captionOnTone`） | ライト、ダークの画面。実際の比は再計算していない |
| パック | 横向きの表紙 | 色の面が左右の端まで届いていなかった | [layout](https://developer.apple.com/design/human-interface-guidelines/layout)：背景は画面の端まで広げる | 修正して準拠 | 左右にも広げた | 横向きのシミュレーター |
| 全画面 | Liquid Glass | 操作する部品だけに使い、画像や一覧には使わない | [materials](https://developer.apple.com/design/human-interface-guidelines/materials)：内容の層に使わず、独自の部品には控えめに使う | 準拠 | なし。編集画面の見本タイルは枚数が多いため、改善の余地あり | コードと画面 |
| 全画面 | 動き | 「視差効果を減らす」がオンでも、弾む動きのままだった | [motion](https://developer.apple.com/design/human-interface-guidelines/motion)：動きを必須にせず、設定に従う | 推奨に沿うが改善可能 | オンのときは短く弾まない動きにした。見出しのぼかしと、押したときの縮小は残る | コードのみ。設定をオンにした画面は未確認 |
| ライブラリ | 読み上げ | どのスタンプも「（パック名）のスタンプ」と読まれ、区別できなかった | [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)：部品を説明する名前を付ける | 修正して準拠 | 名前、番号、Signalの絵文字で区別する | 要素の名前を取得して確認。VoiceOverの操作は未確認 |
| 全画面 | 押せる大きさ | 主な操作は44pt | [buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)：44×44pt以上 | 準拠 | なし | Xcodeのアクセシビリティ監査で、大きさの指摘なし |
| 一部の部品 | 文字の大きさの上限 | 場所の限られる部品は、上限を付けている | [typography](https://developer.apple.com/design/human-interface-guidelines/typography)：200%以上に拡大できる | 技術的制約による例外 | 監査で「一部未対応」が残る | アクセシビリティ監査 |
| 全画面 | シート | システムのシート。閉じるは左、完了は右 | [sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)：キャンセルは左、完了は右 | 準拠 | なし | シミュレーター |
| パック、スタンプ | 長押しのメニュー | 使えない「前へ移動」「後ろへ移動」を、薄く表示していた | [context-menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)：使えない項目は隠す | 修正して準拠 | 端にあるときは出さない | コードのみ |
| 全画面 | ダークモード | システムの設定に従う | [dark-mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode)：アプリ独自の設定を設けない | 準拠 | なし | ダークのシミュレーター |
| 設定 | プライバシー | 写真への追加は、保存するときに初めて許可を求める | [privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)：必要になったときに求める | 準拠 | なし | コード |
| 起動 | 読み込み | 約1秒で操作できる状態に落ち着く（シミュレーター） | [loading](https://developer.apple.com/design/human-interface-guidelines/loading)：できるだけ早く何かを表示する | 準拠 | なし | Time Profiler |
| スタジオ | ジェン文字 | Appleの生成画面を開く。使えない端末でも、ほかの機能は使える | [generative-ai](https://developer.apple.com/design/human-interface-guidelines/generative-ai)：生成なしでも使え、AIの利用が分かる | 確認不能 | なし | 実際の生成は未確認 |
| アプリ | アイコン | 従来の画像形式だった | [app-icons](https://developer.apple.com/design/human-interface-guidelines/app-icons)：Icon Composerの形式を勧めている | 修正して準拠 | `Resources/AppIcon.icon` に作り直した | 6種類の外観を書き出して確認。iMessage拡張は画像形式のまま |

## アクセシビリティ監査に残る指摘

Xcodeの自動監査（ホーム、スタジオ、ライブラリ、パック、設定など）の指摘は、修正前が42件、修正後が40件。大半は、文字の大きさに上限を付けた部品への「Dynamic Typeに一部未対応」。残りは次のとおり。

- コントラスト：スタジオの丸いボタンの名前、ホームの「開く」など。「開く」の青はシステムの色で、色はまだ変えていない。
- 文字の見切れ：ホームのカードやパックの名前。画面の画像では見切れていないが、誤検出とは断定できない。
- 設定の「バージョン」：読み上げの名前が不自然という指摘。
