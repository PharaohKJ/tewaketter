# エンティティ一覧・モデル設計

Rails（8.1 / SQLite）の ActiveRecord モデルにそのまま落とせる粒度で、エンティティを定義する。
`[推測]` と `→ Qn` の意味は [use_cases.md](./use_cases.md) と同じ。

---

## 1. エンティティ一覧

| モデル | テーブル | 役割 | 主な関連 |
| :--- | :--- | :--- | :--- |
| `User` | `users` | X アカウントでログインする利用者 | `Membership`, `Session` |
| `Session` | `sessions` | ログインセッション（Rails 8 の認証ジェネレータと同じ形） | `User` |
| `Project` | `projects` | 投稿を手分けする単位 | `Membership`, `Invitation`, `Post`, `SocialAccount` |
| `Membership` | `memberships` | ユーザーとプロジェクトを結び、ロール（管理者 / 参加者）を持つ | `User`, `Project` |
| `Invitation` | `invitations` | ロールを指定した招待リンク | `Project`, `User` |
| `SocialAccount` | `social_accounts` | 投稿先の SNS アカウントと OAuth トークン → Q1 | `Project` |
| `Post` | `posts` | 下書きから投稿済みまでを1レコードで表す投稿本体 | `Project`, `User`, `Proofreading` |
| `Proofreading` | `proofreadings` | 下書きに対する AI 校正の依頼と結果 | `Post`, `User` |

添付ファイル（画像・動画）は Active Storage（`has_many_attached :media`）で持つため、独自のテーブルは作らない。初期の範囲に入れるか → Q3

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
    USERS ||--o{ SOCIAL_ACCOUNTS : "connects"

    PROJECTS ||--o{ POSTS : "has"
    USERS ||--o{ POSTS : "authors / is assigned / publishes"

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
        text description "説明"
        integer creator_id FK "作成者"
        integer social_account_id FK "投稿先（未連携ならNULL）"
        datetime archived_at "アーカイブ日時"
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

    POSTS {
        integer id PK
        integer project_id FK
        integer author_id FK "作成者"
        integer assignee_id FK "担当者（任意）"
        integer publisher_id FK "投稿/予約した人"
        text body "本文"
        integer status "draft / scheduled / posting / published / failed"
        datetime scheduled_at "予約日時"
        datetime posted_at "投稿日時"
        string external_post_id "SNS側の投稿ID"
        string external_post_url "SNS側の投稿URL"
        string error_code "失敗の種類"
        text error_message "失敗の詳細"
        integer lock_version "楽観的ロック"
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

全テーブルに `created_at` / `updated_at` を持つ（図では省略）。SQLite のため、主キー・外部キーの型は `integer` と書いている。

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
  has_many :created_projects, class_name: "Project", foreign_key: :creator_id, inverse_of: :creator
  has_many :authored_posts, class_name: "Post", foreign_key: :author_id, inverse_of: :author
  has_many :assigned_posts, class_name: "Post", foreign_key: :assignee_id, inverse_of: :assignee

  normalizes :username, with: ->(u) { u.strip.delete_prefix("@").downcase }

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
| `name` | string | NOT NULL | 100文字以内 |
| `description` | text | | |
| `creator_id` | references | NOT NULL, FK → users | 作成者（記録用。権限は `Membership` で判定する） |
| `social_account_id` | references | FK → social_accounts | 投稿先。未連携なら NULL |
| `archived_at` | datetime | | NULL でなければアーカイブ中 |

```ruby
class Project < ApplicationRecord
  belongs_to :creator, class_name: "User"
  belongs_to :social_account, optional: true

  has_many :memberships, dependent: :destroy
  has_many :members, through: :memberships, source: :user
  has_many :invitations, dependent: :destroy
  has_many :posts, dependent: :destroy

  validates :name, presence: true, length: { maximum: 100 }

  scope :active, -> { where(archived_at: nil) }

  after_create :add_creator_as_admin

  def archived? = archived_at.present?
  def admin?(user) = memberships.admin.exists?(user:)
  def member?(user) = memberships.exists?(user:)

  private
    def add_creator_as_admin
      memberships.create!(user: creator, role: :admin)
    end
end
```

### 3.4 Membership

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `user_id` | references | NOT NULL, FK | |
| `role` | integer | NOT NULL, default 1 | `admin: 0`, `participant: 1` |

- インデックス: `[project_id, user_id]` UNIQUE

```ruby
class Membership < ApplicationRecord
  belongs_to :project
  belongs_to :user

  enum :role, { admin: 0, participant: 1 }, default: :participant, validate: true

  validates :user_id, uniqueness: { scope: :project_id }
  validate :keep_at_least_one_admin, on: :update
  before_destroy :prevent_removing_last_admin

  # 最後の管理者を降格・除名・脱退させない（実装の詳細は省略）
end
```

### 3.5 Invitation

ロールを指定した招待リンク。状態はステータスのカラムを持たず、日時のカラムから判定する。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `inviter_id` | references | NOT NULL, FK → users | 招待した管理者 |
| `token` | string | NOT NULL, UNIQUE | `has_secure_token` で生成する |
| `role` | integer | NOT NULL, default 1 | 参加したときに付けるロール |
| `invitee_username` | string | | 指定した場合、その X ユーザー名の人だけが使える |
| `expires_at` | datetime | NOT NULL | 既定は作成から7日 [推測] |
| `accepted_at` | datetime | | 使用した日時 |
| `accepted_by_id` | references | FK → users | 使用した人 |
| `revoked_at` | datetime | | 取り消した日時 |

| 状態 | 条件 |
| :--- | :--- |
| 有効 | `accepted_at` も `revoked_at` も NULL で、`expires_at` が未来 |
| 使用済み | `accepted_at` が NULL でない |
| 取消済み | `revoked_at` が NULL でない |
| 期限切れ | 上のどれでもなく、`expires_at` が過去 |

```ruby
class Invitation < ApplicationRecord
  belongs_to :project
  belongs_to :inviter, class_name: "User"
  belongs_to :accepted_by, class_name: "User", optional: true

  has_secure_token :token
  enum :role, { admin: 0, participant: 1 }, default: :participant, prefix: true, validate: true
  normalizes :invitee_username, with: ->(u) { u.strip.delete_prefix("@").downcase }

  scope :usable, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }

  def acceptable_by?(user)
    usable? && (invitee_username.blank? || invitee_username == user.username)
  end

  # accept!(user): トランザクション内で Membership を作り、accepted_at / accepted_by を記録する
end
```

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
| `access_token` | text | NOT NULL | `encrypts` で暗号化する |
| `refresh_token` | text | | `encrypts` で暗号化する。`offline.access` スコープで取得する |
| `token_expires_at` | datetime | | X のアクセストークンは約2時間で切れる |
| `connected_by_id` | references | NOT NULL, FK → users | 連携を行った管理者 |

- インデックス: `[provider, external_uid]` UNIQUE。同じ X アカウントを複数のプロジェクトから使う場合もこの1レコードを共有する。X のリフレッシュトークンは使うたびに新しいものに替わるため、アカウントごとにトークンを1か所で管理しないと、ほかのレコードのトークンが使えなくなる。

```ruby
class SocialAccount < ApplicationRecord
  belongs_to :connected_by, class_name: "User"
  has_many :projects, dependent: :nullify

  enum :provider, { x: 0 }, validate: true
  encrypts :access_token, :refresh_token

  validates :external_uid, presence: true, uniqueness: { scope: :provider }
  validates :username, :access_token, presence: true

  # fresh_access_token!: with_lock の中で期限を確認し、必要ならトークンを更新する
  #（同時に更新すると、片方のリフレッシュトークンが無効になるため）
end
```

### 3.7 Post

下書きから投稿済みまでを1レコードで表す。要求仕様の「下書き文章」に当たる。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `project_id` | references | NOT NULL, FK | |
| `author_id` | references | NOT NULL, FK → users | 作成者 |
| `assignee_id` | references | FK → users | 担当者（任意）。プロジェクトのメンバーであること |
| `publisher_id` | references | FK → users | 今すぐ投稿を押した人、または予約した人 |
| `body` | text | NOT NULL | 本文 |
| `status` | integer | NOT NULL, default 0 | 下の Enum を参照 |
| `scheduled_at` | datetime | | `scheduled` のときは必須 |
| `posted_at` | datetime | | 投稿日時（X API が成功を返した時刻） |
| `external_post_id` | string | | X の投稿 ID |
| `external_post_url` | string | | `https://x.com/{username}/status/{id}` |
| `error_code` | string | | `rate_limited` / `unauthorized` / `duplicate` / `forbidden` / `invalid` / `expired`（予約時刻から遅れすぎ → Q7）/ `unknown` |
| `error_message` | text | | 画面に出すエラーの詳細 |
| `lock_version` | integer | NOT NULL, default 0 | 楽観的ロック |

- インデックス: `[project_id, status]`、`[status, scheduled_at]`（予約時刻が過ぎた投稿を探すため）

```ruby
class Post < ApplicationRecord
  belongs_to :project
  belongs_to :author, class_name: "User"
  belongs_to :assignee, class_name: "User", optional: true
  belongs_to :publisher, class_name: "User", optional: true
  has_many :proofreadings, dependent: :destroy
  has_many_attached :media # → Q3

  enum :status, {
    draft: 0,      # 下書き
    scheduled: 1,  # 予約中
    posting: 2,    # 投稿処理中（ジョブ実行中）
    published: 3,  # 投稿済み
    failed: 4      # 投稿失敗
  }, default: :draft, validate: true

  PUBLISHABLE_STATUSES = %w[draft scheduled failed].freeze

  validates :body, presence: true
  validate :body_within_length_limit      # X の文字数の数え方で280以内 → Q3
  validates :scheduled_at, presence: true, if: :scheduled?
  validate :scheduled_at_in_future, if: -> { scheduled? && will_save_change_to_scheduled_at? }
  validate :assignee_is_member
  validate :frozen_after_publishing, on: :update  # posting / published の本文は変更できない

  broadcasts_refreshes_to ->(post) { [post.project, :posts] } # 詳しくは system_architecture.md

  # 二重投稿を防ぐため、条件付きの UPDATE で posting への移行を1回だけ成功させる
  def claim_for_publishing!(from: PUBLISHABLE_STATUSES)
    self.class.where(id:, status: from).update_all(status: :posting, updated_at: Time.current) == 1
  end
end
```

### 3.8 Proofreading

AI 校正の1回の依頼と結果。下書きのステータスとは独立している。

| カラム | 型 | 制約 | 説明 |
| :--- | :--- | :--- | :--- |
| `post_id` | references | NOT NULL, FK | |
| `requester_id` | references | NOT NULL, FK → users | 依頼した人 |
| `mode` | integer | NOT NULL, default 1 | 下の Enum を参照 |
| `instruction` | text | | `custom` のとき必須 |
| `source_body` | text | NOT NULL | 依頼した時点の本文 |
| `suggested_body` | text | | 校正後の本文 |
| `explanation` | text | | 修正した箇所と理由 |
| `status` | integer | NOT NULL, default 0 | `pending: 0`, `succeeded: 1`, `failed: 2` |
| `ai_model` | string | | 使った AI モデル名（あとで品質を比べるため） |
| `error_message` | text | | |
| `applied_at` | datetime | | 本文に反映した日時。NULL なら未反映 |

```ruby
class Proofreading < ApplicationRecord
  belongs_to :post
  belongs_to :requester, class_name: "User"

  enum :mode, {
    typo: 0,       # 誤字脱字・文法
    readable: 1,   # 読みやすく整える
    shorten: 2,    # 文字数を減らす
    engaging: 3,   # 反応を得やすい表現にする
    custom: 4      # 自由に指示する
  }, default: :readable, prefix: true, validate: true

  enum :status, { pending: 0, succeeded: 1, failed: 2 }, default: :pending, validate: true

  validates :source_body, presence: true
  validates :instruction, presence: true, if: :mode_custom?

  def stale? = post.body != source_body  # 依頼後に本文が変わったか

  # apply!: post.update!(body: suggested_body) と applied_at の記録を同じトランザクションで行う
end
```

---

## 4. `Post` の状態遷移

```mermaid
stateDiagram-v2
    [*] --> draft : 作成
    draft --> scheduled : 予約
    scheduled --> scheduled : 予約日時を変更
    scheduled --> draft : 予約を取消
    draft --> posting : 今すぐ投稿
    scheduled --> posting : 予約時刻になる / 今すぐ投稿
    posting --> published : 投稿成功（posted_at を記録）
    posting --> failed : 投稿失敗
    failed --> posting : 再投稿
    failed --> scheduled : 予約し直す
    failed --> draft : 編集する
    published --> [*]
```

| ステータス | 本文の編集 | 削除 | 投稿操作 |
| :--- | :---: | :---: | :---: |
| `draft` | ○ | ○ | ○ |
| `scheduled` | ○（予約時刻の時点の本文が投稿される） | ○（予約も取り消される） | ○ |
| `posting` | × | × | × |
| `published` | × | ○（記録だけ消える → Q8） | × |
| `failed` | ○（編集すると `draft` に戻る） | ○ | ○ |

- AI 校正中かどうかは `Proofreading` の `pending` で表し、下書きのステータスは変えない。
- 承認フロー（Q4）を入れる場合は、`draft` と `scheduled` の間に `awaiting_approval` を追加する。

---

## 5. モデル生成コマンド案

`references` で `class_name` が違う関連（`creator` など）は、ジェネレータが存在しないテーブル（`creators` など）への外部キーを作ってしまう。生成した後、マイグレーションを `foreign_key: { to_table: :users }` に直す。

`bin/rails generate authentication` は、パスワード認証用の `users` テーブル（`email_address` / `password_digest`）も作ってしまう。そのため、このジェネレータは実行せず、作られるコード（`Current`、`Authentication` concern、`SessionsController`）を参考にして手で書く。

```sh
bin/rails g model User x_uid:string:uniq username:string name:string avatar_url:string
bin/rails g model Session user:references ip_address:string user_agent:string
bin/rails g model SocialAccount provider:integer external_uid:string username:string name:string avatar_url:string \
  access_token:text refresh_token:text token_expires_at:datetime connected_by:references
bin/rails g model Project name:string description:text creator:references social_account:references archived_at:datetime
bin/rails g model Membership project:references user:references role:integer
bin/rails g model Invitation project:references inviter:references token:string:uniq role:integer \
  invitee_username:string expires_at:datetime accepted_at:datetime accepted_by:references revoked_at:datetime
bin/rails g model Post project:references author:references assignee:references publisher:references \
  body:text status:integer scheduled_at:datetime posted_at:datetime external_post_id:string external_post_url:string \
  error_code:string error_message:text lock_version:integer
bin/rails g model Proofreading post:references requester:references mode:integer instruction:text \
  source_body:text suggested_body:text explanation:text status:integer ai_model:string error_message:text applied_at:datetime
```

生成した後に直す点:
- `null: false` と `default`（`status` / `role` / `mode` / `provider` / `lock_version`）を足す。
- 任意の関連（`projects.social_account_id`、`posts.assignee_id`、`posts.publisher_id`、`invitations.accepted_by_id`）は `null: true` にする。
- 次の複合インデックスを足す。
  - `memberships [project_id, user_id]` UNIQUE
  - `social_accounts [provider, external_uid]` UNIQUE
  - `posts [project_id, status]`
  - `posts [status, scheduled_at]`
