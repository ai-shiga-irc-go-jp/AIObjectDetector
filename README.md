# AI物体検出カウンター (AI Object Detection Counter)

製造の現場ですぐに使える高速エッジAI物体検出・カウント iOS / iPadOS アプリ（CoreML 対応）のオープンソースリポジトリです。  
滋賀県南部産業技術共創センター（Southern Industrial Research Center of Shiga Prefecture）により開発・公開されています。

*English overview follows below.*

---

## App Store & 関連リンク

- **App Store（日本）**: https://apps.apple.com/jp/app/id6842843089
- **App Store（US / English）**: https://apps.apple.com/us/app/id6842843089
- **公式紹介ページ**: https://www.shiga-irc.go.jp/research_develop/outcome/iosaiapp/aiobjectdetector
- **操作マニュアル**: https://www.shiga-irc.go.jp/research_develop/outcome/iosaiapp/aiobjectdetector/appmanual
- **プライバシーポリシー**: https://www.shiga-irc.go.jp/research_develop/outcome/iosaiapp/aiobjectdetector/privacypolicy
- **学習用サンプルデータセット（CC BY 4.0）**: https://github.com/ai-shiga-irc-go-jp/AIObjectDetector-Datasets

---

## 主な特長

- **スマホ・タブレット活用によるAI検査のハードルを解消**
- **エッジAIによる完全端末内処理**：クラウド通信を行わず、高セキュリティかつランニングコスト不要
- **3つの解析モードに対応**：リアルタイムカメラ入力、動画ファイル、静止画ファイルの解析・カウント
- **独自 CoreML モデルの追加による「即時検証」**：`.mlmodel` / `.mlpackage` 形式（Create ML、Ultralytics YOLO 等）をアプリ内へ直接インポート可能
- **直感的な UI/UX**：
  - 検出信頼度・IoU 重なり許容度・スキップコマ数・枠の太さ／色・文字サイズをリアルタイム調整
  - カウント判定ライン（自動フロー／手動ドラッグ・回転・反転）
  - ドッキング／フローティング切替可能な設定・結果パネル
  - ラベルごとのアイコン・枠色・サウンドカスタマイズ、カウント履歴保存＆CSV出力
- **日英バイリンガル対応**（日本語 / 英語）

---

## 動作環境・ビルド手順

### 動作環境
- Xcode 16 以降（iOS 16.0 以降対応）
- iPhone / iPad（Apple Silicon Mac 上での iPad アプリ動作にも対応）

### ビルド手順
1. リポジトリをクローンし、`AIObjectDetector.xcodeproj` を Xcode で開きます。
2. ターゲット `AIObjectDetector` の **Signing & Capabilities** タブを開き、以下をご自身の環境に合わせて設定します：
   - **Team**：ご自身の Apple Developer Team を選択
   - **Bundle Identifier**：`com.example.AIObjectDetectionCounter` を一意な識別子へ変更
3. 実機またはシミュレータを選択してビルド・実行します。

### 同梱モデルについて
本オープンソースリポジトリには、Create ML で学習したサンプルモデル **`strawberry-createml.mlmodel`**（いちごカウントモデル）を同梱しています。  
App Store 配布版に同梱している Ultralytics YOLO 系モデル（`yolo26n`, `nut-r-yolo11n`）はライセンス分離のため本リポジトリには含めていません。独自モデル（`.mlmodel` / `.mlpackage`）はアプリ内の「AIモデルの管理」画面の `+` ボタンから追加できます。

### 学習用サンプルデータセット・テスト素材
独自モデルの構築検証用として、**いちご熟度別データセット**（協力：株式会社電農舎）および**ナット表裏データセット**を別リポジトリにて **CC BY 4.0** ライセンスで公開しています。Ultralytics YOLO・Apple Create ML 両形式でそのまま学習できる ZIP ファイルに加え、アプリの動作確認用テスト動画（MP4）・静止画（JPG）も [AIObjectDetector-Datasets（Releases）](https://github.com/ai-shiga-irc-go-jp/AIObjectDetector-Datasets/releases) からダウンロードできます。

---

## ライセンス

- **本リポジトリのソースコードおよび同梱の Create ML サンプルモデル**：**MIT License**（詳細は [LICENSE](./LICENSE) を参照）
- **App Store 配布バイナリについて**：App Store で配布しているビルド済みアプリは Ultralytics YOLO モデルを同梱しているため、**GNU AGPL v3.0** ライセンスのもとで提供されています。本リポジトリのコードに外部の YOLO モデル等を独自に組み込んで再配布する場合は、利用するモデルのライセンス条件に従ってください。

---

# English Overview

**AI Object Detection Counter** is a high-speed, on-device (edge AI) object detection and counting app for iOS / iPadOS developed by the **Southern Industrial Research Center of Shiga Prefecture**.

## Features
- **100% On-Device Edge AI (CoreML)**: Runs fully offline with no external servers—high data security and zero server operating cost.
- **Three Analysis Modes**: Real-Time Camera Count, Video File Count (with playback, frame stepping, and speed control), and Image File Count.
- **Custom CoreML Model Import**: Import `.mlmodel` or `.mlpackage` models trained with Create ML or Ultralytics YOLO (including YOLO26) directly into the app for immediate field testing.
- **Field-Ready UI/UX**: Real-time tuning of confidence/IoU thresholds, automatic (optical flow) & interactive manual counting lines, dockable/floating panels, per-label icon/color/sound customization, and CSV history export.
- **Localized**: Japanese and English UI.

## Getting Started
1. Clone this repository and open `AIObjectDetector.xcodeproj` in Xcode (iOS 16.0+).
2. Under **Signing & Capabilities**, select your **Team** and set your own **Bundle Identifier** (default placeholder: `com.example.AIObjectDetectionCounter`).
3. Build and run on an iPhone, iPad, or Simulator.

> **Note on Bundled Models**: This repository includes the Create ML sample model `strawberry-createml.mlmodel`. Ultralytics YOLO models bundled in the App Store binary are intentionally excluded from this MIT-licensed repository to preserve clean license separation.

## Sample Datasets & Test Media
Sample object detection datasets (strawberry ripeness in collaboration with Dennosha Co., Ltd., and nut front/back) ready for both **Ultralytics YOLO** and **Apple Create ML**, along with standalone test video/image files for trying the app immediately, are available under **CC BY 4.0** at [AIObjectDetector-Datasets](https://github.com/ai-shiga-irc-go-jp/AIObjectDetector-Datasets) ([Download from Releases](https://github.com/ai-shiga-irc-go-jp/AIObjectDetector-Datasets/releases)).

## License
- **This repository (source code & Create ML sample model)**: [MIT License](./LICENSE) — `Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture`
- **App Store binary**: Distributed under **GNU AGPL v3.0** due to bundled Ultralytics YOLO models. If you bundle third-party models into your own builds, please follow their respective licenses.
