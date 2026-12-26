# ローカル TestFlight 配信ツール

GitHub Actions の `macos-26` ホステッドランナーが混雑して失敗する場合などに、ローカル Mac から 1 コマンドで iOS / native macOS の両方を Archive・Upload・内部 TestFlight グループ（`Native macOS Internal`）反映まで行うためのツールです。

既存の `.github/app_store_connect_client.rb`、`.github/testflight_build_publisher.rb`、`.github/ExportOptions-TestFlight.plist` をそのまま再利用します。

## 事前準備（認証情報の配置）

秘密鍵（`.p8`）や設定ファイルはリポジトリ内には置かず、ホームディレクトリ配下に安全な権限で配置してください。

1. App Store Connect API キー（`.p8`）を配置:
   ```sh
   mkdir -p ~/.appstoreconnect/private_keys
   chmod 700 ~/.appstoreconnect/private_keys
   mv ~/Downloads/AuthKey_<KEY_ID>.p8 ~/.appstoreconnect/private_keys/
   chmod 600 ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
   ```
2. 設定ファイル `~/.config/projectzd8/testflight.env` を作成（`chmod 600`）:
   ```sh
   ASC_API_KEY_ID=<KEY_ID>
   ASC_API_ISSUER_ID=<ISSUER_ID>
   ASC_API_PRIVATE_KEY_PATH=/Users/<user>/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
   ASC_APP_ID=6794738083
   ASC_BETA_GROUP_ID=00981dce-c485-4ab8-9f4f-9b319301675f
   ```

同名環境変数が設定されている場合は、環境変数の値が優先されます。

## 使い方

```sh
# ビルド番号を自動採番し、iOS / native macOS を Upload・内部 TestFlight 反映まで実行
ruby Tools/TestFlight/publish_local.rb

# 開発中の作業ツリーに触れず、指定コミットを一時 git worktree でクリーンビルドして配信
ruby Tools/TestFlight/publish_local.rb --ref f1ce2bc2

# 実行予定コマンドの確認（API・xcodebuild・git worktree は実行しない）
ruby Tools/TestFlight/publish_local.rb --ref f1ce2bc2 --dry-run

# ビルド番号を明示指定
ruby Tools/TestFlight/publish_local.rb --build-number 49

# 外部 TestFlight 審査まで提出
ruby Tools/TestFlight/publish_local.rb --submit-external-review

# Archive / Upload のみ実行し、内部グループ反映待機は行わない
ruby Tools/TestFlight/publish_local.rb --skip-publish
```

## ビルド番号ルール

`--build-number` を省略した場合、App Store Connect の既存ビルド一覧から最大値を数値タプル比較で求め、以下のように自動採番します。

- 既存なし → `1.1`
- 最大が整数（例: `48`） → `48.1`
- 最大がドット区切り（例: `48.2`） → `48.3`

これにより、GitHub Actions の整数 `GITHUB_RUN_NUMBER`（`49`, `50`, ...）との衝突を防ぎます。

## 単体テスト

```sh
ruby Tools/TestFlight/publish_local_test.rb
ruby .github/testflight_build_publisher_test.rb
```
