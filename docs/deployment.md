# 配置図・通信プロトコル・使用技術一覧

`tewaketter` の実行時配置構成、各ノード間で使用する通信プロトコル、および採用している技術スタックをまとめる。

> **GraphQL についての補足**: **`tewaketter` アプリケーション本体では GraphQL API は一切使用していません。**  
> 本アプリの通信はすべて **HTTP/HTTPS（HTML・REST/JSON・OAuth 2.0・Webhook）** と **WebSocket（Action Cable / Turbo Streams）**、および同一ホスト上のローカルファイル I/O（SQLite・Active Storage Disk）で構成されています。  
> （※開発・PR 運用の際に `gh` CLI が GitHub 側の PR レビュー状態を確認するため GitHub GraphQL API を参照することがありますが、アプリ本体の構成とは無関係です。）

---

## 1. 配置図（本番構成・通信プロトコル）

![tewaketter 配置図（本番構成・通信プロトコル）](./diagrams/deployment.svg)

- PlantUML ソース: [diagrams/deployment.puml](./diagrams/deployment.puml)
- 本番配置は `Dockerfile` および `config/deploy.yml`（Kamal 単一ホスト配置・`SOLID_QUEUE_IN_PUMA=true`）に基づく。

---

## 2. 通信プロトコル一覧

### 2.1 アプリケーション実行時の通信経路

| 送信元 | 送信先 | プロトコル | ポート | データ形式 | 認証・保護 | 実行形態 | 主な用途・エンドポイント |
| :--- | :--- | :--- | :---: | :--- | :--- | :--- | :--- |
| Web ブラウザ | `kamal-proxy` | **HTTPS** (`HTTP/1.1` / `HTTP/2` over TLS) | `443` | HTML / Form / Multipart / 画像 / JSON (`fetch`) | Signed Cookie (`session_id`) + CSRF トークン（`fetch` は `X-CSRF-Token`） | 同期 | 画面描画（Turbo Drive）、フォーム送信、画像アップロード/表示、文章アシスタント API（`POST /projects/:id/draft_assistant/{generate,proofread,regenerate}`） |
| Web ブラウザ | `kamal-proxy` | **WSS** (`WebSocket` over TLS) | `443` | Action Cable JSON（Turbo Streams） | Same-origin Session Cookie | 双方向（常時接続） | `/cable` 経由のリアルタイム画面更新（`[project, :posts]` リフレッシュ、`[project, :album]` DOM 部分更新） |
| Web ブラウザ | X OAuth 2.0 認可画面 | **HTTPS** (`OAuth 2.0 Authorization Code + PKCE`) | `443` | URL クエリ / リダイレクト | PKCE (`code_challenge`) + `state` + 署名付き `connect_token`（投稿先連携時） | リダイレクト | メンバーログインおよびプロジェクト投稿先アカウントの認可開始〜`/auth/twitter2/callback` への復帰 |
| `kamal-proxy` | Thruster (`bin/thrust`) | **HTTP/1.1** / **WebSocket** | `80` | HTTP / WS フレーム | Docker 内部ネットワーク | 同期 / 双方向 | TLS 終端後のリバースプロキシ転送 |
| Thruster (`bin/thrust`) | Puma (`Rails Web` / `Action Cable`) | **HTTP/1.1** / **WebSocket** | `3000` | HTTP / WS フレーム | コンテナ内ループバック（`127.0.0.1:3000`） | 同期 / 双方向 | 圧縮・キャッシュ・`X-Sendfile` を経て Rails アプリ本体および `/cable` へ転送 |
| Rails Web / Solid Cable / Solid Queue | SQLite DB 群（`/rails/storage`） | **SQLite C API**（ローカル File I/O） | なし | SQLite ファイル | OS ファイル権限 + Active Record Encryption（トークン・Webhook URL 暗号化） | 同期（プロセス内） | `primary`（アプリデータ）、`queue`（ジョブ）、`cable`（0.1 秒間隔ポーリングの Pub/Sub）、`cache`（本番キャッシュ） |
| Rails Web / Solid Queue | Active Storage Disk（`/rails/storage`） | **POSIX File I/O** + **FFI**（`libvips`） | なし | バイナリ画像（JPG / PNG / WEBP / GIF） | OS ファイル権限 | 同期 / 非同期ジョブ | プロジェクト画像・アルバム原画像の保存/配信、`AlbumImageThumbnailJob` による 160×160 サムネイル生成、`ActiveStorage::PurgeJob` による削除 |
| Rails Web（OmniAuth `twitter2`） | X OAuth 2.0 エンドポイント | **HTTPS** (`OAuth 2.0`) | `443` | Form / JSON | Client ID / Client Secret + PKCE | 同期 | 認可コードとトークンの交換、ユーザープロフィール取得（ログイン: `tweet.read users.read`、投稿先連携: `tweet.read tweet.write users.read offline.access media.write`） |
| Rails Web / Solid Queue（`XApi::Client`） | X API v2（`api.x.com`） | **HTTPS** / **REST** (`JSON` / `x-www-form-urlencoded`) | `443` | JSON / Form | `Authorization: Bearer <access_token>` または `Basic <client_id:client_secret>` | 今すぐ投稿: 同期 / 予約投稿: 非同期（`PublishPostJob`） | `POST /2/media/upload`（画像 Base64 JSON）、`POST /2/tweets`（投稿作成）、`POST /2/oauth2/token`（リフレッシュトークン更新） |
| Rails Web（`MessageApi::Client`） | MEGA（`MESSAGE_API_BASE_URL`） | **HTTPS**（開発時は HTTP も可） / **REST** (`JSON`) | `443` 等 | JSON | `Authorization: Bearer <MESSAGE_API_TOKEN>` | 同期（最大 3 回リトライ） | `POST /v1/generation-jobs`（`generate` / `from_bullets` / `proofread`）、`POST /v1/generation-jobs/:job_id/regenerations`、`GET /v1/style-presets`、`GET /v1/platforms`、`GET /health` |
| Rails Web / Solid Queue（`DiscordClient`） | Discord Webhook（`discord.com` 等） | **HTTPS** / **Incoming Webhook** (`POST`, `JSON`) | `443`（必須） | JSON（Embeds） | Webhook URL 内トークン（TLS 必須・DB 内暗号化） | テスト通知: 同期 / イベント通知: 非同期（`SendChatNotificationJob`） | `POST /api/webhooks/:id/:token`（投稿作成・予約・公開・失敗・レビュー NG・時間切れ通知） |
| Rails Web / Solid Queue（`SlackClient`） | Slack Incoming Webhook（`hooks.slack.com` 等） | **HTTPS** / **Incoming Webhook** (`POST`, `JSON`) | `443`（必須） | JSON（Attachments） | Webhook URL 内トークン（TLS 必須・DB 内暗号化） | テスト通知: 同期 / イベント通知: 非同期（`SendChatNotificationJob`） | `POST /services/:t/:b/:token`（通知イベントは Discord と共通） |

### 2.2 参考：デプロイ・開発時の通信経路（アプリ実行時には不使用）

| 用途 | ツール / 経路 | プロトコル | 備考 |
| :--- | :--- | :--- | :--- |
| 本番デプロイ | 開発機 → アプリサーバー（Kamal） | **SSH**（`:22`） | コンテナ起動・設定反映・`bin/kamal` 操作 |
| コンテナイメージ配布 | Docker / Kamal ↔ コンテナレジストリ | **HTTPS / HTTP**（Docker Registry HTTP API v2） | `config/deploy.yml` の既定値は `localhost:5555` |
| ソース管理・CI・PR 確認 | Git / `gh` CLI / GitHub Actions ↔ GitHub | **HTTPS / SSH (Git)**、**GitHub REST API / GraphQL API** | 開発・CI 運用のみ。`tewaketter` アプリ本体からは呼び出さない |

---

## 3. 使用している技術スタック

| レイヤー | 採用技術 | 根拠ファイル・備考 |
| :--- | :--- | :--- |
| 言語 / フレームワーク | **Ruby 4.0** / **Ruby on Rails 8.1** | `.ruby-version`（`4.0.10`）、`Dockerfile`（`4.0.9`）、`Gemfile`（`rails ~> 8.1.4`） |
| フロントエンド | **ERB** + **Tailwind CSS**（`tailwindcss-rails`） + **Hotwire**（`turbo-rails` / `stimulus-rails`） + **Import Maps**（`importmap-rails`） + **Propshaft** | `Gemfile`、`config/importmap.rb`。Node バンドラや React/Vue 等の SPA フレームワークは不使用 |
| HTTP / Web サーバー | **kamal-proxy** → **Thruster**（`bin/thrust :80`） → **Puma**（`:3000`） | `Dockerfile`、`config/puma.rb`、`config/deploy.yml` |
| データベース | **SQLite 3**（`primary` / `queue` / `cable` / `cache`） | `config/database.yml`、`sqlite3` gem |
| ジョブ / リアルタイム / キャッシュ | **Solid Queue** / **Solid Cable** / **Solid Cache**（Rails 8 標準、すべて SQLite 永続化） | `config/queue.yml`、`config/recurring.yml`、`config/cable.yml`、`config/cache.yml` |
| 画像ストレージ・加工 | **Active Storage**（ローカル `Disk`） + **libvips**（`ruby-vips`、未導入時 `mini_magick`） | `config/storage.yml`、`config/application.rb`、`Dockerfile` |
| 認証・暗号化 | **OmniAuth `twitter2`**（OAuth 2.0 + PKCE） + Rails セッション（`Session` モデル） + **Active Record Encryption** | `config/initializers/omniauth.rb`、`app/models/social_account.rb`、`app/models/chat_integration.rb` |
| 外部 API クライアント | Ruby 標準ライブラリ **`Net::HTTP`** + `JSON` | `app/services/x_api/client.rb`、`lib/message_api/client.rb`、`app/services/chat_notifications/{discord,slack}_client.rb` |
| コンテナ・デプロイ | **Docker**（マルチステージビルド） + **Kamal** | `Dockerfile`、`config/deploy.yml` |

---

## 4. 本番構成とローカル開発構成の違い

| 項目 | 本番構成（Kamal / Docker） | ローカル開発構成（`bin/dev` / `Procfile.dev`） |
| :--- | :--- | :--- |
| プロトコル・URL | HTTPS / WSS（`kamal-proxy` で TLS 終端 → Thruster `:80` → Puma `:3000`） | HTTP / WS（`http://127.0.0.1:3000` へ Puma 直結） |
| Solid Queue ワーカー | Puma プロセス内で起動（`SOLID_QUEUE_IN_PUMA=true`） | 別プロセス `jobs: bin/jobs` として起動 |
| CSS ビルド | Docker ビルド時に `bin/rails assets:precompile` | `css: bin/rails tailwindcss:watch` が常駐監視 |
| キャッシュストア | `solid_cache_store`（`production_cache.sqlite3`） | `memory_store` |
| 外部 API モック | 常に無効（モックログインも `X_LOGIN_MOCK_ENABLED=true` 未指定なら無効） | モックログイン可、`X_API_MOCK_ENABLED=true` / `MESSAGE_API_MOCK_ENABLED=true` で外部通信なしの動作確認可 |

---

## 5. 採用していない主な技術（誤解しやすい点）

- **GraphQL**: 不使用。すべての API 連携は REST（JSON）または OAuth 2.0 / Webhook。
- **Redis / Valkey / Memcached**: 不使用。ジョブキュー・Action Cable・キャッシュはすべて SQLite ベースの Solid Queue / Solid Cable / Solid Cache で完結。
- **外部 RDBMS（PostgreSQL / MySQL）**: 不使用。単一ホスト上の永続ボリュームに置いた SQLite 群を使用。
- **外部オブジェクトストレージ（S3 / GCS）**: 現行設定はローカル Disk（`config/storage.yml` に S3 / GCS のコメント例あり）。
- **SMTP（メール送信）**: 不使用（通知は Discord / Slack Webhook とアプリ内 Turbo Streams）。
- **gRPC**: 不使用。

---

## 6. 現行設定における運用上の注意点

実コード・設定ファイルから確認できる本番公開前の注意点は次のとおり。

1. **TLS / SSL 設定の有効化**: `config/deploy.yml` の `proxy: ssl: true` および `config/environments/production.rb` の `config.assume_ssl = true` / `config.force_ssl = true` は現在コメントアウトされている。本番公開時はドメインとあわせて有効化し、`X_OAUTH_CALLBACK_URL` にも同じ HTTPS URL を設定する必要がある。
2. **`default` キューとワーカー監視対象の整合**: `config/queue.yml` のワーカーは現在 `posting` と `ai` キューのみを監視している一方、`SendChatNotificationJob`（`queue_as :default`）および `config/recurring.yml` の `clear_solid_queue_finished_jobs`（キュー未指定 = `default`）は `default` キューへ投入される。本番運用前に `config/queue.yml` へ `default` キューを追加するか、各ジョブのキュー指定を揃える必要がある。
3. **投稿詳細画面の `ProofreadJob` と文章アシスタントの違い**: 投稿作成・編集画面の「文章アシスタント」は `MessageApi::Client` 経由で外部の MEGA API と HTTPS 通信を行うが、投稿詳細画面の非同期 `ProofreadJob`（`ai` キュー）は現行では外部 API を呼ばないローカルモック実装となっている。
