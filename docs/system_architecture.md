# システム構成・処理方式

投稿（今すぐ / 予約 / レビュー付き予約）、画像アルバムとサムネイル生成、リアルタイム画面更新、AI 校正、X のトークン管理の現行構成と処理方式をまとめる。
モデルの定義は [entities.md](./entities.md)、本番配置構成と全通信プロトコルの一覧は [deployment.md](./deployment.md) を参照。

---

## 1. 全体構成

```mermaid
flowchart LR
    subgraph Browser["ブラウザ（各メンバー）"]
        UI["Turbo / Stimulus"]
    end

    subgraph App["Rails 8.1（Puma）"]
        C["Controllers"]
        M["Models / Services"]
    end

    subgraph Jobs["Solid Queue ワーカー"]
        PJ["PublishPostJob"]
        DJ["DispatchDuePostsJob（毎分）"]
        AJ["ProofreadJob"]
        TJ["AlbumImageThumbnailJob"]
    end

    subgraph DB["SQLite"]
        P[("primary")]
        Q[("queue")]
        CB[("cable")]
    end

    X["X API v2"]
    AI["AI 校正（現行モック）"]

    UI -- "HTTP" --> C
    C --> M --> P
    C -- "同期（今すぐ投稿）" --> X
    C -- "enqueue" --> Q
    M -- "enqueue" --> Q
    Q --> PJ & DJ & AJ & TJ
    PJ -- "POST /2/media/upload, /2/tweets" --> X
    AJ --> AI
    M -- "broadcast" --> CB
    TJ -- "broadcast" --> CB
    CB -- "WebSocket（Turbo Streams）" --> UI
```

- ジョブとリアルタイム配信は、Rails 8 標準の Solid Queue / Solid Cable を使い、どちらも SQLite に保存する。Redis は使わない。
- ジョブの一覧

| ジョブ | キュー | 起動のきっかけ | 役割 |
| :--- | :--- | :--- | :--- |
| `PublishPostJob` | `posting` | 予約時刻 / `DispatchDuePostsJob` | 予約状態・レビュー判定を確認し、`PostPublisher` で X へ投稿する |
| `DispatchDuePostsJob` | `posting` | 毎分（`config/recurring.yml`） | 予約時刻を過ぎても `scheduled` のままの投稿を拾い、`PublishPostJob` に入れる（取りこぼし対策） |
| `ProofreadJob` | `ai` | AI 校正の依頼 | 校正案を作成し、結果を `Proofreading` に記録する（現行はモック実装） |
| `AlbumImageThumbnailJob` | `ai` | アルバム画像の登録・差替 | Active Storage バリアント `:thumb`（160×160）を生成し、状態更新と Turbo Streams 配信を行う |
| `ActiveStorage::PurgeJob` | `ai` | 不要 blob の非同期削除 | `config.active_storage.queues.purge = :ai` により稼働中キューで削除する |

- **運用上の注意点**: `config/recurring.yml` の本番用 `clear_solid_queue_finished_jobs` には `queue` 指定がない（既定の `default` キューに入る）一方、`config/queue.yml` のワーカーは `posting` と `ai` のみを監視しているため、完了ジョブの定期削除が実行されない構成になっている。本番運用前にキュー指定またはワーカー監視対象を合わせる必要がある。

---

## 2. 今すぐ投稿

```mermaid
sequenceDiagram
    autonumber
    actor U as メンバー
    participant C as PostsController#publish
    participant P as Post
    participant Pub as PostPublisher
    participant S as SocialAccount
    participant X as X API
    participant B as 全メンバーの画面

    U->>C: POST /projects/:project_id/posts/:id/publish
    C->>P: claim_for_publishing!（status が draft/scheduled/failed なら posting にする）
    alt 更新できた（自分が最初）
        C->>Pub: call（リクエスト内で同期実行）
        Pub->>S: fresh_access_token!（期限が近ければ更新する）
        opt 画像添付あり（最大4枚）
            Pub->>X: POST /2/media/upload（画像ごとに media_id 取得）
        end
        Pub->>X: POST /2/tweets（本文＋media_ids）
        alt 成功
            X-->>Pub: 投稿ID
            Pub->>P: published / posted_at / external_post_id / external_post_url
            P-->>B: プロジェクト一覧をリフレッシュ（「投稿済み」）
        else 失敗
            Pub->>P: failed / error_code / error_message
            P-->>B: プロジェクト一覧をリフレッシュ（「投稿失敗」）
        end
    else 更新できなかった（ほかの人が先、または対象外ステータス）
        C-->>U: 失敗アラートを表示
    end
```

- **二重投稿の防止**: ステータスを `posting` へ移すときは、`UPDATE posts SET status = posting WHERE id = ? AND status IN (...)` を実行し、更新した行数が1のときだけ先へ進む。2人がほぼ同時に押しても、X API を呼ぶのは1回だけになる。
- `posted_at` には、X API が成功を返した時刻を記録する（X API v2 の投稿作成のレスポンスには、投稿日時が含まれないため）。
- **設計前提（A-7）との差異**: 初期設計では `PublishPostJob` による非同期実行を想定していたが、現行の `PostsController#publish` はリクエスト内で `PostPublisher#call` を同期実行している（そのため 429 レート制限時のジョブリトライも今すぐ投稿では行われない）。

---

## 3. 予約投稿

### 3.1 予約の設定・変更・取消・レビュー判定

| 操作 | `Post` の更新 | ジョブ |
| :--- | :--- | :--- |
| 作成/編集で予約する | `status: scheduled`, `scheduled_at`, `requires_review`, `publisher` | `PublishPostJob.set(wait_until: scheduled_at).perform_later(post, scheduled_at:)` |
| 詳細から予約/日時変更する | `schedule!`（`status: scheduled`, `scheduled_at`, `publisher`, エラー消去） | 新しい日時で同じようにジョブを登録する。古いジョブは消さない |
| 取り消す | `cancel_schedule!`（`status: draft`, `scheduled_at: nil`, `publisher: nil`） | 何もしない |

ジョブを取り消したり探したりする代わりに、**ジョブを実行するときに確認する**方式にする。

```ruby
class PublishPostJob < ApplicationJob
  queue_as :posting

  retry_on XApi::RateLimitError, wait: :polynomially_longer, attempts: 3 do |job, error|
    post = job.arguments.first
    post.mark_failed!(code: error.code, message: I18n.t("posts.publish.errors.rate_limited")) if post.is_a?(Post) && post.reload.posting?
  end

  def perform(post, scheduled_at: nil)
    return unless scheduled_at

    post.reload
    if executions == 1
      return unless post.claim_due_for_publishing!(scheduled_at: scheduled_at)

      post.reload
    end
    return unless post.posting?

    PostPublisher.new(post, raise_on_rate_limit: true).call
  end
end
```

- `claim_due_for_publishing!` はトランザクション内で `lock_version = lock_version` の更新による SQLite 書き込みロックを取得し、レビュー登録（`PostReviewsController`）や編集（`PostsController#update`）との競合を防ぐ。
- `requires_review?` が真で `post_reviews.ng.exists?` の場合、投稿せず `PostReviewExpiration` に記録し、`status` を `expired` に更新して終了する。
- 日時を変更した後の古いジョブは、`scheduled_at`（秒単位比較）が一致しないので何もしない。取り消した後のジョブは `scheduled?` が偽になるので何もしない。
- サーバーが止まっていた間に予約時刻が過ぎた場合は、Solid Queue がジョブを DB に保存しているので再起動後に実行され、失われた場合も `DispatchDuePostsJob` が毎分拾う。現行実装では遅延時間の上限は設けていない（→ Q7）。

### 3.2 失敗したときの扱い

| 原因 / X API の応答 | `error_code` | 現行実装の扱い |
| :--- | :--- | :--- |
| 投稿先アカウント未連携 | `unlinked` | `failed` にし未連携エラーを表示 |
| 401（トークンが無効） | `unauthorized` | `PostPublisher` 内でリフレッシュトークンを使って1回だけ再試行する。それでも失敗したら `failed` |
| 403（同じ内容の投稿・権限なし） | `duplicate` / `forbidden` | 再試行せずに `failed` |
| 400 / 413 / 422・添付ファイル欠損 | `invalid` | 再試行せずに `failed` |
| 429（レート制限） | `rate_limited` | 予約ジョブでは `retry_on`（`wait: :polynomially_longer`, `attempts: 3`）で再試行し、失敗時は `failed`（※`x-rate-limit-reset` ヘッダ参照は未実装。今すぐ投稿は同期実行のためリトライせず即 `failed`） |
| タイムアウト・5xx・画像処理未完了 | `unknown` | **X 側で投稿されている可能性がある**ので再試行しない。`failed` にし、X 上で確認するよう画面に出す |
| ワーカーが途中で落ちた（`posting` のまま残る） | `unknown` | ※設計案では `DispatchDuePostsJob` が一定時間以上 `posting` の投稿を `failed` にする想定だが、`[未実装]` |

---

## 4. リアルタイム画面更新

### 4.1 方式

用途に応じて 2 つの方式を使い分けている。

1. **投稿一覧の更新: Turbo 8 のページリフレッシュ配信（morphing）**

```erb
<%# app/views/layouts/application.html.erb の <head> %>
<%= turbo_refreshes_with method: :morph, scroll: :preserve %>

<%# app/views/projects/show.html.erb %>
<%= turbo_stream_from @project, :posts %>
```

```ruby
class Post < ApplicationRecord
  broadcasts_refreshes_to ->(post) { [post.project, :posts] }
end
```

- `Post` が作成・更新・削除されると（ジョブの中での更新も含む）、同じプロジェクトを開いている全員の画面が自動で最新の状態を取り直す。
- 配信するのは「更新された」という合図だけで、HTML は各ユーザーが自分の権限で取り直す。
- **現状の注意点**: 編集中のフォーム上書きを防ぐ `data-turbo-permanent` は未適用。

2. **画像アルバムの更新: Turbo Streams 部分配信**

```erb
<%# app/views/projects/show.html.erb / app/views/posts/show.html.erb / app/views/album_images/index.html.erb %>
<%= turbo_stream_from @project, :album %>
```

- アルバム画像の追加（`append`）、名前/画像更新および `AlbumImageThumbnailJob` 完了時のサムネイル差し替え（`replace`）、削除（`remove`）を Turbo Streams で個別ターゲットへ配信する。
- 投稿作成・編集フォームではチェックボックス要素を置換せずサムネイル要素（`data-blob-id` 付き）のみ差し替えることで、入力中の本文や選択状態を保持したままサムネイルと最新状態を反映する。選択中の画像が差し替え・削除された場合は Stimulus（`image_selection_controller.js`）とサーバー側検証の両方で検出しエラー表示する。

3. **AI 校正の配信（未実装）**
- `app/views/posts/show.html.erb` は `turbo_stream_from @post, :proofreadings` を購読しているが、`Proofreading` / `ProofreadJob` からの配信処理は未実装。

### 4.2 配信されるタイミング

| きっかけ | 画面の変化 |
| :--- | :--- |
| 投稿の作成・編集・削除・予約・取消・投稿完了・失敗・時間切れ | プロジェクト画面（`[project, :posts]`）がリフレッシュされる |
| アルバム画像の追加・編集・削除・サムネイル生成完了 | アルバム管理画面および投稿作成・編集画面の画像選択肢（`[project, :album]`）が部分更新される |

---

## 5. AI 校正

```mermaid
sequenceDiagram
    autonumber
    actor U as メンバー
    participant C as ProofreadingsController
    participant R as Proofreading
    participant J as ProofreadJob

    U->>C: POST /projects/:project_id/posts/:post_id/proofreadings（mode, instruction）
    C->>R: create!（source_body: 今の本文, status: pending）
    C->>J: perform_later(proofreading)
    C-->>U: 依頼完了メッセージを表示
    J->>R: succeeded / suggested_body / explanation / ai_model("mock")
    U->>C: POST /projects/:project_id/posts/:post_id/proofreadings/:proofreading_id/apply
    C->>R: apply!（with_review_lock 内で本文を置き換え、applied_at を記録）
```

- `ProofreadJob` は `ai` キューで非同期実行されるが、現行実装は外部 AI API を呼ばず空白整形などを行うモック実装。
- `apply!` は本文が依頼時から変更済み（`stale?`）の場合はエラーで拒否する。反映に成功すると `PostVersion` が記録され、レビュー判定は解除される。
- 文字単位の差分表示および校正完了時のリアルタイム配信は未実装。外部 AI API の選定・キー管理は → Q6。

---

## 6. X のトークン管理

- ログイン（`User`）と投稿先連携（`SocialAccount`）は、どちらも X の OAuth 2.0（PKCE、OmniAuth `twitter2`）を使う。
- ログイン用スコープは `tweet.read users.read`（トークン非保存）、投稿先連携用スコープは `tweet.read tweet.write users.read offline.access media.write`（`SocialAccountConnectionToken` で管理者と対象プロジェクトを検証）。
- アクセストークンは約 2 時間で切れる。`PostPublisher` は `SocialAccount#fresh_access_token!` を呼び、期限まで 5 分を切っていればリフレッシュトークンで更新する。401 発生時も 1 回だけ強制更新して再試行する。
- X のリフレッシュトークンは使うたびに新しいものに替わるため、`SocialAccount#with_lock` で更新処理を直列化する。
- トークンは Active Record Encryption（`encrypts`）で暗号化して保存する。

---

## 7. 実装済みの主な設定

| ファイル | 設定内容 | 理由 |
| :--- | :--- | :--- |
| `config/application.rb` | `config.time_zone = "Tokyo"`、`i18n`（`ja` / `en`）、`active_storage.queues.purge = :ai`、`variant_processor`（`vips` / `mini_magick`） | JST 入出力、日英切替、稼働中キューでの purge、サムネイル処理 |
| `config/environments/development.rb` | `config.active_job.queue_adapter = :solid_queue`、`config.solid_queue.connects_to` | 開発環境でも DB 永続化された予約ジョブを動かすため |
| `config/database.yml` | `primary` / `queue` / `cable`（本番は `cache` も）の SQLite 設定 | Solid Queue / Solid Cable を SQLite で動かすため |
| `config/cable.yml` | `adapter: solid_cable`（`polling_interval: 0.1.seconds`） | ワーカー別プロセスからの Turbo Streams 配信を Web 画面へ届けるため |
| `Procfile.dev` | `web` / `css` / `jobs: bin/jobs` | `bin/dev` でワーカーも一緒に起動するため |
| `config/recurring.yml` | `DispatchDuePostsJob` を `every minute` で登録（development / production） | 予約の取りこぼし対策 |
| `config/queue.yml` | `posting`（2 threads）と `ai`（1 thread）のキュー分離 | AI 校正やサムネイル生成が混んでいても投稿が遅れないようにするため |

本番では、Kamal で 1 台に配置し、Puma の中でワーカーも動かす（`SOLID_QUEUE_IN_PUMA=true`）ことを想定している。
