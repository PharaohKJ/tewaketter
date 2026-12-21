# tewaketter

チームで X 投稿の下書きを共有し、画像アルバム管理・レビュー付き予約投稿・AI 校正を行う Rails アプリです。

## 開発環境

- Ruby: `Gemfile` と `Dockerfile` の指定に従います。
- 言語: UI は日本語（既定）と英語の切り替えに対応しています。
- タイムゾーン: アプリケーション全体で JST（`config.time_zone = "Tokyo"`、`Dockerfile` は `TZ="Asia/Tokyo"`）を使用します。データベースには Rails 標準の UTC で保存し、入出力・画面表示時に JST へ自動変換します。
- データベース: 開発・テスト・本番とも SQLite。
- ジョブとリアルタイム配信: Solid Queue / Solid Cable（SQLite）。Redis は使用しません。
- 画像処理: Active Storage（`vips`、未導入時は `mini_magick`）を使用します。不要ファイルの削除（purge）は `ai` キューで実行します。

```sh
bin/setup
bin/rails db:prepare
bin/dev
```

X ログインには Client ID、Client Secret、コールバック URL（`X_OAUTH_CALLBACK_URL`）の設定が必要です。[X API の登録・設定ガイド](docs/x_api_setup.md)に従って設定してください。

- 開発環境（`development`）では `X_OAUTH_CALLBACK_URL` が未設定の場合、既定値 `http://127.0.0.1:3000/auth/twitter2/callback` を採用します。開発時は `http://127.0.0.1:3000` を開いてください。
- **本番環境（`production`）の動作要件**: 既定値は使用されません。環境変数 `X_OAUTH_CALLBACK_URL` に実際の公開ホスト名を含む HTTPS のコールバック URL（例: `https://example.com/auth/twitter2/callback`）を正しく設定し、X API（X Developer Console）に登録した Callback URL と完全に一致させる必要があります。

開発・テスト環境では X ユーザー名を入力するモックログインも使えます。モックは X で本人確認しません。本番では `X_LOGIN_MOCK_ENABLED=true` を明示しない限り無効です。有効にすると誰でも任意のモックユーザーとしてログインできるため、本番運用では有効にしないでください。

プロジェクトの管理者が投稿先の X アカウントを 1 つ連携（OAuth 2.0 / `tweet.read tweet.write users.read offline.access media.write`）すると、そのプロジェクトのメンバー全員が同じ投稿先アカウントから即時投稿・予約投稿（`POST /2/tweets`、画像添付時は `POST /2/media/upload`）を実行できます。投稿用の画像はプロジェクトごとの画像アルバムへ登録し、投稿作成・編集画面から最大 4 枚（各 5 MB 以下）選択できます。トークンは Active Record Encryption で暗号化して保存され、期限切れ前後や 401 発生時にリフレッシュトークンで自動更新されます。

テスト環境（`RAILS_ENV=test`）では、X API クライアントとして自動的にモック（`XApi::MockClient`）が採用されるため、実際の X API 設定や外部通信なしでユニットテスト・統合テストを実行できます。開発環境で外部通信を避けて試したい場合は `X_API_MOCK_ENABLED=true` を指定します（本番では常に無効です）。AI 校正は外部 API を呼び出さない決定的なモックです。

`bin/dev` は Web、CSS watcher、Solid Queue ワーカー（`posting` / `ai` キュー）を起動します。予約投稿の取りこぼし回収は毎分の定期ジョブが行い、アルバム画像のサムネイル生成と AI 校正は `ai` キューで実行されます。

## テスト

画像のテストを実行するには、`libvips` と ImageMagick をインストールしてください。テスト用画像の生成と寸法の確認には ImageMagick を使います。

```sh
bin/rails test
bin/rails test:system
```

ユースケースとモデル設計は `docs/` に記載しています。
