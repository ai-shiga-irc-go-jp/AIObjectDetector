//
//  Constants.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import UIKit

// アプリ共通の定数定義
enum Constants {
    // 履歴保存用のUserDefaultsキー
    static let logKey = "object_counting_logs"
    
    // --- 設定画面用のキー ---
    static let accuracyKey = "pref_accuracy"       // 検出精度
    static let overlapKey = "pref_overlap"         // 重なりの許容値
    static let frameIntervalKey = "pref_interval"  // フレーム間隔
    static let boxWidthKey = "pref_boxWidth"       // 枠の太さ
    static let fontSizeKey = "pref_fontSize"       // 文字サイズ
    static let transparencyKey = "pref_transparency"    // 設定と結果ビューの透明度
    static let lineModeKey = "counting_line_mode_setting"   //カウントラインのモード設定
    static let showCountingLineKey = "pref_showCountingLine"    //カウント判定ラインの表示
    static let showTotalKey = "pref_showTotal"     // 合計の表示
    static let feedbackKey = "pref_feedback"     // カウント時のフィードバック
    static let showAllLabelsKey = "pref_showAllLabels"     // 結果のラベル表示
    static let selectedModelKey = "pref_selectedModel"    //使用中のモデルファイル名
    static let frameColorKey = "frameColor_preference"  //物体枠の色
    static let showConfidenceScoreKey = "ShowConfidenceScore"  //検出信頼度スコアの表示
    static let cameraRotationKeyPrefix = "pref_cameraRotation_"  //カメラ入力ごとの回転角度(0..3)
    static let alertBorderKey = "pref_alertBorder"  //警告ラベル検出時の画面赤枠表示
    static let edgeFrameCountKey = "pref_edgeFrameCount"  //連続カウント開始・終了時の画面内カウント
    static let panelResultsVisibleKeyPrefix = "pref_panelResultsVisible_"        //モード別の結果パネル表示状態
    static let panelPreferenceVisibleKeyPrefix = "pref_panelPreferenceVisible_"  //モード別の設定パネル表示状態
    static let lastCameraInfoKey = "last_session_camera_info"        //最後に選択したカメラ情報
    static let lastVideoStateKey = "last_session_video_state"        //最後に選択した動画ファイル・再生位置・カウント状態
    static let lastStillImageStateKey = "last_session_still_state"   //最後に選択した静止画ファイル・回転状態

    // --- デフォルト設定値 ---
    static let defaultAccuracy: Float = 0.1
    static let defaultOverlap: Float = 0.5
    static let defaultFrameInterval: Int = 0
    static let defaultBoxWidth: Int = 5
    static let defaultFontSize: Int = 15
    static let defaultShowTotal: Bool = true
    static let defaultLineMode = 0 // 0 = 自動(フロー), 1 = 手動(マニュアル)
    static let defaultShowCountingLine: Bool = true
    static let defaultTransparency: Float = 0.7 // 0.3(透明) 〜 1.0(不透明) の間で設定
    static let defaultFeedback: Bool = true
    static let defaultShowAllLabels: Bool = true
    static let defaultFrameColor: Int = 1 // 0=平均色、1=ランダム
    static let defaultShowConfidenceScore = false // デフォルトは「表示しない」
    static let defaultAlertBorder: Bool = true // デフォルトは「する」
    static let defaultEdgeFrameCount: Bool = true // デフォルトは「する」
    static let liveBuzzerCooldown: TimeInterval = 0.5 // ライブカウント時のチャタリング防止間隔（秒）
    // 結果表示の定数（内部キーは言語切替時のデータ互換性維持のため固定）
    static let totalLabelString = "合計"
    static let totalImageFileString = "total"
    static let mainIconString = "メインアイコン（合計）"

    // 画面表示用のローカライズ文字列
    static var localizedTotalLabel: String {
        NSLocalizedString("label.total", comment: "")
    }
    static var localizedMainIconLabel: String {
        NSLocalizedString("label.main_icon", comment: "")
    }


    //物体検出とトラッキングのパラメータ
    static let lowestScore: Float = 0.5 //トラッキング判定の最低スコア
    static let positionScoreWeight: Float = 0.4 //位置スコアのウェイト
    static let colorScoreWeight: Float = 0.2 //平均カラースコアのウェイト
    static let sizeScoreWeight: Float = 0.2 //物体サイズスコアのウェイト
    static let labelScoreWeight: Float = 0.2 //ラベル一致スコア
    static let movingThreshold:CGFloat = 0.02 //移動量のしきい値（％）これ以下の場合は判定ラインの更新とカウントを行わない
    static let averageAdjustValue: Float = 1.5 //オブティカルフローの移動量のしきい値の調整値
    static let labelConfidenceAlpha: Float = 0.05   // ラベル確率のブレンド率（EMA）
    static let maxMatchingDistance: Float = 0.4     // 同一オブジェクトと見なす最大距離
    static let colorCropInsetRatio: CGFloat = 0.1   // 色を取得する際の枠の縮小率（背景ノイズ除去）
    
    //物体検出時の枠の色
    static let newBoxColor: UIColor = .white //検出時の枠色
    static let lostBoxColor: UIColor = .black //ロスト時の枠色
    static let countingboxColor: UIColor = .yellow //カウント時の枠色
    
    //検出時の枠の色の表示コマ数
    static let countingFlashCount: Int = 3
    
    //モデルとラベルのシステムアイコン
    static let modelIconName: String = "cube.fill"
    static let labelIconName: String = "tag.fill"

    // サウンドファイル名の定数
    static let correctSoundName = "buzzer1"
    static let incorrectSoundName = "buzzer2"

    // サポート・プライバシーポリシーURL
    static let privacyPolicyURLString = "https://www.shiga-irc.go.jp/research_develop/outcome/iosaiapp/aiobjectdetector/privacypolicy"
    static let appManualURLString = "https://www.shiga-irc.go.jp/research_develop/outcome/iosaiapp/aiobjectdetector/appmanual"
    
    // 設定変更通知名
    // 1. 再推論が必要な設定変更（しきい値、モデル変更など）
    static let settingsRequireReanalysisNotification = Notification.Name("SettingsRequireReanalysisNotification")
    // 2. 再描画のみで済む設定変更（線の太さ、文字サイズ、色など）
    static let settingsRequireRedrawNotification = Notification.Name("SettingsRequireRedrawNotification")
    
}
