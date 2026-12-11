# X API の登録・設定ガイド

最終確認日: 2026年12月5日（X の公開資料を確認。Developer Console のログイン後の画面操作は未確認）

この文書は、tewaketter の運用者が X ログインと投稿機能を実現するために、X の開発者登録、契約、アプリ設定を行う手順です。[ユースケース](./use_cases.md)の UC-01、UC-14、UC-51〜55 を対象にしています。

## まず確認すること

1. X ログイン、プロジェクトへの投稿先アカウント連携、および X API（`POST /2/tweets`、画像添付時は `POST /2/media/upload`）による即時投稿・予約投稿を実装済みです。
2. 従量課金の利用条件と料金を確認してからクレジットを購入します。利用形態や規模によっては Enterprise が必要です。
3. OAuth 2.0 の Client ID と Client Secret を取得し、Client Secret は安全な場所に保管します。
4. 投稿先アカウントの認可と予約投稿への明示的な同意を得てから、自動投稿を運用します。

初回は「開発者登録」から「取得する値と権限」までを順に確認してください。「動作確認」以降は必要に応じて参照してください。

## 現在の実装と必要な作業

現在の X ログインは OAuth 2.0 と PKCE を使い、ユーザー ID、ユーザー名、表示名、アイコンを取得します。ログイン用トークンは保存しません。開発・テスト環境には本人確認を行わないモックログインもあります。

投稿先アカウント連携では、プロジェクトの管理者が OAuth 2.0（`tweet.read tweet.write users.read offline.access media.write`）で認可した 1 つの X アカウントをプロジェクトへ紐付け、アクセストークンとリフレッシュトークンを暗号化して保存します。メンバー全員がそのアカウントから即時投稿・予約投稿（`POST /2/tweets`、画像付き投稿はアルバムから最大 4 枚を選択して `POST /2/media/upload` 経由で添付）を実行できます。テスト環境（`RAILS_ENV=test`）では X API クライアントにモック（`XApi::MockClient`）が自動採用されます。AI 校正はモックです。詳細は[開発環境の説明](../README.md)を参照してください。

## 開発者登録

作業するのは tewaketter の運用者です。投稿先アカウントや各メンバーが使うログイン用アカウントとは別でも構いません。

1. 運用に使う X アカウントで [X Developer Console](https://console.x.com/) にサインインします。
2. 開発者向けの契約を読み、同意して開発者アカウントの登録を進めます。
3. 利用目的の入力を求められたら、チームで下書きを共有し、許可された X アカウントから即時投稿・予約投稿を行う用途を実態に合わせて説明します。
4. 登録の完了や必要な承認を確認します。追加情報を求められた場合は X の案内に従います。

登録手順の出典は [Developer Console の案内](https://docs.x.com/fundamentals/developer-portal)です。

## 契約と料金

初期の候補は X API の Pay-Per-Use（従量課金）です。[Developer Policy](https://docs.x.com/developer-terms/policy) は、従量課金を試作や利用者が限定されたアプリなどの用途に位置付けています。想定する利用者数や提供形態が適用範囲内か確認し、範囲を超える場合は [Enterprise](https://docs.x.com/enterprise-api/getting-started/pricing) を X に相談してください。利用者数の具体的な閾値は公式資料で確認できていません。

1. [X API 料金表](https://docs.x.com/x-api/getting-started/pricing)と Developer Console の料金・利用条件を確認します。
2. ログイン時のユーザー情報取得、投稿作成、URL を含む投稿を想定し、必要な費用を見積もります。各操作の実際の課金区分や税・手数料は購入前に確認します。
3. 従量課金を利用する場合は、コンソールで必要なクレジットを購入します。購入には認証済み電話番号が必要です。
4. コンソールで支出上限と自動チャージの設定を確認し、運用に合う設定にします。

従量課金はクレジットを前払いし、利用分を消費する方式で、固定月額料金や最低利用額はありません。公開料金表では、ユーザー読み取りは返却ユーザー1件につき $0.010、通常の投稿作成は1リクエストにつき $0.015、URL を含む投稿作成は1リクエストにつき $0.200 です。単価は変更される可能性があるため、購入前に最新の料金表とコンソールを確認してください。`GET /2/users/me` とトークン発行・更新の個別の課金区分、URL 付き投稿の料金と通常料金の重複は確認できていません。

支出上限に達すると、その請求期間の API リクエストがブロックされるため、予約投稿にも影響します。残高がわずかにマイナスになる可能性もあります。購入したクレジットは原則として返金・譲渡できません。条件は [Pay-Per-Use 契約](https://docs.x.com/developer-terms/ppu-agreement)を確認してください。

## X アプリの作成

X アプリは tewaketter 用の認証情報と権限を管理する登録単位です。

1. Developer Console で **New App** または **Create App** を選びます。
2. アプリ名、説明、利用目的を入力します。画面に必要な項目が表示された場合は実際の運用内容を記入します。
3. アプリの設定で OAuth 2.0 を有効にし、アプリ種別に **Web App** を選びます。Rails サーバーで Client Secret を保管する構成に対応します。
4. **Callback URL / Redirect URI** に、ログイン用のコールバック URL を登録します。ローカル開発では `http://127.0.0.1:3000/auth/twitter2/callback` です。本番では実際の公開 URL に `/auth/twitter2/callback` を付けた HTTPS URL を登録します。
5. 登録後、**Keys and tokens** の OAuth 2.0 **Client ID** と **Client Secret** を安全な保管先に控えます。Secret は生成時に控え、紛失・漏えい時は再生成します。

X API を使うには、利用する App が Project に紐付いていることと、必要な API アクセス資格が有効であることを確認してください。[X の Project と App の説明](https://docs.x.com/tutorials/explore-a-users-posts)を参照してください。

コールバック URL はプロトコル、ポート、パスを含め、アプリの `X_OAUTH_CALLBACK_URL` と完全に一致させます。本番では HTTPS を使います。ローカル開発では `http://127.0.0.1` を使い、`localhost` は使いません。アプリにもコールバック URL と同じホストでアクセスしてください。ポートを変更した場合は登録 URL と環境変数も変更します。

新規アプリは OAuth 2.0 を使用します。OAuth 1.0a の API Key / Secret や Access Token / Secret は、この設計の OAuth 2.0 認証情報とは別です。新規アプリでは OAuth 1.0a が無効で、既存アプリでも 2027年1月31日に廃止予定です。[X アプリの設定](https://docs.x.com/fundamentals/developer-apps)を参照してください。

## 取得する値と権限

| 値 | 取得場所・用途 | 扱い |
| :--- | :--- | :--- |
| OAuth 2.0 Client ID | Developer Console のアプリの **Keys and tokens** | Rails credentials の `x.client_id` または環境変数 `X_CLIENT_ID` に設定する |
| OAuth 2.0 Client Secret | 同じ画面。Web App がトークンを取得するときに使う | Rails credentials の `x.client_secret` または環境変数 `X_CLIENT_SECRET` に設定する |
| コールバック URL | アプリ設定に登録する URL | 環境変数 `X_OAUTH_CALLBACK_URL` に登録値と同じ URL を設定する（`development` で未設定時は `http://127.0.0.1:3000/auth/twitter2/callback` を既定値として使用） |
| 投稿先のアクセストークン | プロジェクト画面の「投稿先の X アカウントを連携」で認可後に取得 | Active Record Encryption で暗号化して `SocialAccount` に保存する |
| 投稿先のリフレッシュトークン | 同じ認可フローで `offline.access` により取得 | 暗号化して保存し、期限切れ前後や 401 時に自動更新する |

Client Secret やトークンをリポジトリ、画面、ログ、問い合わせ文に貼り付けないでください。環境変数はアプリの起動前に設定します。設定を変更した後はアプリを再起動してください。3つの値がそろわない場合、X ログインボタンは表示されません。Client ID と Client Secret は、それぞれ空でない環境変数が credentials より優先されます。

Rails credentials に保存する場合は、`bin/rails credentials:edit` で開いた YAML に次を追加します。値はエディターで入力してください。

```yaml
x:
  client_id: '取得した Client ID'
  client_secret: '取得した Client Secret'
```

復号鍵の `config/master.key` は安全に保管し、リポジトリに追加しないでください。本番の環境変数はデプロイ先の秘密情報管理機能で設定してください。

ローカル開発では認証情報を保存してから起動します。`development` 環境で `X_OAUTH_CALLBACK_URL` が未設定の場合は、既定値 `http://127.0.0.1:3000/auth/twitter2/callback` が使われます。ポートなどを変更する場合だけ環境変数で上書きしてください。

```sh
bin/dev
```

OAuth 2.0 の権限は、コンソールの OAuth 1.0a 用の **Read and write** ではなく、アプリが認可リクエストで指定するスコープで管理します。ログインでは本人確認のため `tweet.read users.read` を要求し、投稿用の権限やリフレッシュトークンは要求しません。プロジェクトの投稿先アカウント連携では、同じコールバック URL を使いつつ `tweet.read tweet.write users.read offline.access media.write` を要求します。権限の対応は [X API の認証方式一覧](https://docs.x.com/fundamentals/authentication/guides/v2-authentication-mapping)と [OAuth 2.0 のスコープ](https://docs.x.com/fundamentals/authentication/oauth-2-0/authorization-code)を参照してください。

Active Record Encryption の鍵（`active_record_encryption`）が credentials や環境変数に未設定の場合は、`secret_key_base` から自動派生した鍵を使用します。本番で鍵を分離管理したい場合は `bin/rails db:encryption:init` で生成した鍵を credentials または環境変数に設定してください。

## 動作確認

設定後、各メンバーが X アカウントでログインし、認可後に正しいユーザーとして表示されることを確認します。開発環境では、実際の X アカウントでのログインとユーザー情報の取得を確認しました。

投稿先連携と投稿機能は、次の手順で確認します。実際の X API への投稿は課金対象になるため、テスト投稿前に内容と投稿先を確認してください。

1. プロジェクトの管理者が、投稿先として使う X アカウントで連携を許可します。連携したアカウント名を確認します。
2. 投稿先アカウントの所有者に予約投稿の内容と停止方法を説明し、明示的な同意を得ます。OAuth の認可だけでは自動投稿への同意として十分ではありません。
3. 内容と投稿先を確認したテスト投稿を1件実行し、X 上の投稿とアプリの結果が一致することを確認します。
4. 予約投稿を設定し、指定時刻に X 上で公開されたことを確認します。アクセストークンの更新と連携解除後の失敗も検証します。
5. Developer Console で利用量・残高・支出上限を確認します。

予約投稿は tewaketter 側のジョブが指定時刻に X API の `POST /2/tweets` を呼ぶ設計です。X のアクセストークンは通常2時間で期限が切れるため、`offline.access` によるリフレッシュトークンを使います。自動投稿の同意や停止要求の扱いは [X の自動化ルール](https://help.x.com/en/rules-and-policies/x-automation)を確認してください。

## 困ったとき

| 症状 | 確認すること |
| :--- | :--- |
| コールバック URL が拒否される | Developer Console の登録 URL と、認可リクエストの URL が完全に一致しているか確認します。 |
| `client-not-enrolled` が表示される | App が Project に紐付いているか、API アクセス資格が有効か確認します。X の [MCP のトラブルシューティング](https://docs.x.com/tools/mcp)には、同じエラーについて Pay-per-use と Production の設定確認も案内されています。 |
| 投稿が権限エラーになる | 投稿先アカウントの認可、投稿に必要なスコープ、アプリの利用資格を確認します。設定を変更した場合は再認可が必要になることがあります。 |
| 予約投稿が実行できない | トークンの期限・更新、連携状態、ワーカーの稼働、残高・支出上限、X のレート制限を確認します。 |
| タイムアウトで投稿結果が不明 | 二重投稿を避けるため、再投稿する前に X 上で投稿の有無を確認します。 |
| 契約や料金の適用範囲が分からない | Developer Console と公式料金表を確認し、想定する利用形態を添えて [X Developer Support](https://developer.x.com/en/support) に問い合わせます。 |

## 用語

| 用語 | 意味 |
| :--- | :--- |
| OAuth 2.0 | X アカウントの所有者が、アプリに権限を許可するための認可方式 |
| スコープ | アプリが利用者に要求する権限の範囲 |
| コールバック URL | X の認可後に利用者を戻す tewaketter の URL |
| アクセストークン | 認可された利用者に代わって API を呼ぶための値 |
| リフレッシュトークン | 期限切れなどのときに新しいアクセストークンを取得するための値 |

## 画像アップロードと認可

投稿連携では `tweet.read tweet.write users.read offline.access media.write` を要求します。`media.write` 追加前に連携したアカウントのトークンには新しい権限が付かないため、画像を投稿する前に X アカウントを再連携し、権限を許可してください。ログイン専用の権限は変更していません。

呼び出し側は、対象アカウントの OAuth 2.0 ユーザーアクセストークンと画像のバイト列を使います。

```ruby
client = XApi.client
media_id = client.upload_image(access_token: access_token, media: image_bytes)
result = client.create_post(access_token: access_token, text: text, media_ids: [media_id])
```

`upload_image` は画像 1 件を送信し、文字列のメディア ID を返します。複数画像は各々アップロードし、同じアカウントのトークンを使って、投稿時に ID を最大 4 件、表示順に指定します。ID には有効期限があるため、アップロード後すぐに投稿してください。`media_ids` の省略または空配列はテキストのみの投稿です。アプリでは、プロジェクトの投稿用画像アルバムに JPG、PNG、WEBP、GIF（1 枚あたり 5 MB 以下）を登録し、投稿作成・編集画面から最大 4 枚を選択します。動画やアニメーション GIF 向けのアップロードには対応していません。クライアントを直接使う場合は内容やサイズを検証せず、X API のエラーを返します。

認証エラーは `XApi::UnauthorizedError`、権限拒否は `XApi::ForbiddenError`、リクエスト不正は `XApi::InvalidRequestError`、レート制限は `XApi::RateLimitError`、通信障害や不正な応答は `XApi::ServerError` です。アップロード応答の画像処理が未完了または失敗の場合も `XApi::ServerError` とし、状態の再確認は行いません。

仕様: [画像アップロード](https://docs.x.com/x-api/media/upload-media)、[投稿作成](https://docs.x.com/x-api/posts/create-post)、[OAuth 2.0 スコープ](https://docs.x.com/fundamentals/authentication/oauth-2-0/authorization-code)。
