# MultiTest

iPhone / iPad のハードウェアや基本機能をまとめて確認する iOS アプリです。Objective-C で実装しており、iOS 3.0 以降（armv7 は iOS 3.0、arm64 は iOS 7.0 以降）のバイナリをビルドします。

## 機能

- 端末情報、CPU、ストレージの容量・速度
- アプリ内ファイルと（対応環境での）本体ファイルの閲覧
- 画面の色、マルチタッチ、明るさ
- スピーカー、周波数発生、マイク、バイブレーション
- 加速度、水平器、ジャイロ、磁気、GPS・コンパス、近接センサー
- カメラ、ライト、ストップウォッチ

センサーやカメラなどのテスト結果は、実機の対応状況や許可設定に依存します。

## ビルド

ビルドには macOS、Xcode 16.4、Git が必要です。Xcode 26 のリンカーは iOS 3.0 をサポートしないため、Actions では Xcode 16.4 を使用します。

```sh
git clone https://github.com/hiroki147/MultiTest.git
cd MultiTest
bash ./build.sh
```

スクリプトは Theos の iOS SDK リポジトリから必要な SDK を取得してビルドします。成功すると、リポジトリ直下に次のファイルが生成されます。

- `MultiTest.ipa` — 標準版
- `MultiTest-Full.tipa` — 本体ファイル領域へのアクセス用 entitlements を含む版（TrollStore / 脱獄環境向け）

どちらも開発者証明書による署名は行わず、ad-hoc 署名されます。通常の iOS インストールには、対応する署名・配布環境が別途必要です。

## GitHub Actions

Actions の `Build iOS app` ワークフローは、`main` への push、pull request、または手動実行で `build.sh` を実行します。成功した実行の `MultiTest-IPAs` artifact から、2種類の IPA をダウンロードできます。

手動実行する場合は、GitHub リポジトリの **Actions** タブから **Build iOS app** を選び、**Run workflow** を実行してください。
