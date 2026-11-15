# tewaketter

チームで X 投稿の下書きを共有し、AI 校正や予約投稿を行う Rails アプリです。

## 開発環境

- Ruby: `Gemfile` と `Dockerfile` の指定に従います。
- データベース: 開発・テスト・本番とも SQLite。
- ジョブとリアルタイム配信: Solid Queue / Solid Cable（SQLite）。Redis は使用しません。

```sh
bin/setup
bin/rails db:prepare
bin/dev
```

ブラウザーで `http://localhost:3000` を開き、X ユーザー名でモックログインします。開発用ログインは X OAuth を呼ばず、ユーザー名からテスト用アカウントを作成します。本番では `X_LOGIN_MOCK_ENABLED=true` を明示しない限り無効です。

「Xで投稿を作成」は本文を含む X の投稿作成画面を開き、アプリにはモック公開日時を記録します。X API への投稿成功は確認しません。予約投稿も、指定時刻にジョブがモックとして公開済み状態を記録するだけで、実際の X 投稿は行いません。AI 校正も外部 API を呼び出さない決定的なモックです。

`bin/dev` は Web、CSS watcher、Solid Queue ワーカーを起動します。予約投稿の取りこぼし回収は毎分の定期ジョブが行います。

## テスト

```sh
bin/rails test
```

ユースケースとモデル設計は `docs/` に記載しています。
