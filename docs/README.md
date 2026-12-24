# tewaketter 仕様・設計ドキュメント

## 概要

`tewaketter` は、チームで SNS（初期対象は X）への投稿を**手分けして**行うための Web アプリケーションです。

- プロジェクト単位で下書きを登録し、管理用タイトル・本文・タグ・編集履歴を管理しながらメンバーで分担して書く・直す・投稿する。
- 投稿用の画像はプロジェクト単位のアルバムに登録し、サムネイル付きの選択肢から最大 4 枚まで投稿に添付できる。
- 下書きは AI で校正できる（提案を確認してから反映。現行はモック実装）。
- 投稿作成・編集時に「下書きとして保存」「時間を指定して投稿」「時間がきたとき、レビューOKなら投稿」を選べるほか、詳細画面から「今すぐ投稿」や予約変更・取消も行える。
- 投稿やアルバムの変更は、作業中の全員の画面にリロードなしで反映される。

---

## ドキュメント一覧

| ドキュメント | 内容 |
| :--- | :--- |
| [use_cases.md](./use_cases.md) | アクター、権限表、ユースケース一覧と主要ユースケースの詳細フロー |
| [user_stories.md](./user_stories.md) | チーム運用に沿ったユーザーストーリー一覧と画面遷移・E2E テスト手順 |
| [status_transitions/README.md](./status_transitions/README.md) | 公開設定 3 フローごとの投稿ステータス遷移ガイド（E2E 自動撮影スクリーンショット集・[HTML 版](./status_transitions/index.html)） |
| [entities.md](./entities.md) | エンティティ一覧、ER図、Rails モデル定義（カラム・関連・バリデーション・Enum）、状態遷移、モデル生成コマンド案 |
| [system_architecture.md](./system_architecture.md) | 投稿・予約投稿ジョブ、リアルタイム画面更新、AI校正、X トークン管理の処理方式 |
| [deployment.md](./deployment.md) | UML 配置図（PlantUML / SVG）、全通信経路のプロトコル一覧、使用技術スタック、本番/開発構成の対比 |
| [mega_api_requirements.md](./mega_api_requirements.md) | 文章アシスタント連携先 MEGA (Message Generator API) の現行実装との乖離分析および改善要求仕様 |
| [inferences_and_questions.md](./inferences_and_questions.md) | 要求仕様から推測して置いた前提と、確認したい事項（暫定の回答つき） |
| [x_api_setup.md](./x_api_setup.md) | X の開発者登録、契約、認証情報の取得手順と現行実装の制約 |

---

## 用語集

| 用語 | 意味 | モデル |
| :--- | :--- | :--- |
| ユーザー | X アカウントでログインした本ツールの利用者 | `User` |
| プロジェクト | 投稿を手分けする単位（チーム・案件） | `Project` |
| メンバー | プロジェクトに参加しているユーザー。ロールは **管理者** と **参加者** の2つ | `Membership` |
| 招待 | 他ユーザーをロールを指定してプロジェクトに招く招待リンク | `Invitation` |
| 投稿先アカウント | プロジェクトの投稿先として連携した SNS アカウント | `SocialAccount` |
| 下書き / 投稿 | 下書きから投稿済みまでを1レコードで表す投稿本体 | `Post` |
| 投稿用画像アルバム | プロジェクト単位で管理する投稿用の共有画像 | `AlbumImage` |
| 編集履歴 | 投稿の作成・編集時のタイトル・本文のスナップショット | `PostVersion` |
| タグ | プロジェクト単位で投稿に付与する分類ラベル | `Tag` / `PostTag` |
| レビュー | 投稿に対するメンバーごとの OK / NG 判定 | `PostReview` |
| 時間切れ履歴 | レビュー付き予約で NG により投稿されなかった記録 | `PostReviewExpiration` |
| AI校正 | 下書きに対する AI の校正提案（1回のリクエストが1レコード） | `Proofreading` |
| 予約投稿 | `scheduled_at` を指定し、その時刻にバックグラウンドで投稿すること | `Post#scheduled` |

---

## 設計方針

1. **ログイン用アカウントと投稿先アカウントを分ける**
   メンバーは各自の X アカウントでログインし、投稿は**プロジェクトに連携した共有の投稿先アカウント**から行う（パスワードを共有しなくても手分けできる）。→ 確認事項 Q1
2. **下書きのステータスは投稿の進み具合だけを表す**
   `draft → scheduled → posting → published / failed`。レビュー付き予約で NG が残る場合は `expired`（時間切れ）になる。AI 校正は独立した `Proofreading` の履歴、レビュー判定は `PostReview`、時間切れ記録は `PostReviewExpiration` として扱う。
3. **二重投稿を防ぐ**
   投稿処理を始める前に、ステータスを `posting` へ条件付きで一括更新（DB 上でアトミックに実行）し、取れた処理だけが X API を呼ぶ。リアルタイム更新で「もう投稿された」ことを全員がすぐ分かるようにする。
4. **Rails 8 の標準構成で作る**
   SQLite + Solid Queue（ジョブ）+ Solid Cable（WebSocket）+ Turbo Streams。Redis などの追加ミドルウェアは使わない。

---

## 改訂履歴

### v3（現状の実装に合わせて更新）
- 投稿用画像アルバム（`AlbumImage`、`AlbumImageThumbnailJob`）と投稿画面からの画像選択・リアルタイム更新を追記。
- 投稿の管理用タイトル、編集履歴（`PostVersion`）、タグ（`Tag` / `PostTag`）、3種類の保存方法、予約日時プリセット、レビュー（`PostReview`）と時間切れ履歴（`PostReviewExpiration`）、プロジェクトの追加メタ情報・プロジェクト画像、日英表示切替を反映。
- 初期設計と現行実装の差異（今すぐ投稿の同期実行、未実装機能、権限・ロック・配信の現状など）を各文書に明記。

### v2
- `DraftPost` → `Post`、`ProjectInvitation` → `Invitation`、`AiProofreading` → `Proofreading` に改名（下書きから投稿済みまでを1レコードで持つため。名前は短く）。
- 投稿先アカウント `SocialAccount` を新設し、ログイン用の `User` から X の投稿トークンを外した。
- ログインセッションを管理する `Session` を追加（Rails 8 の認証ジェネレータと同じ形）。
- 下書きのステータスから `proofreading` / `ready` を外した（承認フローは確認事項 Q4 とする）。
- 招待のステータス Enum をやめ、`accepted_at` / `revoked_at` / `expires_at` から状態を判定する形にした。
- 権限表、二重投稿の防止、予約の変更・取消の扱い、トークン更新の直列化、リアルタイム配信の注意点を追記。
- 確認事項に「推奨する暫定回答」を付け、回答を待たずにモデル作成へ進めるようにした。
