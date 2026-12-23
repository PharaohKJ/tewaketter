# エンティティ一覧・モデル設計

Rails（8.1 / SQLite）の ActiveRecord モデルにそのまま落とせる粒度で、エンティティを定義する。
`[推測]` と `→ Qn` の意味は [use_cases.md](./use_cases.md) と同じ。

---

## 1. エンティティ一覧

| モデル | テーブル | 役割 | 主な関連 |
| :--- | :--- | :--- | :--- |
| `User` | `users` | X アカウントでログインする利用者 | `Membership`, `Session` |
| `Session` | `sessions` | ログインセッション（Rails 8 の認証ジェネレータと同じ形） | `User` |
| `Project` | `projects` | 投稿を手分けする単位 | `Membership`, `Invitation`, `Post`, `AlbumImage`, `Tag`, `ProjectRelatedUrl`, `ProjectEvent`, `SocialAccount` |
| `ProjectRelatedUrl` | `project_related_urls` | プロジェクトに紐づくラベル・URL ペアの関連 URL（複数登録可） | `Project` |
| `ProjectEvent` | `project_events` | プロジェクトに紐づく告知・イベント情報（複数登録可、文章アシスタントで選択参照） | `Project` |
| `Membership` | `memberships` | ユーザーとプロジェクトを結び、ロール（管理者 / 参加者）を持つ | `User`, `Project` |
| `Invitation` | `invitations` | ロールを指定した招待リンク | `Project`, `User` |
| `SocialAccount` | `social_accounts` | 投稿先の SNS アカウントと OAuth トークン → Q1 | `Project` |
| `AlbumImage` | `album_images` | プロジェクト単位の投稿用画像アルバム（サムネイル状態管理つき） | `Project` |
| `Post` | `posts` | 下書きから投稿済みまでを1レコードで表す投稿本体 | `Project`, `User`, `PostVersion`, `Tag`, `PostReview`, `PostReviewExpiration`, `Proofreading` |
| `PostVersion` | `post_versions` | 投稿の作成・編集時のタイトル・本文の版履歴 | `Post`, `User` |
| `Tag` | `tags` | プロジェクト単位のタグ | `Project`, `Post` |
| `PostTag` | `post_tags` | 投稿とタグの中間テーブル | `Post`, `Tag` |
| `PostReview` | `post_reviews` | 投稿に対するメンバーごとの OK / NG レビュー判定 | `Post`, `User` |
| `PostReviewExpiration` | `post_review_expirations` | レビュー付き予約が NG により時間切れになった履歴 | `Post` |
| `Proofreading` | `proofreadings` | 下書きに対する AI 校正の依頼と結果 | `Post`, `User` |

Active Storage の添付ファイル:
- `Project`: `has_one_attached :image`（プロジェクト画像。PNG / JPEG / WEBP / GIF、最大 10 MB、`card` 640×360 / `thumb` 160×160 バリアント）
- `AlbumImage`: `has_one_attached :image`（アルバム画像。PNG / JPEG / WEBP / GIF、最大 5 MB、`thumb` 160×160 バリアントを非同期生成）
- `Post`: `has_many_attached :images`（投稿画像。アルバムから選択した blob 等を最大 4 枚、各 5 MB 以下で添付。動画とアニメーション GIF は未対応）

---

## 2. ER図

```mermaid
erDiagram
    USERS ||--o{ SESSIONS : "logs in"
    USERS ||--o{ MEMBERSHIPS : "joins"
    PROJECTS ||--o{ MEMBERSHIPS : "has"
    USERS ||--o{ PROJECTS : "creates"

    PROJECTS ||--o{ INVITATIONS : "has"
    USERS ||--o{ INVITATIONS : "invites / accepts"

    SOCIAL_ACCOUNTS |o--o{ PROJECTS : "posts for"
    USERS |o--o{ SOCIAL_ACCOUNTS : "connects"

    PROJECTS ||--o{ ALBUM_IMAGES : "has"
    PROJECTS ||--o{ TAGS : "has"
    PROJECTS ||--o{ PROJECT_RELATED_URLS : "has"
    PROJECTS ||--o{ PROJECT_EVENTS : "has"

    PROJECTS ||--o{ POSTS : "has"
    USERS ||--o{ POSTS : "authors / is assigned / publishes"

    POSTS ||--o{ POST_VERSIONS : "has"
    USERS ||--o{ POST_VERSIONS : "edits"

    POSTS ||--o{ POST_TAGS : "has"
    TAGS ||--o{ POST_TAGS : "categorizes"

    POSTS ||--o{ POST_REVIEWS : "has"
    USERS ||--o{ POST_REVIEWS : "reviews"

    POSTS ||--o{ POST_REVIEW_EXPIRATIONS : "records"

    POSTS ||--o{ PROOFREADINGS : "has"
    USERS ||--o{ PROOFREADINGS : "requests"

    USERS {
        integer id PK
        string x_uid UK "X のユーザーID（不変）"
        string username "X のユーザー名（@なし）"
        string name "表示名"
        string avatar_url "アイコンURL"
    }

    SESSIONS {
        integer id PK
        integer user_id FK
        string ip_address
        string user_agent
    }

    PROJECTS {
        integer id PK
        string name "プロジェクト名"
        text description "説明（最大2000文字）"
        text hashtags "ハッシュタグ"
        integer creator_id FK "作成者"
        integer social_account_id FK "投稿先（未連携ならNULL）"
        datetime archived_at "アーカイブ日時"
    }

    PROJECT_RELATED_URLS {
        integer id PK
        integer project_id FK
        string label "ラベル（最大100文字）"
        string url "URL（http/https、最大2000文字）"
        integer position "表示順"
    }

    PROJECT_EVENTS {
        integer id PK
        integer project_id FK
        string name "イベント名（最大200文字）"
        text description "イベントの説明（最大2000文字）"
        datetime starts_at "開始日時"
        datetime ends_at "終了日時"
        boolean schedule_tentative "日時は仮決めか"
        string venue "場所"
        string organizer "主催者"
        string audience "対象者（想定読者・参加対象者）"
        string url "イベント個別URL"
        text hashtags "イベントのハッシュタグ"
    }

    MEMBERSHIPS {
        integer id PK
        integer project_id FK
        integer user_id FK
        integer role "admin / participant"
    }

    INVITATIONS {
        integer id PK
        integer project_id FK
        integer inviter_id FK "招待した人"
        string token UK "招待URL用トークン"
        integer role "付与するロール"
        string invitee_username "相手のXユーザー名（任意）"
        datetime expires_at "有効期限"
        datetime accepted_at "使用日時"
        integer accepted_by_id FK "使用した人"
        datetime revoked_at "取消日時"
    }

    SOCIAL_ACCOUNTS {
        integer id PK
        integer provider "x"
        string external_uid "SNS側のユーザーID"
        string username "SNS側のユーザー名"
        string name "表示名"
        string avatar_url "アイコンURL"
        text access_token "暗号化"
        text refresh_token "暗号化"
        datetime token_expires_at "アクセストークン期限"
        integer connected_by_id FK "連携した人"
    }

    ALBUM_IMAGES {
        integer id PK
        integer project_id FK
        string title "画像名（最大100文字）"
        string thumbnail_status "pending / ready / failed"
        string thumbnail_generation "サムネイル生成世代UUID"
    }

    POSTS {
        integer id PK
        integer project_id FK
        integer author_id FK "作成者"
        integer assignee_id FK "担当者（任意）"
        integer publisher_id FK "投稿/予約した人"
        string title "管理用タイトル（最大100文字）"
        text body "本文（最大280文字）"
        integer status "draft / scheduled / posting / published / failed / expired"
        boolean requires_review "レビュー付き予約か"
        datetime scheduled_at "予約日時"
        datetime posted_at "投稿日時"
        string external_post_id "SNS側の投稿ID"
        string external_post_url "SNS側の投稿URL"
        string error_code "失敗の種類"
        text error_message "失敗の詳細"
        integer lock_version "楽観的ロック用"
    }

    POST_VERSIONS {
        integer id PK
        integer post_id FK
        integer editor_id FK "編集者"
        integer version_number "版番号（投稿内一意）"
        string editor_name "編集者名スナップショット"
        string title "管理用タイトル"
        text body "本文"
    }

    TAGS {
        integer id PK
        integer project_id FK
        string name "タグ名（プロジェクト内一意、最大30文字）"
    }

    POST_TAGS {
        integer id PK
        integer post_id FK
        integer tag_id FK
    }

    POST_REVIEWS {
        integer id PK
        integer post_id FK
        integer user_id FK
        integer decision "ok / ng"
    }

    POST_REVIEW_EXPIRATIONS {
        integer id PK
        integer post_id FK
        datetime scheduled_at "元の予約日時"
        datetime expired_at "時間切れ日時"
    }

    PROOFREADINGS {
        integer id PK
        integer post_id FK
        integer requester_id FK "依頼した人"
        integer mode "校正モード"
        text instruction "自由指示（custom時）"
        text source_body "依頼時点の本文"
        text suggested_body "校正後の本文"
        text explanation "修正理由"
        integer status "pending / succeeded / failed"
        string ai_model "使用したモデル名"
        text error_message "失敗の詳細"
        datetime applied_at "本文に反映した日時"
    }
```

全テーブルに `created_at` / `updated_at` を持つ（`post_versions` のみ `created_at` のみ。図では省略）。SQLite のため、主キー・外部キーの型は `integer` と書いている。最新の正確なスキーマ定義は `db/schema.rb` を参照。

---

## 3. モデル定義

### 3.1 User

X アカウントでログインした利用者。ログインには本人確認だけが必要なので、X のトークンは持たない [推測]。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `x_uid` | string | NOT NULL, UNIQUE | X のユーザー ID。ユーザー名は変わることがあるので、こちらで同じ人かどうかを判定する |
| `username` | string | NOT NULL | X のユーザー名。ログインのたびに最新の値に更新する |
| `name` | string | NOT NULL | 表示名 |
| `avatar_url` | string | | アイコン URL |

```ruby
class User < ApplicationRecord
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :projects, through: :memberships
  has_many :created_projects, class_name: "Project", foreign_key: :creator_id, inverse_of: :creator, dependent: :restrict_with_exception
  has_many :authored_posts, class_name: "Post", foreign_key: :author_id, inverse_of: :author, dependent: :restrict_with_exception
  has_many :assigned_posts, class_name: "Post", foreign_key: :assignee_id, inverse_of: :assignee
  has_many :sent_invitations, class_name: "Invitation", foreign_key: :inviter_id, inverse_of: :inviter

  normalizes :username, with: ->(username) { username.to_s.strip.delete_prefix("@").downcase }

  validates :x_uid, presence: true, uniqueness: true
  validates :username, :name, presence: true
end
```

- ユーザーを削除（退会）しても、作成した下書きや投稿の記録は残す。外部キーの扱いは「退会」を作るときに決める（初期の範囲外 [推測]）。

### 3.2 Session

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `user_id` | references | NOT NULL, FK | |
| `ip_address` | string | | |
| `user_agent` | string | | |

- Rails 8 の認証ジェネレータが作る `Session` / `Current` / `Authentication` concern と同じ形にし、パスワード認証の部分を X の OAuth（OmniAuth など）に置き換える。

### 3.3 Project

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `name` | string | NOT NULL | 100文字以内（文章アシスタントでも参照） |
| `description` | text | | 説明（2,000文字以内、任意。文章アシスタントでも参照） |
| `hashtags` | text | | ハッシュタグ（200文字以内、任意。文章アシスタントでも参照） |
| `creator_id` | references | NOT NULL, FK → users | 作成者（記録用。権限は `Membership` で判定する） |
| `social_account_id` | references | FK → social_accounts | 投稿先。未連携なら NULL |
| `archived_at` | datetime | | NULL でなければアーカイブ中（※アーカイブ操作 UI は未実装） |

- Active Storage: `has_one_attached :image`（PNG / JPEG / WEBP / GIF、最大 10 MB、マジックバイト検証、`card` 640×360・`thumb` 160×160 バリアント）

```ruby
class Project < ApplicationRecord
  belongs_to :creator, class_name: "User", inverse_of: :created_projects
  belongs_to :social_account, optional: true

  has_one_attached :image do |attachable|
    attachable.variant :card, resize_to_fill: [ 640, 360 ]
    attachable.variant :thumb, resize_to_fill: [ 160, 160 ]
  end

  has_many :memberships, dependent: :destroy
  has_many :members, through: :memberships, source: :user
  has_many :invitations, dependent: :destroy
  has_many :posts, dependent: :destroy
  has_many :album_images, dependent: :destroy
  has_many :tags, dependent: :destroy
  has_many :related_urls, -> { order(:position, :id) }, class_name: "ProjectRelatedUrl", dependent: :destroy
  has_many :events, -> { ordered }, class_name: "ProjectEvent", dependent: :destroy

  validates :name, presence: true, length: { maximum: 100 }
  validates :description, length: { maximum: 2000 }, allow_blank: true
  validates :hashtags, length: { maximum: 200 }, allow_blank: true
  validate :related_urls_count_within_limit

  scope :active, -> { where(archived_at: nil) }
  after_create :add_creator_as_admin
end
```

### 3.3.1 ProjectRelatedUrl

プロジェクトに複数登録できるラベル・URL のペア（1 プロジェクトあたり最大 20 件）。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `label` | string | NOT NULL | ラベル（100文字以内、例: メインページ） |
| `url` | string | NOT NULL | URL（http/https かつホスト名必須、2,000文字以内） |
| `position` | integer | NOT NULL, default 0 | 表示順 |

### 3.3.2 ProjectEvent

1 プロジェクトに対して複数登録できる告知・イベント情報。プロジェクトメンバー全員が登録・編集・削除でき、X 用文章アシスタントで参照対象として選択できる。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `name` | string | NOT NULL | イベント名（200文字以内） |
| `description` | text | | イベントの説明（2,000文字以内、任意） |
| `starts_at` | datetime | | 開始日時（任意） |
| `ends_at` | datetime | | 終了日時（任意。開始日時以降） |
| `schedule_tentative` | boolean | NOT NULL, default false | 日時が仮決め（予定・変更の可能性あり）かどうか |
| `venue` | string | | 場所（500文字以内、任意） |
| `organizer` | string | | 主催者（200文字以内、任意） |
| `audience` | string | | 対象者（想定読者・参加対象者。500文字以内、任意。運営メンバーではなく X 告知を読む層・イベント参加対象層を指定し、文章アシスタントの表現調整や整合性チェックに利用） |
| `url` | string | | イベント個別 URL（http/https かつホスト名必須、2,000文字以内、任意） |
| `hashtags` | text | | イベント固有のハッシュタグ（200文字以内、任意。文章アシスタントの既定ハッシュタグとしてプロジェクト設定と合わせて利用） |

### 3.4 Membership

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `user_id` | references | NOT NULL, FK | |
| `role` | integer | NOT NULL, default 1 | `admin: 0`, `participant: 1` |

- インデックス: `[project_id, user_id]` UNIQUE
- 最後の管理者を降格・削除させない保護（`keep_at_least_one_admin` / `prevent_removing_last_admin`）をモデルに実装済み（※ロール変更・除名・脱退のコントローラ・UI は未実装）。

### 3.5 Invitation

ロールを指定した招待リンク。状態はステータスのカラムを持たず、日時のカラムから判定する。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `inviter_id` | references | NOT NULL, FK → users | 招待した管理者 |
| `token` | string | NOT NULL, UNIQUE | `has_secure_token` で生成する |
| `role` | integer | NOT NULL, default 1 | 参加したときに付けるロール（`admin: 0`, `participant: 1`） |
| `invitee_username` | string | | 指定した場合、その X ユーザー名の人だけが使える（最大 15 文字） |
| `expires_at` | datetime | NOT NULL | 既定は作成から7日 [推測] |
| `accepted_at` | datetime | | 使用した日時 |
| `accepted_by_id` | references | FK → users | 使用した人 |
| `revoked_at` | datetime | | 取り消した日時 |

| 状態 | メソッド / 条件 |
| :--- | :--- |
| 有効 | `pending?`（`accepted_at` も `revoked_at` も NULL で、`expires_at` が未来。スコープ `Invitation.pending`） |
| 使用済み | `accepted?`（`accepted_at` が NULL でない） |
| 取消済み | `revoked?`（`revoked_at` が NULL でない） |
| 期限切れ | `expired?`（`expires_at <= Time.current`） |

- `accept!(user)` は `with_lock` 内で `pending?` と `invitee_username` を検証し、`Membership` を作成して `accepted_at` / `accepted_by` を記録する。
- 1つのリンクを複数人が使えるようにする場合は、`accepted_at` / `accepted_by_id` をやめて `max_uses` / `uses_count` を持たせる → Q5

### 3.6 SocialAccount → Q1

プロジェクトの投稿先として連携した SNS アカウント。初期は X だけを扱うが、ほかの SNS を足せるように `provider` を持たせる。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `provider` | integer | NOT NULL, default 0 | `x: 0` |
| `external_uid` | string | NOT NULL | SNS 側のユーザー ID |
| `username` | string | NOT NULL | 画面表示と投稿 URL の組み立てに使う |
| `name` | string | | |
| `avatar_url` | string | | |
| `access_token` | text | モデル必須 | `encrypts` で暗号化する |
| `refresh_token` | text | | `encrypts` で暗号化する。`offline.access` スコープで取得する |
| `token_expires_at` | datetime | | X のアクセストークンは約2時間で切れる |
| `connected_by_id` | references | FK → users | 連携を行った管理者（任意） |

- インデックス: `[provider, external_uid]` UNIQUE。同じ X アカウントを複数のプロジェクトから使う場合もこの1レコードを共有する。
- `fresh_access_token!` は `with_lock` 内で期限（5分前マージン）や `force_refresh` を確認し、必要ならリフレッシュトークンで更新する。

### 3.7 AlbumImage

プロジェクト単位の投稿用画像アルバム。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `title` | string | NOT NULL | 画像名（最大 100 文字） |
| `thumbnail_status` | string | NOT NULL, default `"pending"` | `"pending"` / `"ready"` / `"failed"` |
| `thumbnail_generation` | string | NOT NULL | 画像登録・差替ごとに採番する UUID（古いジョブの完了上書きを防止） |

- Active Storage: `has_one_attached :image`（PNG / JPEG / WEBP / GIF、最大 5 MB、マジックバイト検証、`thumb` バリアント `resize_to_limit: [160, 160]`）。
- 作成・画像差替後に `AlbumImageThumbnailJob` を `ai` キューへ登録し、作成・更新・削除・サムネイル完了を `[project, :album]` ストリームへ Turbo Streams で配信する。
- 投稿側と blob を共有するため、画像差替・削除時に使用中の blob が失われないよう、既存投稿の添付を保持する。

### 3.8 Post

下書きから投稿済みまでを1レコードで表す。要求仕様の「下書き文章」に当たる。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `author_id` | references | NOT NULL, FK → users | 作成者 |
| `assignee_id` | references | FK → users | 担当者（任意、プロジェクトメンバー。UI 未実装） |
| `publisher_id` | references | FK → users | 今すぐ投稿を押した人、または予約した人 |
| `title` | string | NOT NULL | 管理用タイトル（最大 100 文字、X には送信しない） |
| `body` | text | NOT NULL | 本文（現行実装は単純文字数で最大 280 文字 → Q3） |
| `status` | integer | NOT NULL, default 0 | `draft: 0`, `scheduled: 1`, `posting: 2`, `published: 3`, `failed: 4`, `expired: 5` |
| `requires_review` | boolean | NOT NULL, default false | レビュー付き予約か（true の場合、予約時刻に NG があれば `expired`） |
| `scheduled_at` | datetime | | `scheduled` のときは必須（未来日時のみ） |
| `posted_at` | datetime | | 投稿日時（X API が成功を返した時刻） |
| `external_post_id` | string | | X の投稿 ID |
| `external_post_url` | string | | `https://x.com/{username}/status/{id}` |
| `error_code` | string | | `unlinked` / `rate_limited` / `unauthorized` / `duplicate` / `forbidden` / `invalid` / `unknown` |
| `error_message` | text | | 画面に出すエラーの詳細 |
| `lock_version` | integer | NOT NULL, default 0 | 楽観的ロック用カラム（※編集フォームでの衝突検出 UI は未実装。`with_review_lock` の SQLite 書き込みロック取得に利用） |

- インデックス: `[project_id, status]`、`[status, scheduled_at]`
- Active Storage: `include PostImages` により `has_many_attached :images`（最大 4 枚、各 5 MB 以下、PNG / JPEG / WEBP / GIF、マジックバイト検証）。
- 主なコールバック・メソッド:
  - `broadcasts_refreshes_to ->(post) { [post.project, :posts] }`
  - `after_create` / `after_update`（タイトル・本文変更時）に `PostVersion` を自動記録し、更新時は全 `post_reviews` を削除する。
  - `before_validation`: `failed` 状態でタイトル・本文を変更すると `draft` に戻す。
  - `claim_for_publishing!(from: %w[draft scheduled failed])`: 条件付き UPDATE で `posting` へ移行し二重投稿を防止する。
  - `claim_due_for_publishing!(scheduled_at:)`: `with_review_lock` 相当の排他制御のもと、予約日時・レビュー NG 有無を判定し、NG ありなら `PostReviewExpiration` を作成して `expired` に更新、問題なければ `posting` へ移行する。

### 3.9 PostVersion

投稿の作成・編集時の版履歴。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `post_id` | references | NOT NULL, FK | |
| `editor_id` | references | NOT NULL, FK → users | 編集したユーザー |
| `version_number` | integer | NOT NULL | 1 から連番（`[post_id, version_number]` UNIQUE） |
| `editor_name` | string | NOT NULL | 編集時点の編集者名スナップショット |
| `title` | string | NOT NULL | 管理用タイトル |
| `body` | text | NOT NULL | 本文 |

### 3.10 Tag / PostTag

プロジェクト単位のタグと投稿との紐付け。

- `tags`: `project_id`（NOT NULL, FK）、`name`（NOT NULL、最大 30 文字、`[project_id, name]` UNIQUE）
- `post_tags`: `post_id`（NOT NULL, FK）、`tag_id`（NOT NULL, FK）、`[post_id, tag_id]` UNIQUE

### 3.11 PostReview / PostReviewExpiration

投稿に対するメンバーのレビュー判定と、レビュー NG による予約時間切れの履歴。

- `post_reviews`:
  - `post_id`（NOT NULL, FK）、`user_id`（NOT NULL, FK）、`decision`（integer NOT NULL: `ok: 0`, `ng: 1`）
  - インデックス: `[post_id, user_id]` UNIQUE（1 ユーザー 1 件）
  - 保存・削除時に `post.with_review_lock` で公開判定との競合を防止し、`posting` / `published` 後の変更を拒否する。
- `post_review_expirations`:
  - `post_id`（NOT NULL, FK）、`scheduled_at`（datetime NOT NULL）、`expired_at`（datetime NOT NULL）
  - 履歴として保持し、投稿詳細画面に表示する。

### 3.12 Proofreading

AI 校正の1回の依頼と結果。下書きのステータスとは独立している。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `post_id` | references | NOT NULL, FK | |
| `requester_id` | references | NOT NULL, FK → users | 依頼した人 |
| `mode` | integer | NOT NULL, default 1 | `typo: 0`, `readable: 1`, `shorten: 2`, `engaging: 3`, `custom: 4` |
| `instruction` | text | | `custom` のとき必須 |
| `source_body` | text | NOT NULL | 依頼した時点の本文 |
| `suggested_body` | text | | 校正後の本文 |
| `explanation` | text | | 修正した箇所と理由 |
| `status` | integer | NOT NULL, default 0 | `pending: 0`, `succeeded: 1`, `failed: 2` |
| `ai_model` | string | | 使った AI モデル名（現行モックでは `"mock"`） |
| `error_message` | text | | |
| `applied_at` | datetime | | 本文に反映した日時。NULL なら未反映 |

- `apply!` は `Proofreading#with_lock` と `post.with_review_lock` の中で `stale?`（依頼後に本文が変更されていないか）を検証し、変更されていれば `ActiveRecord::RecordInvalid` で拒否、未変更なら `post.update!(body: suggested_body)` と `applied_at` を記録する（本文変更により `PostVersion` 記録とレビュー解除も行われる）。

---

## 4. `Post` の状態遷移

```mermaid
stateDiagram-v2
    [*] --> draft : 作成（下書き）
    [*] --> scheduled : 作成（時間指定 / レビュー付き予約）
    draft --> scheduled : 予約 / 編集で予約指定
    scheduled --> scheduled : 予約日時を変更
    scheduled --> draft : 予約を取消 / 編集で下書きへ
    scheduled --> expired : レビュー付き予約の時刻に NG あり（履歴記録）
    expired --> draft : 編集して下書き保存
    expired --> scheduled : 編集して再予約 / 詳細から予約
    draft --> posting : 今すぐ投稿
    scheduled --> posting : 予約時刻になる（NGなし） / 今すぐ投稿
    posting --> published : 投稿成功（posted_at を記録）
    posting --> failed : 投稿失敗
    failed --> posting : 再投稿
    failed --> scheduled : 予約し直す
    failed --> draft : タイトル・本文を編集する
    published --> [*]
```

| ステータス | 編集 | 削除（画面表示 / コントローラ） | 投稿・予約操作 |
| :--- | :---: | :---: | :---: |
| `draft` | ○ | ○ / ○ | 今すぐ投稿・予約可 |
| `scheduled` | ○（予約時刻の内容が投稿される） | ○ / ○ | 今すぐ投稿・予約変更/取消可 |
| `expired` | ○（保存方法を再選択可） | ○ / ○ | 予約可（※今すぐ投稿は画面にボタンが出るが `PUBLISHABLE_STATUSES` 外のため失敗 → Q12） |
| `posting` | × | 非表示 / 制限なし（※要整理） | × |
| `published` | × | 非表示 / 制限なし（※要整理 → Q8） | × |
| `failed` | ○（編集すると `draft` に戻る） | ○ / ○ | 今すぐ投稿・再予約可 |

- AI 校正中かどうかは `Proofreading` の `pending` で表し、下書きのステータスは変えない。
- 承認フロー（Q4）を入れる場合は、`draft` と `scheduled` の間に `awaiting_approval` を追加する。

---

## 5. スキーマとマイグレーションについて

モデルおよびマイグレーションは実装済みであり、正確なテーブル・カラム・インデックス定義は `db/schema.rb` および `db/migrate/` を正とする。
認証周りは `bin/rails generate authentication` をそのまま使わず、X OAuth 2.0 向けに `Session` / `Current` / `Authentication` concern / `SessionsController` を実装している。
