# システム構成・処理方式

投稿（今すぐ / 予約）、リアルタイム画面更新、AI 校正、X のトークン管理をどう実装するかをまとめる。
モデルの定義は [entities.md](./entities.md) を参照。

---

## 1. 全体構成

```mermaid
flowchart LR
    subgraph Browser["ブラウザ（各メンバー）"]
        UI["Turbo / Stimulus"]
    end

    subgraph App["Rails 8.1（Puma）"]
        C["Controllers"]
        M["Models"]
    end

    subgraph Jobs["Solid Queue ワーカー"]
        PJ["PublishPostJob"]
        DJ["DispatchDuePostsJob（毎分）"]
        AJ["ProofreadJob"]
    end

    subgraph DB["SQLite"]
        P[("primary")]
        Q[("queue")]
        CB[("cable")]
    end

    X["X API v2"]
    AI["AI（LLM）API"]

    UI -- "HTTP" --> C
    C --> M --> P
    C -- "enqueue" --> Q
    Q --> PJ & DJ & AJ
    PJ -- "POST /2/tweets" --> X
    AJ --> AI
    M -- "broadcast" --> CB
    CB -- "WebSocket（Turbo Streams）" --> UI
```

- ジョブとリアルタイム配信は、Rails 8 標準の Solid Queue / Solid Cable を使い、どちらも SQLite に保存する。Redis は使わない。
- ジョブの一覧

| ジョブ | キュー | 起動のきっかけ | 役割 |
| :--- | :--- | :--- | :--- |
| `PublishPostJob` | `posting` | 今すぐ投稿 / 予約時刻 | X に投稿し、結果を `Post` に記録する |
| `DispatchDuePostsJob` | `posting` | 毎分（`config/recurring.yml`） | 予約時刻を過ぎても `scheduled` のままの投稿を拾い、`PublishPostJob` に入れる（取りこぼし対策） |
| `ProofreadJob` | `ai` | AI 校正の依頼 | AI API を呼び、結果を `Proofreading` に記録する |

---

## 2. 今すぐ投稿

```mermaid
sequenceDiagram
    autonumber
    actor U as メンバー
    participant C as PostPublicationsController
    participant P as Post
    participant J as PublishPostJob
    participant S as SocialAccount
    participant X as X API
    participant B as 全メンバーの画面

    U->>C: POST /posts/:id/publication
    C->>P: claim_for_publishing!（status が draft/scheduled/failed なら posting にする）
    alt 更新できた（自分が最初）
        C->>J: perform_later(post)
        P-->>B: 「投稿中」に更新
    else 更新できなかった（ほかの人が先）
        C-->>U: 「すでに投稿処理中か、投稿済みです」
    end
    J->>S: fresh_access_token!（期限が近ければ更新する）
    J->>X: 本文を投稿
    alt 成功
        X-->>J: 投稿ID
        J->>P: published / posted_at / external_post_id / external_post_url
        P-->>B: 「投稿済み（日時・リンク）」に更新
    else 失敗
        J->>P: failed / error_code / error_message
        P-->>B: 「投稿失敗」とエラー内容を表示
    end
```

- **二重投稿の防止**: ステータスを `posting` へ移すときは、`UPDATE posts SET status = posting WHERE id = ? AND status IN (...)` を実行し、更新した行数が1のときだけ先へ進む。2人がほぼ同時に押しても、X API を呼ぶのは1回だけになる。
- `posted_at` には、X API が成功を返した時刻を記録する（X API v2 の投稿作成のレスポンスには、投稿日時が含まれないため）。

---

## 3. 予約投稿

### 3.1 予約の設定・変更・取消

| 操作 | `Post` の更新 | ジョブ |
| :--- | :--- | :--- |
| 予約する | `status: scheduled`, `scheduled_at`, `publisher` | `PublishPostJob.set(wait_until: scheduled_at).perform_later(post, scheduled_at:)` |
| 日時を変える | `scheduled_at` を更新する | 新しい日時で同じようにジョブを登録する。古いジョブは消さない |
| 取り消す | `status: draft`, `scheduled_at: nil` | 何もしない |

ジョブを取り消したり探したりする代わりに、**ジョブを実行するときに確認する**方式にする。

```ruby
class PublishPostJob < ApplicationJob
  queue_as :posting

  def perform(post, scheduled_at: nil)
    if scheduled_at # 予約投稿として起動された場合
      # 秒単位で比べる（ジョブ引数と DB で、時刻の精度が違うことがあるため）
      return unless post.scheduled? && post.scheduled_at.to_i == scheduled_at.to_i && post.scheduled_at <= Time.current
      return unless post.claim_for_publishing!(from: %w[scheduled])
    end
    return unless post.reload.posting?

    PostPublisher.new(post).call # X への投稿と、結果の記録
  end
end
```

- 日時を変更した後の古いジョブは、`scheduled_at` が一致しないので何もしない。
- 取り消した後のジョブは、`scheduled?` が偽になるので何もしない。
- サーバーが止まっていた間に予約時刻が過ぎた場合は、Solid Queue がジョブを DB に保存しているので、再起動後に実行される。何かの理由でジョブが失われた場合も、`DispatchDuePostsJob` が毎分拾う。予約時刻から大きく遅れた投稿をどう扱うか → Q7

### 3.2 失敗したときの扱い

| X API の応答 | `error_code` | 扱い |
| :--- | :--- | :--- |
| 401（トークンが無効） | `unauthorized` | トークンを1回だけ更新して再試行する。それでも失敗したら `failed` にし、管理者に連携し直してもらう |
| 403（同じ内容の投稿・権限なし） | `duplicate` / `forbidden` | 再試行せずに `failed` |
| 400 / 422（文字数オーバーなど） | `invalid` | 再試行せずに `failed` |
| 429（レート制限） | `rate_limited` | 投稿されていないことが確かなので、`x-rate-limit-reset` の時刻まで待って最大3回再試行する。それでも失敗したら `failed` |
| タイムアウト・5xx | `unknown` | **X 側で投稿されている可能性がある**ので、再試行しない。`failed` にし、X 上で確認するよう画面に出す |
| ワーカーが途中で落ちた（`posting` のまま残る） | `unknown` | `DispatchDuePostsJob` が、一定時間（例: 10分）以上 `posting` のままの投稿を `failed` にする |

---

## 4. リアルタイム画面更新

### 4.1 方式

Turbo 8 の **ページリフレッシュの配信（morphing）** を基本にする。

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

- `Post` が作成・更新・削除されると（ジョブの中での更新も含む）、同じプロジェクトを開いている全員の画面が、自動で最新の状態を取り直す。
- **この方式にした理由**
  - 配信するのは「更新された」という合図だけで、HTML は各ユーザーが自分の権限で取り直す。そのため、「この人には削除ボタンを出す」といった表示の違いが崩れない。部分テンプレートを配信する方式（`broadcast_replace_to`）では `current_user` が使えないので、権限によって表示を変えられない。
  - 短い間に何回更新されても、配信は1回にまとめられる。自分の操作による配信は、自分の画面には届かない。
- **注意点**
  - 編集中のフォームが上書きされないように、フォームの要素に `data-turbo-permanent` を付ける。保存するときに、楽観的ロック（`lock_version`）で衝突を検出する。
  - 一覧の件数が多くなって取り直しが重くなったら、該当するカードだけを差し替える `broadcast_replace_later_to` に切り替える。
- AI 校正の結果は、下書きの詳細画面（`turbo_stream_from post, :proofreadings`）にだけ配信する。

### 4.2 配信されるタイミング

| きっかけ | 画面の変化 |
| :--- | :--- |
| 下書きの作成・編集・削除 | 一覧にカードが追加される・変わる・なくなる |
| 担当者の変更 | 担当者のアイコンが変わる（「誰がやっているか」が分かる） |
| 予約・取消 | 「予約中（日時）」の表示が出る・消える |
| 投稿処理の開始 | 「投稿中」になり、投稿ボタンが押せなくなる |
| 投稿の成功 | 「投稿済み」と投稿日時・X へのリンクが出る |
| 投稿の失敗 | 「投稿失敗」とエラー内容が出る |

---

## 5. AI 校正

```mermaid
sequenceDiagram
    autonumber
    actor U as メンバー
    participant C as ProofreadingsController
    participant R as Proofreading
    participant J as ProofreadJob
    participant AI as AI API

    U->>C: POST /posts/:id/proofreadings（mode, instruction）
    C->>R: create!（source_body: 今の本文, status: pending）
    C->>J: perform_later(proofreading)
    C-->>U: 「校正中…」を表示
    J->>AI: システムプロンプト（モード別）＋ 本文
    AI-->>J: 校正後の本文 ＋ 修正理由（JSON で返させる）
    J->>R: succeeded / suggested_body / explanation / ai_model
    R-->>U: 差分と修正理由を表示
    U->>C: POST /proofreadings/:id/application
    C->>R: apply!（本文を置き換え、applied_at を記録）
```

- AI API の呼び出しはジョブで行う。応答に数秒〜数十秒かかっても、Web のリクエストを待たせない。
- プロンプトには「X の文字数の上限内に収めること」「意味を変えないこと」を必ず入れる。返ってきた本文の文字数は、アプリ側でも確認する。
- 差分は、文字単位の差分をサーバー側で作って表示する（日本語は単語で区切れないため）。
- どの AI を使うか、API キーをどこで管理するか → Q6

---

## 6. X のトークン管理

- ログイン（`User`）と投稿（`SocialAccount`）は、どちらも X の OAuth 2.0（PKCE）を使う。ただし保存するトークンは、投稿用のものだけ。
- アクセストークンは約2時間で切れる。`PublishPostJob` の中で、期限まで5分を切っていればリフレッシュトークンで更新する。
- X のリフレッシュトークンは使うたびに新しいものに替わる。ジョブを並行して動かすと二重に更新してトークンが使えなくなるので、`SocialAccount#with_lock` で更新処理を1つずつ行う。
- トークンは Active Record Encryption（`encrypts`）で暗号化して保存する。

---

## 7. 設定の変更点（実装を始めるとき）

| ファイル | 変更内容 | 理由 |
| :--- | :--- | :--- |
| `config/application.rb` | `config.time_zone = "Tokyo"` | 予約日時を日本時間で入力・表示するため。DB には UTC で保存される |
| `config/environments/development.rb` | `config.active_job.queue_adapter = :solid_queue` と `config.solid_queue.connects_to` | 今の開発環境ではジョブをメモリ上で動かす設定（async）になっており、再起動すると予約が消える |
| `config/database.yml`（development） | `queue` / `cable` のデータベースを足す | 開発環境でも Solid Queue / Solid Cable を使うため |
| `config/cable.yml`（development） | `adapter: solid_cable` | ジョブのワーカー（別プロセス）からの配信を、Web の画面に届けるため（async ではプロセスをまたいで届かない） |
| `Procfile.dev` | `jobs: bin/jobs` を足す | `bin/dev` でワーカーも一緒に起動するため |
| `config/recurring.yml` | `DispatchDuePostsJob` を `every minute` で登録する（development と production） | 予約の取りこぼし対策 |
| `config/queue.yml` | `posting` と `ai` のキューを分ける | AI 校正が混んでいても、投稿が遅れないようにするため |

本番では、Kamal で1台に配置し、Puma の中でワーカーも動かす（`SOLID_QUEUE_IN_PUMA=true`）ことを想定している。
