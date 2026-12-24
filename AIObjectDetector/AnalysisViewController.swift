//
//  AnalysisViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import AVFoundation
import CoreML
import Vision
import PhotosUI
import UniformTypeIdentifiers

class AnalysisViewController: UIViewController {
    
    @IBOutlet weak var analysisView: UIView!
    @IBOutlet weak var displayView: UIImageView!
    @IBOutlet weak var resultsContainerView: UIView!
    @IBOutlet weak var preferenceShadowView: UIView!
    @IBOutlet weak var preferenceContainerView: UIView!
    @IBOutlet weak var resultsShadowView: UIView!
    @IBOutlet weak var resultsOuterView: UIView!
    @IBOutlet var preferenceButtonItem: UIBarButtonItem!
    @IBOutlet var reselectButton: UIBarButtonItem!
    @IBOutlet var countFrameButtonItem: UIBarButtonItem!
    @IBOutlet var countStartButtonItem: UIBarButtonItem!
    @IBOutlet var countStopButtonItem: UIBarButtonItem!
    @IBOutlet var resultsButtonItem: UIBarButtonItem!
    @IBOutlet weak var bottomToolbar: UIToolbar!
    @IBOutlet weak var resultsButtonView: UIView!
    @IBOutlet weak var saveButton: UIButton!
    @IBOutlet weak var clearCountButton: UIButton!
    @IBOutlet weak var movieControlStackView: UIStackView!
    @IBOutlet weak var movieButtonsStackView: UIStackView!
    @IBOutlet weak var playButton: UIButton!
    @IBOutlet weak var pauseButton: UIButton!
    @IBOutlet weak var forwardButton: UIButton!
    @IBOutlet weak var fastForwardButton: UIButton!
    @IBOutlet weak var backwardButton: UIButton!
    @IBOutlet weak var fastBackwardButton: UIButton!
    @IBOutlet weak var backwardEndButton: UIButton!
    @IBOutlet weak var timeSlider: UISlider!
    @IBOutlet weak var currentTimeLabel: UILabel!
    @IBOutlet weak var movieLengthLabel: UILabel!
    @IBOutlet weak var currentTimeOuterView: UIView!
    @IBOutlet weak var movieLengthOuterView: UIView!
    @IBOutlet weak var oldToolbarBottomConstraint: NSLayoutConstraint!
    @IBOutlet weak var scrollView: UIScrollView!
    
    enum AnalysisEngineMode {
        case preview  // プレビュー中（AVPlayerが描画し、AIには送らない）
        case counting // カウント中（AVAssetReaderでフレームを順次AIへ送信）
    }
    var inputImage: UIImage? // MainViewから渡されてくる画像
    var imageFileName: String? // 静止画のファイル名
    var currentEngineMode: AnalysisEngineMode = .preview
    private var backgroundAnalysisTask: Task<Void, Never>? // バックグラウンド解析タスク
    private var lastProcessedTime: CMTime = .zero // 解析エンジンが最後に処理した時刻
    var currentMode: ResultsLog.SourceType = .camera
    var isCountingVideo = false // カウント中かどうかのフラグ
    var isCameraCounting = false // カメラモードのカウント状態フラグ
    var isCameraPaused = false
    var hasCompletedVideo = false // 動画の解析が最後まで終わったかどうかのフラグ
    // 触覚フィードバック用ジェネレータ
    private let heavyFeedback = UIImpactFeedbackGenerator(style: .heavy)   // 重め（フリーズ時など）
    private let lightFeedback = UIImpactFeedbackGenerator(style: .light)   // 軽め（再開時など）
    private let rigidFeedback = UIImpactFeedbackGenerator(style: .rigid)   // 反転操作など
    private let selectionFeedback = UISelectionFeedbackGenerator()         // ドラッグ操作など
    // 一時停止（フリーズ）状態を示すバッジ
    private var pauseBadge: UIView!
    
    var isVideoPaused = true // 動画を一時停止しているかどうかのフラグ（最初は停止状態）
    var currentLoadedModelName: String = "" // 現在ロードされているモデルファイル
    var onMovieStateChanged: (() -> Void)? // 動画解析が停止や終了したらMainViewへ通知

    private var isSyncingPlayer = false
    private var liveUpdateTask: Task<Void, Never>? //リアルタイム設定反映のタスク管理
    private var titleButton: UIButton?
    private var titleIconImageView: UIImageView?
    private var titleLabel: UILabel?
    // --- 解析エンジン & 共通変数 ---
    var multipleObjectTrackingCounter: MultipleObjectTrackingCounter = MultipleObjectTrackingCounter()
    var resultsViewController: ResultsViewController!
    var captureSession: AVCaptureSession?
    /// リアルタイムカメラモードで使用するカメラの uniqueID（nil の場合はデフォルトカメラ）
    var selectedCameraUniqueID: String?
    /// カメラ入力ごとの回転設定保存キー（UserDefaults用）
    private var activeCameraRotationKey: String?
    /// ナビゲーションバー右側の回転ボタン（設定ボタンの隣に配置）
    private lazy var rotateButtonItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "rotate.right"),
            style: .plain,
            target: self,
            action: #selector(tapRotateButton)
        )
        item.accessibilityLabel = NSLocalizedString("analysis.button.rotate", comment: "")
        item.tintColor = .systemBlue
        return item
    }()

    /// ナビゲーションバー右側のカメラ切替ボタン（複数カメラ利用時のみ、設定と回転の間に配置）
    private lazy var cameraSwitchButtonItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "video.fill"),
            style: .plain,
            target: self,
            action: #selector(tapCameraSwitchButton)
        )
        item.accessibilityLabel = NSLocalizedString("analysis.button.switch_camera", comment: "")
        item.tintColor = .systemBlue
        return item
    }()

    /// 下部ツールバーのライブカウント（eye）ボタン
    private lazy var liveCountButtonItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "eye"),
            style: .plain,
            target: self,
            action: #selector(tapLiveCountButton)
        )
        item.accessibilityLabel = NSLocalizedString("analysis.button.live_count", comment: "")
        item.tintColor = .systemBlue
        return item
    }()

    /// カウントモードの4状態（初期状態＝オフ／プレビュー）
    enum CountingDisplayMode: String {
        case liveCount           // eye=ピンク, 累積=青（画面内オブジェクトを常時自動カウント）
        case livePaused          // eye=青, 累積=青（ライブカウント停止中・映像再生/停止とは独立）
        case cumulativeRunning   // eye=青, 累積=ピンク（ライン通過で累積カウント中）
        case cumulativePaused    // eye=青, 累積=青（累積結果を保持・映像停止中）
    }
    private var countingDisplayMode: CountingDisplayMode = .livePaused
    /// 前回セッションから復元する動画状態（MainViewController から渡される）
    var pendingVideoStateToRestore: SavedVideoState?
    /// 前回セッションから復元する静止画の手動回転ステップ（0..3）
    var initialStillRotationSteps: Int = 0
    private var hasAppliedInitialStillRotation = false
    private var enableAlertBorder: Bool = Constants.defaultAlertBorder
    private var enableEdgeFrameCount: Bool = Constants.defaultEdgeFrameCount
    private var alertBorderView: UIView?
    private static let cameraSessionQueue = DispatchQueue(label: "jp.lg.shiga.pref.AIObjectDetectionCounter.cameraSessionQueue")
    private let videoOutputQueue = DispatchQueue(label: "jp.lg.shiga.pref.AIObjectDetectionCounter.videoOutputQueue", qos: .userInitiated)
    private var isConfiguringCaptureSession = false
    private var isViewVisible = false
    var videoURL: URL?
    var ciContext: CIContext!
    var orientation: UIInterfaceOrientation = .landscapeRight
    var frameCounter = 0
    private var analysisEndDate: Date? // カウントが終了した時刻を一時保存
    var frameInterval = 0 // フレーム処理のスキップコマ数
    var frameLineWidth: CGFloat = 5.0
    var labelFontSize: CGFloat = 25.0
    var showCountingLine: Bool = true
    var showTotalCount: Bool = true
    var showAllLabels: Bool = true
    var showConfidenceScore: Bool = false
    var videoImageOrientation: CGImagePropertyOrientation = .up
    /// 素材（カメラ／動画／静止画）本来の基準向き
    private var baseImageOrientation: CGImagePropertyOrientation = .up
    /// ユーザー操作による追加回転ステップ（0: 0°, 1: 90°時計回り, 2: 180°, 3: 270°時計回り）
    private var userRotationSteps: Int = 0
    private var isSeeking = false //シーク過負荷を防ぐ
    private var isProcessingPreviewFrame = false //プレビューの渋滞を防ぐ
    // 手動カウントラインのドラッグ操作用変数
    enum LineDragTarget {
        case none, p1, p2, center
    }
    private var lineDragTarget: LineDragTarget = .none
    private var lastTouchLocation: CGPoint = .zero
    
    // AVPlayer 再生エンジン用プロパティ
    var player: AVPlayer?
    var videoOutput: AVPlayerItemVideoOutput?
    var displayLink: CADisplayLink?
    var videoDuration: Double = 0.0
    var frameRate: Float = 30.0
    var isSliderDragging = false
    
    var titleImageView: UIImageView?
    private var workspaceView: DockingWorkspaceView!
    private var isVideoLoadingCancelled = false
    private var videoLoadProgress: Progress?
    private var pendingDocumentPickerIsMovie: Bool = false
    // 画面の対角線長（描画スケール基準：ウィンドウリサイズ・折りたたみ開閉にも追従）
    private var currentDisplaySize: CGFloat {
        let size: CGSize
        if let windowSize = self.viewIfLoaded?.window?.bounds.size, windowSize.width > 0, windowSize.height > 0 {
            size = windowSize
        } else if let viewSize = self.viewIfLoaded?.bounds.size, viewSize.width > 0, viewSize.height > 0 {
            size = viewSize
        } else {
            size = CGSize(width: 390, height: 844)
        }
        return hypot(size.width, size.height)
    }
    
    // スレッド間で安全にデータを共有するボックス
    final class ThreadSafeZoom: @unchecked Sendable {
        private let lock = NSLock()
        private var _scale: CGFloat = 1.0
        
        var scale: CGFloat {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _scale
            }
            set {
                lock.lock()
                defer { lock.unlock() }
                _scale = newValue
            }
        }
    }

    // 動画連続カウント中に設定変更をリアルタイム反映するためのスレッドセーフ保持ボックス
    struct RenderSettingsSnapshot: Sendable {
        var lineWidth: CGFloat
        var fontSize: CGFloat
        var showLine: Bool
        var screenSize: CGFloat
        var showConfidence: Bool
    }

    final class ThreadSafeRenderSettings: @unchecked Sendable {
        private let lock = NSLock()
        private var _value = RenderSettingsSnapshot(
            lineWidth: CGFloat(Constants.defaultBoxWidth),
            fontSize: CGFloat(Constants.defaultFontSize),
            showLine: true,
            screenSize: 930.0,
            showConfidence: false
        )
        
        func update(_ newValue: RenderSettingsSnapshot) {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
        
        func snapshot() -> RenderSettingsSnapshot {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
    }
    
    // スレッドセーフなズーム倍率・描画設定の保持用
    private let safeZoom = ThreadSafeZoom()
    private let safeRenderSettings = ThreadSafeRenderSettings()

    private func syncSafeRenderSettings() {
        safeRenderSettings.update(
            RenderSettingsSnapshot(
                lineWidth: self.frameLineWidth,
                fontSize: self.labelFontSize,
                showLine: self.showCountingLine,
                screenSize: self.currentDisplaySize,
                showConfidence: self.showConfidenceScore
            )
        )
    }
    
    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        ciContext = CIContext()
        setupModel()
        setupSubViews()
        setupAlertBorderView()
        setupPauseBadge()
        
        setupGestures()
        setupWorkspaceLayout()
        
        resetCounts()
        setupTitleView()
        setupBottomToolbar()
        applyCurrentSettings()
        setupPreferenceConnection()
        
        self.currentTimeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15.0, weight: .regular)
        self.movieLengthLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15.0, weight: .regular)
        
        NotificationCenter.default.addObserver(self, selector: #selector(handleReanalysisSettingsChanged), name: Constants.settingsRequireReanalysisNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRedrawSettingsChanged), name: Constants.settingsRequireRedrawNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleIconUpdate), name: NSNotification.Name("ModelIconDidUpdate"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleCaptureSessionInterruptionEnded), name: AVCaptureSession.interruptionEndedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleCaptureSessionRuntimeError(_:)), name: AVCaptureSession.runtimeErrorNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAppDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAppWillResignOrBackground), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAppWillResignOrBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleCameraDeviceConnected(_:)), name: AVCaptureDevice.wasConnectedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleCameraDeviceDisconnected(_:)), name: AVCaptureDevice.wasDisconnectedNotification, object: nil)
        
        //スライダーの視認性アップ
        timeSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.5)
        timeSlider.layer.shadowColor = UIColor.black.cgColor
        timeSlider.layer.shadowOffset = .zero
        timeSlider.layer.shadowOpacity = 0.6
        timeSlider.layer.shadowRadius = 3.0
        
        // ズーム設定（1倍〜4倍）
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        
        prepareAllHaptics()
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isViewVisible = true
        setInteractivePopGesturesEnabled(false)
        updateOrientation()
        // カメラモードなら
        if currentMode == .camera {
            setupCaptureSession()
            movieControlStackView.isHidden = true
        }else if currentMode == .stillImage {
            self.movieControlStackView.isHidden = true
        } else {
            movieControlStackView.isHidden = false
            if displayLink == nil && player != nil {
                self.debugLog("DisplayLinkを再起動")
                displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired))
                displayLink?.add(to: .main, forMode: .common)
            }
        }
        self.updateBottomToolbar()
        self.updateNavigationBar()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setInteractivePopGesturesEnabled(false)
        checkAndStartVideoAnalysis()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveCurrentVideoStateIfNeeded()
        setInteractivePopGesturesEnabled(true)
        isViewVisible = false
        if currentMode == .camera {
            stopCaptureSession()
        }
        
        // 画面終了時にタイマーを解放
        displayLink?.invalidate()
        displayLink = nil
        player?.pause()
    }

    /// 解析画面ではカウントラインやパネルのドラッグ操作と競合するため、
    /// スワイプ／右ドラッグによる戻るジェスチャーを無効化する（他画面へ遷移時に復元）
    private func setInteractivePopGesturesEnabled(_ isEnabled: Bool) {
        navigationController?.interactivePopGestureRecognizer?.isEnabled = isEnabled
        if #available(iOS 26.0, *) {
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = isEnabled
        }
    }
    
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        
        guard let currentImage = self.displayView.image else { return }
        let screenshotImageView = UIImageView(image: currentImage)
        screenshotImageView.contentMode = self.displayView.contentMode
        screenshotImageView.frame = self.displayView.bounds
        screenshotImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.insertSubview(screenshotImageView, aboveSubview: self.displayView)
        
        let deviceOrientation = UIDevice.current.orientation
        var nextOrientation: UIInterfaceOrientation = self.orientation
        
        switch deviceOrientation {
        case .portrait: nextOrientation = .portrait
        case .portraitUpsideDown: nextOrientation = .portraitUpsideDown
        case .landscapeLeft: nextOrientation = .landscapeRight
        case .landscapeRight: nextOrientation = .landscapeLeft
        default: break
        }
        
        self.updateOrientation(to: nextOrientation)
        
        coordinator.animate(alongsideTransition: { _ in
            UIView.animate(withDuration: 0.3, delay: 0.15, options: [.curveEaseInOut], animations: {
                screenshotImageView.alpha = 0.0
            }, completion: { _ in
                screenshotImageView.removeFromSuperview()
            })
        }, completion: { _ in
            self.updateOrientation()
        })
    
    }
    
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        currentTimeOuterView.layer.cornerRadius = currentTimeOuterView.bounds.height / 2.0
        currentTimeOuterView.clipsToBounds = true
        movieLengthOuterView.layer.cornerRadius = movieLengthOuterView.bounds.height / 2.0
        movieLengthOuterView.clipsToBounds = true
        syncSafeRenderSettings()
    }
    
    // MARK: - Setup
    
    private func prepareAllHaptics() {
        heavyFeedback.prepare()
        lightFeedback.prepare()
        rigidFeedback.prepare()
        selectionFeedback.prepare()
    }

    private func setupWorkspaceLayout() {
        workspaceView = DockingWorkspaceView()
        workspaceView.translatesAutoresizingMaskIntoConstraints = false
        
        // viewの最下層（0番目）に配置する
        self.view.insertSubview(workspaceView, at: 0)
        
        // セーフエリアいっぱいに広げる
        NSLayoutConstraint.activate([
            workspaceView.topAnchor.constraint(equalTo: self.view.topAnchor),
            workspaceView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            workspaceView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            workspaceView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor)
        ])
        
        // ドッキングワークスペースに各パネルを登録
        workspaceView.setupWorkspace(
            mainContent: self.analysisView,
            prefPanel: self.preferenceShadowView,
            resultsPanel: self.resultsShadowView
        )
        
        // ドッキング状態変更時のコールバック
        workspaceView.onDockStateChanged = { [weak self] panel, state in
            guard let self = self else { return }
            
            // 浮遊時は設定透明度、ドッキング時は不透明（1.0）を適用
            let alphaValue: CGFloat
            if state == .floating {
                let val = UserDefaults.standard.object(forKey: Constants.transparencyKey) as? Float ?? Constants.defaultTransparency
                alphaValue = CGFloat(val)
            } else {
                alphaValue = 1.0 // ドッキング時は不透明
            }
            
            // 透過度をアニメーション反映
            UIView.animate(withDuration: 0.3) {
                if panel == self.preferenceShadowView {
                    self.preferenceContainerView.alpha = alphaValue
                } else if panel == self.resultsShadowView {
                    self.resultsOuterView.alpha = alphaValue
                }
            }
        }
    }
    
    func saveToUserDefaults(log: ResultsLog) {
        let userDefaults = UserDefaults.standard
        let key = "object_counting_logs"
        var logs: [ResultsLog] = []
        if let savedData = userDefaults.data(forKey: key),
           let decodedLogs = try? JSONDecoder().decode([ResultsLog].self, from: savedData) {
            logs = decodedLogs
        }
        logs.insert(log, at: 0)
        if let encodedData = try? JSONEncoder().encode(logs) {
            userDefaults.set(encodedData, forKey: key)
        }
    }
    
    
    private func setupBottomToolbar() {
        bottomToolbar.setBackgroundImage(UIImage(), forToolbarPosition: .any, barMetrics: .default)
        bottomToolbar.setShadowImage(UIImage(), forToolbarPosition: .any)
        bottomToolbar.backgroundColor = .clear
        
        oldToolbarBottomConstraint.isActive = false
        bottomToolbar.translatesAutoresizingMaskIntoConstraints = false
        bottomToolbar.bottomAnchor.constraint(equalTo: self.analysisView.safeAreaLayoutGuide.bottomAnchor, constant: -10).isActive = true
    }
    
    // ナビゲーションタイトル用モデル切替ボタンを生成
    private func setupTitleView() {
        // 1. アイコン用の画像枠を作る
        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        // アイコンサイズを固定
        imageView.widthAnchor.constraint(equalToConstant: 64).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 64).isActive = true
        imageView.layer.cornerRadius = 6
        imageView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFit
        self.titleIconImageView = imageView
        
        // 2. モデル名用のテキスト枠を作る
        let label = UILabel()
        label.font = UIFont.boldSystemFont(ofSize: 16)
        label.textColor = .label
        self.titleLabel = label
        
        // 3. アイコンとラベルを横並びにするStackView
        let stackView = UIStackView(arrangedSubviews: [imageView, label])
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = 8 // アイコンと文字の間隔
        stackView.isUserInteractionEnabled = false // タップ判定は外側のボタンに任せる
        
        // 4. タップ判定用ボタン
        let button = UIButton(type: .custom)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(stackView)
        
        // StackViewをボタン全体に制約で配置
        stackView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: button.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: button.trailingAnchor)
        ])
        
        let action = UIAction { [weak self] _ in
            self?.tapTitleIcon()
        }
        button.addAction(action, for: .touchUpInside)
        
        self.titleButton = button
        self.navigationItem.titleView = button
        
        updateTitleView()
    }
    
    private func updateTitleView() {
        let modelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let displayName = ModelManager.shared.models.first(where: { $0.id == modelID })?.localizedDisplayName ?? NSLocalizedString("common.unselected", comment: "")
        
        let mainIcon = IconProvider.getIcon(for: Constants.totalLabelString, modelID: modelID)
        
        // 1. 画像の更新
        if mainIcon.isSymbolImage {
            titleIconImageView?.image = mainIcon.withRenderingMode(.alwaysTemplate)
            titleIconImageView?.tintColor = .systemBlue
        } else {
            titleIconImageView?.image = mainIcon.withRenderingMode(.alwaysOriginal)
        }
        
        // 2. モデル名テキストを更新
        titleLabel?.text = displayName
        
        // 内容に合わせてボタンサイズを再計算
        titleButton?.sizeToFit()
    }
    
    private func tapTitleIcon() {
        
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "ModelListViewController") as? ModelListViewController else {
            return
        }
        
        vc.onModelChanged = { [weak self] in
            self?.applyCurrentSettings()
            self?.updateTitleView()
        }
        
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    func setupModel() {
        self.showLoadingOverlay(message: NSLocalizedString("analysis.loading.model", comment: ""))
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            // フォールバック用のデフォルトモデルを取得
            let safeDefaultModel = ModelManager.shared.models.first?.id ?? ""
            let modelName = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? safeDefaultModel
            
            do {
                // 利用可能なモデルがない場合は終了
                guard !modelName.isEmpty else {
                    self.debugLog("利用できるAIモデルがありません")
                    DispatchQueue.main.async {
                        self.currentLoadedModelName = ""
                        self.hideLoadingOverlay()
                    }
                    return
                }
                
                let modelURL: URL?
                let modelInfo = ModelManager.shared.models.first(where: { $0.id == modelName })
                
                if modelInfo?.isLock == true {
                    modelURL = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc")
                } else {
                    let documentDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
                    modelURL = documentDir.appendingPathComponent("ImportedModels").appendingPathComponent("\(modelName).mlmodelc")
                }
                
                guard let finalURL = modelURL else {
                    self.debugLog("モデルファイルが見つかりません: \(modelName)")
                    DispatchQueue.main.async { self.hideLoadingOverlay() }
                    return
                }
                
                let config = MLModelConfiguration()
                let model = try MLModel(contentsOf: finalURL, configuration: config)
                
                DispatchQueue.main.async {
                    self.currentLoadedModelName = modelName
                    self.multipleObjectTrackingCounter.setupModel(model: model)
                    self.updateResultsView(
                        objectCounter: self.multipleObjectTrackingCounter.objectCounter,
                        totalCount: self.multipleObjectTrackingCounter.totalCount,
                        objectLabels: self.multipleObjectTrackingCounter.objectLabels
                    )
                    self.hideLoadingOverlay()
                    
                    // 静止画モード時は直ちに解析を開始
                    if self.currentMode == .stillImage {
                        self.processStillImage()
                    } else {
                        self.checkAndStartVideoAnalysis()
                    }
                    
                    if (self.currentMode == .movieFile && self.isVideoPaused) || (self.currentMode == .camera && self.isCameraPaused) {
                        if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                            self.multipleObjectTrackingCounter.trackedObjects.removeAll()
                            self.multipleObjectTrackingCounter.analyze(pixelBuffer: lastBuffer, orientation: self.orientation, isStaticAnalysis: true)
                            if self.countingDisplayMode == .liveCount {
                                self.multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                            }
                            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                        }
                    }
                    if self.currentMode == .movieFile && self.player != nil {
                        self.saveCurrentVideoStateIfNeeded()
                    }
                }
            } catch {
                self.debugLog("モデル読み込みエラー: \(error)")
                DispatchQueue.main.async { self.hideLoadingOverlay() }
            }
        }
    }
    
    private func resultsPanelVisibleKey(for mode: ResultsLog.SourceType) -> String {
        return "\(Constants.panelResultsVisibleKeyPrefix)\(mode.rawValue)"
    }

    private func preferencePanelVisibleKey(for mode: ResultsLog.SourceType) -> String {
        return "\(Constants.panelPreferenceVisibleKeyPrefix)\(mode.rawValue)"
    }

    /// 現在の解析モード（カメラ／動画／静止画）ごとに保存されたパネル表示状態を復元
    private func restorePanelVisibilityForCurrentMode() {
        let defaults = UserDefaults.standard
        let resultsVisible = defaults.object(forKey: resultsPanelVisibleKey(for: currentMode)) as? Bool ?? true
        let prefVisible = defaults.object(forKey: preferencePanelVisibleKey(for: currentMode)) as? Bool ?? false
        resultsShadowView.isHidden = !resultsVisible
        preferenceShadowView.isHidden = !prefVisible
        updateToolbarButtonColors()
    }

    /// 現在の解析モード（カメラ／動画／静止画）ごとのパネル表示状態を保存
    private func savePanelVisibilityForCurrentMode() {
        let defaults = UserDefaults.standard
        defaults.set(!resultsShadowView.isHidden, forKey: resultsPanelVisibleKey(for: currentMode))
        defaults.set(!preferenceShadowView.isHidden, forKey: preferencePanelVisibleKey(for: currentMode))
    }

    func setupSubViews() {
        restorePanelVisibilityForCurrentMode()
        updateBottomToolbar()
        
        self.children.forEach { vc in
            if let resultsVC = vc as? ResultsViewController {
                self.resultsViewController = resultsVC
                
                resultsVC.onHeightCalculated = { [weak self] calculatedHeight in
                    guard let self = self else { return }
                    
                    let buttonHeight = self.resultsButtonView.frame.height
                    let totalHeight = calculatedHeight + buttonHeight
                    self.workspaceView.updateResultsPanelHeight(totalHeight)
                }
            }
        }
        resultsViewController?.objectLabels = multipleObjectTrackingCounter.objectLabels
        resultsViewController?.totalValue = [Constants.totalLabelString: 0]
    }
    
    // フリーズ中を示すPAUSEDバッジを初期化
    private func setupPauseBadge() {
        // 1. ベースとなる半透明の黒いカプセル
        pauseBadge = UIView()
        pauseBadge.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        pauseBadge.layer.cornerRadius = 16
        pauseBadge.translatesAutoresizingMaskIntoConstraints = false
        
        // タッチイベントを背面ビューへ透過
        pauseBadge.isUserInteractionEnabled = false
        
        pauseBadge.alpha = 0.0 // 最初は透明（見えない）にしておく
        pauseBadge.transform = CGAffineTransform(scaleX: 0.8, y: 0.8) // 少し縮めておく（アニメーション用）
        
        // 2. 一時停止アイコン
        let icon = UIImageView(image: UIImage(systemName: "pause.fill"))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        
        // 3. 「PAUSED」の文字
        let label = UILabel()
        label.text = "PAUSED"
        label.textColor = .white
        // 等幅フォントを設定
        label.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .bold)
        
        // 4. アイコンと文字を横に並べるStackView
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        
        pauseBadge.addSubview(stack)
        self.view.addSubview(pauseBadge)
        
        // 5. 制約（位置）の設定
        NSLayoutConstraint.activate([
            // カプセルの中の余白（パディング）
            stack.topAnchor.constraint(equalTo: pauseBadge.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: pauseBadge.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: pauseBadge.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: pauseBadge.trailingAnchor, constant: -16),
            
            // 画面の「右上」に配置（ナビバーの下、右端から少し離す）
            pauseBadge.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 16),
            pauseBadge.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -16)
        ])
    }

    private func setupNavigationBar() {
        if currentMode == .stillImage || currentMode == .movieFile {
            let refreshButton = UIBarButtonItem(
                image: UIImage(systemName: "arrow.clockwise"),
                style: .plain,
                target: self,
                action: #selector(tapReselect)
            )
            self.navigationItem.rightBarButtonItem = refreshButton
        }
    }
    
    func checkAndStartVideoAnalysis() {
        guard currentMode == .movieFile, let url = videoURL, player == nil else { return }
        
        // setupModel失敗時にローディング表示が残らないよう、ここでは表示しない
        guard multipleObjectTrackingCounter.detectorModel != nil else {
            self.debugLog("モデル未準備のため動画解析を待機")
            return
        }
        
        self.hideLoadingOverlay()
        self.debugLog("モデル準備完了、AVPlayerをセットアップ")
        
        setupVideoPlayer(url: url)
    }
    
    func resetCounts() {
        frameCounter = frameInterval
    }
    
    func updateNavigationBar() {
        var rightItems: [UIBarButtonItem] = []
        if let preferenceButtonItem = preferenceButtonItem {
            rightItems.append(preferenceButtonItem)
        }
        rightItems.append(rotateButtonItem)
        // リアルタイムカウント時：利用可能なカメラが複数ある場合は、回転ボタンの左（動画・静止画再選択と同じ位置）にカメラ切替ボタンを配置
        if currentMode == .camera,
           CameraDiscoveryHelper.selectableCameras(includeFrontCamera: true).count >= 2 {
            rightItems.append(cameraSwitchButtonItem)
        } else if currentMode == .movieFile, let reselectButton = reselectButton {
            reselectButton.image = UIImage(systemName: "film.fill")
            reselectButton.isHidden = false
            rightItems.append(reselectButton)
        } else if currentMode == .stillImage, let reselectButton = reselectButton {
            reselectButton.image = UIImage(systemName: "photo.fill")
            reselectButton.isHidden = false
            rightItems.append(reselectButton)
        } else {
            reselectButton?.isHidden = true
        }
        self.navigationItem.rightBarButtonItems = rightItems
        updateRotateButtonState()
    }

    private func setupAlertBorderView() {
        let borderView = UIView()
        borderView.isUserInteractionEnabled = false
        borderView.backgroundColor = .clear
        borderView.layer.borderColor = UIColor.systemRed.cgColor
        borderView.layer.borderWidth = 10.0
        borderView.alpha = 0.0
        borderView.translatesAutoresizingMaskIntoConstraints = false
        
        // 映像領域（analysisView）の最前面に重ね、設定・結果パネルやツールバーの邪魔をしない
        self.analysisView.addSubview(borderView)
        NSLayoutConstraint.activate([
            borderView.topAnchor.constraint(equalTo: self.analysisView.topAnchor),
            borderView.bottomAnchor.constraint(equalTo: self.analysisView.bottomAnchor),
            borderView.leadingAnchor.constraint(equalTo: self.analysisView.leadingAnchor),
            borderView.trailingAnchor.constraint(equalTo: self.analysisView.trailingAnchor)
        ])
        self.alertBorderView = borderView
    }

    private func updateAlertBorderVisual() {
        let shouldShow = self.enableAlertBorder && self.multipleObjectTrackingCounter.hasWarningObjectInCurrentFrame()
        let targetAlpha: CGFloat = shouldShow ? 1.0 : 0.0
        guard let borderView = self.alertBorderView, borderView.alpha != targetAlpha else { return }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            borderView.alpha = targetAlpha
        }
    }

    private func setCameraPaused(_ paused: Bool, haptic: Bool = false) {
        self.isCameraPaused = paused
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.pauseBadge.alpha = paused ? 1.0 : 0.0
            self.pauseBadge.transform = paused ? .identity : CGAffineTransform(scaleX: 0.8, y: 0.8)
        }
        if haptic {
            if paused {
                heavyFeedback.impactOccurred()
                heavyFeedback.prepare()
            } else {
                lightFeedback.impactOccurred()
                lightFeedback.prepare()
            }
        }
    }

    private func updateRotateButtonState() {
        let isCounting = (countingDisplayMode == .cumulativeRunning)
        rotateButtonItem.isEnabled = !isCounting
        rotateButtonItem.tintColor = (userRotationSteps == 0) ? .systemBlue : .systemPink
        cameraSwitchButtonItem.isEnabled = !isCounting
    }

    @objc private func tapCameraSwitchButton() {
        guard currentMode == .camera, countingDisplayMode != .cumulativeRunning else { return }
        let cameras = CameraDiscoveryHelper.selectableCameras(includeFrontCamera: true)
        guard cameras.count >= 2 else {
            updateNavigationBar()
            return
        }
        
        let currentDevice = (self.captureSession?.inputs.first as? AVCaptureDeviceInput)?.device
        let currentID = currentDevice?.uniqueID ?? self.selectedCameraUniqueID
        let isMac = ProcessInfo.processInfo.isiOSAppOnMac
        
        let options = cameras.map { item -> IconSelectionOption in
            let isCurrent: Bool
            if let currentID = currentID, item.device.uniqueID == currentID {
                isCurrent = true
            } else if isMac, let currentDevice = currentDevice,
                      item.device.modelID == currentDevice.modelID,
                      item.device.localizedName == currentDevice.localizedName {
                isCurrent = true
            } else {
                isCurrent = false
            }
            return IconSelectionOption(title: item.title, isSelected: isCurrent) { [weak self] in
                guard let self = self, !isCurrent else { return }
                self.switchCamera(to: item.device.uniqueID)
            }
        }
        
        presentIconSelectionSheet(
            title: NSLocalizedString("camera_picker.sheet.title", comment: ""),
            symbolName: "video.fill",
            options: options
        )
    }

    /// リアルタイムカメラモード中に別のカメラ入力へ切り替える
    private func switchCamera(to cameraUniqueID: String) {
        guard currentMode == .camera, !isConfiguringCaptureSession else { return }
        lightFeedback.impactOccurred()
        
        stopCaptureSession()
        self.captureSession = nil
        self.selectedCameraUniqueID = cameraUniqueID
        if self.isCameraPaused {
            setCameraPaused(false)
        }
        self.multipleObjectTrackingCounter.trackedObjects.removeAll()
        setupCaptureSession()
    }

    /// 基準向きに時計回り90度 × steps の回転を合成した CGImagePropertyOrientation を返す
    private func rotatedOrientation(from base: CGImagePropertyOrientation, clockwiseSteps: Int) -> CGImagePropertyOrientation {
        let steps = ((clockwiseSteps % 4) + 4) % 4
        if steps == 0 { return base }
        let normalCycle: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        if let idx = normalCycle.firstIndex(of: base) {
            return normalCycle[(idx + steps) % 4]
        }
        let mirroredCycle: [CGImagePropertyOrientation] = [.upMirrored, .rightMirrored, .downMirrored, .leftMirrored]
        if let idx = mirroredCycle.firstIndex(of: base) {
            return mirroredCycle[(idx + steps) % 4]
        }
        return base
    }

    /// baseImageOrientation と userRotationSteps を合成して推論・描画の向きへ反映する
    private func applyEffectiveImageOrientation() {
        let effective = rotatedOrientation(from: self.baseImageOrientation, clockwiseSteps: self.userRotationSteps)
        self.videoImageOrientation = effective
        self.multipleObjectTrackingCounter.imageOrientation = effective
        self.updateRotateButtonState()
    }

    /// カメラ入力ごとに安定した保存キーを生成（USBポート差し替えでもモデル名で記憶を維持）
    nonisolated private func cameraRotationStorageKey(for device: AVCaptureDevice) -> String {
        if #available(iOS 17.0, *), device.deviceType == .external {
            return "\(Constants.cameraRotationKeyPrefix)ext_\(device.modelID)|\(device.localizedName)"
        }
        if ProcessInfo.processInfo.isiOSAppOnMac {
            return "\(Constants.cameraRotationKeyPrefix)mac_\(device.modelID)|\(device.localizedName)"
        }
        switch device.position {
        case .back: return "\(Constants.cameraRotationKeyPrefix)builtin_back"
        case .front: return "\(Constants.cameraRotationKeyPrefix)builtin_front"
        default: return "\(Constants.cameraRotationKeyPrefix)\(device.uniqueID)"
        }
    }

    @objc private func tapRotateButton() {
        guard !(isCountingVideo || isCameraCounting) else { return }
        lightFeedback.impactOccurred()
        
        userRotationSteps = (userRotationSteps + 1) % 4
        
        // カメラモード時は選択中カメラ入力ごとに回転設定を永続記憶
        if currentMode == .camera, let key = activeCameraRotationKey {
            UserDefaults.standard.set(userRotationSteps, forKey: key)
        } else if currentMode == .stillImage {
            LastSessionStore.updateStillImageRotation(userRotationSteps)
        } else if currentMode == .movieFile {
            saveCurrentVideoStateIfNeeded()
        }
        
        applyEffectiveImageOrientation()
        
        if currentMode == .stillImage {
            // 静止画モード：新しい向きで即座に再解析・再描画
            processStillImage()
        } else if currentMode == .movieFile {
            // 動画モード：一時停止中なら現フレームを新しい向きで即座に再解析・再描画
            if isVideoPaused, let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                let targetOrientation = self.orientation
                let isLive = (self.countingDisplayMode == .liveCount)
                self.videoOutputQueue.async { [weak self] in
                    guard let self = self else { return }
                    self.multipleObjectTrackingCounter.analyze(pixelBuffer: lastBuffer, orientation: targetOrientation, isStaticAnalysis: true)
                    if isLive {
                        self.multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                    }
                    Task { @MainActor in
                        self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                    }
                }
            }
        } else if currentMode == .camera {
            // カメラモード：一時停止中なら静止中フレームを新しい向きで即座に再解析・再描画
            if isCameraPaused, let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                let targetOrientation = self.orientation
                let isLive = (self.countingDisplayMode == .liveCount)
                self.videoOutputQueue.async { [weak self] in
                    guard let self = self else { return }
                    self.multipleObjectTrackingCounter.analyze(pixelBuffer: lastBuffer, orientation: targetOrientation, isStaticAnalysis: true)
                    if isLive {
                        self.multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                    }
                    Task { @MainActor in
                        self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                    }
                }
            }
        }
    }

    func updateBottomToolbar() {
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        var items: [UIBarButtonItem] = [flexSpace]
        
        // カメラ・動画モード：左から [eye（ライブカウント）] [累積カウント] [結果表示] を固定配置
        if currentMode == .camera || currentMode == .movieFile {
            switch countingDisplayMode {
            case .liveCount:
                liveCountButtonItem.tintColor = .systemPink
                countStartButtonItem.tintColor = .systemBlue
                items.append(liveCountButtonItem)
                items.append(countStartButtonItem)
            case .livePaused:
                liveCountButtonItem.tintColor = .systemBlue
                countStartButtonItem.tintColor = .systemBlue
                items.append(liveCountButtonItem)
                items.append(countStartButtonItem)
            case .cumulativeRunning:
                liveCountButtonItem.tintColor = .systemBlue
                items.append(liveCountButtonItem)
                items.append(countStopButtonItem)
            case .cumulativePaused:
                liveCountButtonItem.tintColor = .systemBlue
                countStartButtonItem.tintColor = .systemBlue
                items.append(liveCountButtonItem)
                items.append(countStartButtonItem)
            }
        }
        // 静止画モードは開いた瞬間にライブカウント（フレーム内全計数）済みのため結果表示ボタンのみ
        
        items.append(self.resultsButtonItem)
        
        self.bottomToolbar.setItems(items, animated: false)
        self.updateRotateButtonState()
    }
    
    private func updateToolbarButtonColors() {
        self.resultsButtonItem.tintColor = self.resultsShadowView.isHidden ? .systemBlue : .systemPink
        self.preferenceButtonItem.tintColor = self.preferenceShadowView.isHidden ? .systemBlue : .systemPink
    }
    
    func showResults() {
        if resultsShadowView.isHidden {
            UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: {
                self.resultsShadowView.isHidden = false
                self.view.layoutIfNeeded()
            })
            updateToolbarButtonColors()
        }
    }
    
    func toggleResults() {
        resultsShadowView.isHidden.toggle()
        savePanelVisibilityForCurrentMode()
        updateToolbarButtonColors()
    }
    
    func switchToCameraMode() {
        currentMode = .camera
        countingDisplayMode = .livePaused
        isCountingVideo = false
        isCameraCounting = false
        self.isCameraPaused = false
        self.pauseBadge?.alpha = 0.0  // モード切替時にバッジを非表示
        self.baseImageOrientation = .up
        self.applyEffectiveImageOrientation()
        restorePanelVisibilityForCurrentMode()
        updateNavigationBar()
        setupCaptureSession()
    }
    
    // 再推論が必要な設定変更時のハンドラ
    @objc private func handleReanalysisSettingsChanged() {
        self.applyCurrentSettings()
        
        // モードごとの再推論許可条件をチェック
        if self.currentMode == .movieFile {
            // 動画：カウント中や再生中は無視
            if self.currentEngineMode == .counting || !self.isVideoPaused { return }
        } else if self.currentMode == .camera {
            // カメラモードは一時停止中のみ対象
            if !self.isCameraPaused { return }
        }
        // 静止画モードは常に許可
        
        guard let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer else { return }
        
        liveUpdateTask?.cancel()
        liveUpdateTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let tracker = self.multipleObjectTrackingCounter
            
            let targetOrientation: UIInterfaceOrientation
            if self.currentMode == .stillImage {
                targetOrientation = self.convertToUIOrientation(self.videoImageOrientation)
            } else {
                targetOrientation = self.orientation
            }
            
            let isLive = (self.countingDisplayMode == .liveCount || self.currentMode == .stillImage)
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                
                // 新しい設定値で再推論を実行
                tracker.analyze(pixelBuffer: lastBuffer, orientation: targetOrientation, isStaticAnalysis: true)
                if isLive {
                    tracker.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                }
                
                Task { @MainActor in
                    self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                }
            }
        }
    }
    
    // 再描画のみで済む設定変更時のハンドラ
    @objc private func handleRedrawSettingsChanged() {
        self.applyCurrentSettings()
        
        // モードごとの再描画許可条件をチェック
        if self.currentMode == .movieFile {
            if self.currentEngineMode == .counting || !self.isVideoPaused { return }
        } else if self.currentMode == .camera {
            if !self.isCameraPaused { return }
        }
        
        guard let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer else { return }
        
        // 推論は行わず、保持している検出結果で再描画
        self.renderAndUpdateUI(pixelBuffer: lastBuffer)
    }
    
    // アイコン更新通知を受けてタイトルを再描画
    @objc private func handleIconUpdate() {
        DispatchQueue.main.async { [weak self] in
            self?.updateTitleView()
        }
    }
    
    // 画像と画面の対角線比率から描画スケールを算出
    nonisolated func getScaledValue(baseValue: CGFloat, imageWidth: CGFloat, screenWidth: CGFloat, minValue: CGFloat) -> CGFloat {
        guard screenWidth > 0 else { return baseValue }
        
        let scaleRatio = imageWidth / screenWidth
        return max(minValue, baseValue * scaleRatio) // 最低値を下回らないようにガード
    }
    
    // MARK: - Actions
    @IBAction func tapPrefButton(_ sender: Any) {
        // アニメーション付きで表示・非表示を切り替え
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: {
            self.preferenceShadowView.isHidden.toggle()
            self.view.layoutIfNeeded() // StackViewのレイアウト変更を即時反映
        })
        savePanelVisibilityForCurrentMode()
        updateToolbarButtonColors()
    }
    
    @IBAction func tapReselectButton(_ sender: Any) {
        tapReselect()
    }
    
    @objc private func tapReselect() {
        doReselect()
    }
    
    @IBAction func tapCountFrameButton(_ sender: Any) {
        multipleObjectTrackingCounter.countFramingObjects(isConfirmed: false)
        showResults()
        
        // 静止画・一時停止中に枠のフラッシュ表示が残らないようリセット
        if self.currentMode == .stillImage || self.isVideoPaused {
            for tracker in self.multipleObjectTrackingCounter.trackedObjects {
                tracker.flashCount = 0
            }
        }
        
        // 停止中も即時再描画
        if self.isVideoPaused, let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
        }
    }
    
    @objc private func tapLiveCountButton() {
        // ライブカウント稼働中 ⇔ 停止中 をトグル（カメラ／動画の再生・停止とは独立）
        if countingDisplayMode == .liveCount {
            countingDisplayMode = .livePaused
            heavyFeedback.impactOccurred()
            heavyFeedback.prepare()
            updateBottomToolbar()
            saveCurrentVideoStateIfNeeded()
            onMovieStateChanged?()
            return
        }
        
        if countingDisplayMode == .livePaused {
            countingDisplayMode = .liveCount
            lightFeedback.impactOccurred()
            lightFeedback.prepare()
            if let lastBuffer = multipleObjectTrackingCounter.newPixelBuffer {
                multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
            updateBottomToolbar()
            saveCurrentVideoStateIfNeeded()
            onMovieStateChanged?()
            return
        }
        
        // 累積カウント実行中に直接押された場合は、まず安全に停止して確認ダイアログへ
        if countingDisplayMode == .cumulativeRunning {
            tapCountStopButton(self)
        }
        
        if multipleObjectTrackingCounter.totalCount > 0 {
            presentIconSelectionSheet(
                title: NSLocalizedString("analysis.live_count_return.title", comment: ""),
                message: NSLocalizedString("analysis.live_count_return.message", comment: ""),
                symbolName: "eye",
                options: [
                    IconSelectionOption(
                        title: NSLocalizedString("analysis.live_count_return.action", comment: ""),
                        isDestructive: true
                    ) { [weak self] in
                        self?.enterLiveCountMode()
                    }
                ]
            )
        } else {
            enterLiveCountMode()
        }
    }

    /// 累積カウントをリセットしてライブカウントモードへ復帰する（映像の再生／停止状態は維持）
    private func enterLiveCountMode() {
        self.isCountingVideo = false
        self.isCameraCounting = false
        self.hasCompletedVideo = false
        if self.currentEngineMode == .counting {
            self.switchAnalysisEngine(to: .preview)
        }
        
        self.multipleObjectTrackingCounter.resetToLiveCount()
        self.countingDisplayMode = .liveCount
        
        if (currentMode == .camera && isCameraPaused) || (currentMode == .movieFile && isVideoPaused) {
            if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                self.multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
        }
        
        self.updateResultsView(
            objectCounter: self.multipleObjectTrackingCounter.objectCounter,
            totalCount: self.multipleObjectTrackingCounter.totalCount,
            objectLabels: self.multipleObjectTrackingCounter.objectLabels
        )
        self.updateAlertBorderVisual()
        self.updateBottomToolbar()
        self.updateMovieControlUI()
        self.saveCurrentVideoStateIfNeeded()
        self.onMovieStateChanged?()
    }

    private func isVideoAtEnd() -> Bool {
        guard let player = player, let item = player.currentItem else { return false }
        let currentTime = CMTimeGetSeconds(player.currentTime())
        let duration = CMTimeGetSeconds(item.duration)
        return !duration.isNaN && !currentTime.isNaN && duration > 0 && currentTime >= duration - 0.1
    }

    private func isVideoPastStart() -> Bool {
        guard currentMode == .movieFile else { return false }
        let currentSeconds: Double
        if currentEngineMode == .counting {
            currentSeconds = CMTimeGetSeconds(self.lastProcessedTime)
        } else if let player = player {
            currentSeconds = CMTimeGetSeconds(player.currentTime())
        } else {
            currentSeconds = 0
        }
        return currentSeconds.isFinite && !currentSeconds.isNaN && currentSeconds > 0.05
    }

    /// 動画末尾からカウントをリセット＋先頭巻き戻し＋連続カウントを一括開始する
    private func restartVideoCountFromBeginning() {
        guard currentMode == .movieFile, let player = player else { return }
        self.isCountingVideo = false
        self.hasCompletedVideo = false
        self.countingDisplayMode = .livePaused
        self.multipleObjectTrackingCounter.resetToLiveCount()
        self.multipleObjectTrackingCounter.trackedObjects.removeAll()
        
        self.updateResultsView(
            objectCounter: self.multipleObjectTrackingCounter.objectCounter,
            totalCount: self.multipleObjectTrackingCounter.totalCount,
            objectLabels: self.multipleObjectTrackingCounter.objectLabels
        )
        self.updateAlertBorderVisual()
        
        self.lastProcessedTime = .zero
        self.timeSlider.value = 0
        self.updateTimeLabel(seconds: 0)
        self.isSyncingPlayer = true
        
        player.pause()
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isSyncingPlayer = false
                self.countingDisplayMode = .cumulativeRunning
                self.isCountingVideo = true
                if self.enableEdgeFrameCount {
                    self.multipleObjectTrackingCounter.startCount()
                } else {
                    self.multipleObjectTrackingCounter.resumeCount()
                }
                self.switchAnalysisEngine(to: .counting, startTimeOverride: .zero)
                self.onMovieStateChanged?()
                self.updateBottomToolbar()
            }
        }
    }

    @IBAction func tapCountStartButton(_ sender: Any) {
        if currentMode == .movieFile && isVideoAtEnd() {
            let hasCount = multipleObjectTrackingCounter.totalCount > 0
            let messageKey = hasCount
                ? "analysis.restart_from_start.message_with_count"
                : "analysis.restart_from_start.message_empty"
            presentIconSelectionSheet(
                title: NSLocalizedString("analysis.restart_from_start.title", comment: ""),
                message: NSLocalizedString(messageKey, comment: ""),
                symbolName: "memories.badge.plus",
                options: [
                    IconSelectionOption(
                        title: NSLocalizedString("analysis.restart_from_start.action", comment: ""),
                        isDestructive: hasCount
                    ) { [weak self] in
                        self?.restartVideoCountFromBeginning()
                    }
                ]
            )
            return
        }
        let isResumingFromPause = (self.countingDisplayMode == .cumulativePaused)
        
        if !isResumingFromPause {
            // ライブカウントから新規に累積カウントを開始する場合は一度リセットしてからフレームカウント開始
            self.multipleObjectTrackingCounter.clearCountDataOnly()
        }
        
        self.countingDisplayMode = .cumulativeRunning
        
        if currentMode == .movieFile {
            self.isCountingVideo = true
            if self.enableEdgeFrameCount {
                self.multipleObjectTrackingCounter.startCount()
            } else {
                self.multipleObjectTrackingCounter.resumeCount()
            }
            self.switchAnalysisEngine(to: .counting)
        } else if currentMode == .camera {
            self.isCameraCounting = true
            if self.enableEdgeFrameCount {
                self.multipleObjectTrackingCounter.startCount()
            } else {
                self.multipleObjectTrackingCounter.resumeCount()
            }
        }
        
        self.onMovieStateChanged?()
        self.updateBottomToolbar()
    }
    
    @IBAction func tapCountStopButton(_ sender: Any) {
        // 設定「開始・終了時の画面内カウント」に応じて終了時フレームカウントを切り替え
        if self.enableEdgeFrameCount {
            self.multipleObjectTrackingCounter.finalizeCountImmediately()
        } else {
            self.multipleObjectTrackingCounter.pauseCount()
        }
        
        if currentMode == .movieFile {
            self.isCountingVideo = false
            self.switchAnalysisEngine(to: .preview)
        } else {
            self.isCountingVideo = false
            self.isCameraCounting = false
        }
        
        self.countingDisplayMode = .cumulativePaused
        self.analysisEndDate = Date()
        
        // 停止確定後の最終フレームとカウント結果を画面へ即時反映
        if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
        }
        
        self.onMovieStateChanged?()
        self.updateBottomToolbar()
        self.saveCurrentVideoStateIfNeeded()
    }
    
    @IBAction func tapResultsButton(_ sender: Any) {
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: {
            self.resultsShadowView.isHidden.toggle()
            self.view.layoutIfNeeded()
        })
        savePanelVisibilityForCurrentMode()
        updateToolbarButtonColors()
    }
    
    @IBAction func tapPlayButton(_ sender: Any) {
        guard currentMode == .movieFile, let player = player else { return }
        
        // 動画を再生
        player.play()
        self.isVideoPaused = false
        
        updateMovieControlUI()
        self.onMovieStateChanged?()
    }
    
    @IBAction func tapPauseButton(_ sender: Any) {
        guard currentMode == .movieFile, let player = player else { return }
        
        // 動画を一時停止
        player.pause()
        self.isVideoPaused = true
        
        updateMovieControlUI()
        self.saveCurrentVideoStateIfNeeded()
        self.onMovieStateChanged?()
    }
    
    @IBAction func tapSaveButton(_ sender: Any) {
        let alert = UIAlertController(
            title: NSLocalizedString("analysis.save.title", comment: ""),
            message: NSLocalizedString("analysis.save.message", comment: ""),
            preferredStyle: .alert
        )
        let logDate = self.analysisEndDate ?? Date()
        
        alert.addTextField { textField in
            textField.text = self.generateDefaultTitle()
            textField.placeholder = NSLocalizedString("analysis.save.placeholder", comment: "")
        }
        
        let saveAction = UIAlertAction(title: NSLocalizedString("common.save", comment: ""), style: .default) { [weak self] _ in
            guard let self = self,
                  let title = alert.textFields?.first?.text, !title.isEmpty else { return }
            
            let newLog = ResultsLog(
                title: title,
                date: logDate,
                type: self.currentMode,
                modelID: self.currentLoadedModelName,
                result: self.multipleObjectTrackingCounter.objectCounter,
                objectLabels: self.multipleObjectTrackingCounter.objectLabels,
                totalCount: self.multipleObjectTrackingCounter.totalCount
            )
            
            self.saveToUserDefaults(log: newLog)
            self.hasCompletedVideo = false
            self.saveCurrentVideoStateIfNeeded()
            self.onMovieStateChanged?()
            updateToolbarButtonColors()
        }
        
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel)
        alert.addAction(saveAction)
        alert.addAction(cancelAction)
        present(alert, animated: true)
    }
    

    
    // MARK: - Video Control Actions
    
    @IBAction func tapForwardButton(_ sender: Any) {
        guard let player = player else { return }
        
        player.pause()
        self.isVideoPaused = true
        updateMovieControlUI()
        
        // 1フレーム進める
        let frameDuration = 1.0 / Double(self.frameRate)
        let targetTime = CMTimeAdd(player.currentTime(), CMTime(seconds: frameDuration, preferredTimescale: 600))
        player.seek(to: targetTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }
    
    @IBAction func tapBackwardButton(_ sender: Any) {
        guard let player = player else { return }
        
        player.pause()
        self.isVideoPaused = true
        updateMovieControlUI()
        
        // 1フレーム戻す
        let frameDuration = 1.0 / Double(self.frameRate)
        let targetTime = CMTimeAdd(player.currentTime(), CMTime(seconds: -frameDuration, preferredTimescale: 600))
        player.seek(to: targetTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }
    
    @IBAction func tapFastForwardButton(_ sender: Any) {
        guard let player = player else { return }
        
        self.isVideoPaused = false
        // 早送り（2倍速 / 5倍速）切替
        if player.rate == 2.0 {
            player.rate = 5.0
        } else {
            player.rate = 2.0
        }
        updateMovieControlUI()
    }
    
    @IBAction func tapFastBackwardButton(_ sender: Any) {
        guard let player = player else { return }
        
        self.isVideoPaused = false
        // 巻き戻し（2倍速 / 5倍速）切替
        if player.rate == -2.0 {
            player.rate = -5.0
        } else {
            player.rate = -2.0
        }
        updateMovieControlUI()
    }
    
    @IBAction func tapBackwardEndButton(_ sender: Any) {
        guard let player = player else { return }
        player.pause()
        self.isVideoPaused = true
        updateMovieControlUI()
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        updateMovieControlUI()
    }
    
    /// カウントリセットを実行する（rewindVideo == true の場合は動画も先頭へ巻き戻す）
    private func performCountReset(rewindVideo: Bool) {
        if self.currentMode == .camera || self.currentMode == .movieFile {
            if self.countingDisplayMode == .cumulativeRunning || self.countingDisplayMode == .cumulativePaused {
                // 累積カウント中・一時停止中からのリセットは、ライブカウントをオンにせず待機状態（オフ）へ戻す
                self.isCountingVideo = false
                self.isCameraCounting = false
                self.hasCompletedVideo = false
                if self.currentEngineMode == .counting {
                    self.switchAnalysisEngine(to: .preview)
                }
                self.countingDisplayMode = .livePaused
                self.multipleObjectTrackingCounter.resetToLiveCount()
            } else {
                // ライブカウント停止中・ライブカウント中：追跡対象を維持したままカウント値のみリセット
                self.multipleObjectTrackingCounter.clearCountDataOnly()
            }
        } else {
            // 静止画モード：追跡対象を維持したままカウント値のみリセット
            self.multipleObjectTrackingCounter.clearCountDataOnly()
        }
        
        if rewindVideo && self.currentMode == .movieFile, let player = self.player {
            player.pause()
            self.isVideoPaused = true
            self.multipleObjectTrackingCounter.trackedObjects.removeAll()
            self.lastProcessedTime = .zero
            self.timeSlider.value = 0
            self.updateTimeLabel(seconds: 0)
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateMovieControlUI()
                    self?.saveCurrentVideoStateIfNeeded()
                }
            }
        } else if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
        }
        
        self.updateResultsView(
            objectCounter: self.multipleObjectTrackingCounter.objectCounter,
            totalCount: self.multipleObjectTrackingCounter.totalCount,
            objectLabels: self.multipleObjectTrackingCounter.objectLabels
        )
        self.updateAlertBorderVisual()
        self.updateBottomToolbar()
        self.updateMovieControlUI()
        self.saveCurrentVideoStateIfNeeded()
        self.onMovieStateChanged?()
    }

    @IBAction func tapCountResetButton(_ sender: Any) {
        if currentMode == .movieFile && isVideoPastStart() {
            presentIconSelectionSheet(
                title: NSLocalizedString("common.reset", comment: ""),
                message: NSLocalizedString("analysis.clear.video_message", comment: ""),
                symbolName: "arrow.counterclockwise",
                options: [
                    IconSelectionOption(
                        title: NSLocalizedString("analysis.clear.reset_and_rewind", comment: ""),
                        isDestructive: true
                    ) { [weak self] in
                        self?.performCountReset(rewindVideo: true)
                    },
                    IconSelectionOption(
                        title: NSLocalizedString("analysis.clear.reset_only", comment: ""),
                        isDestructive: true
                    ) { [weak self] in
                        self?.performCountReset(rewindVideo: false)
                    }
                ]
            )
            return
        }
        
        presentIconSelectionSheet(
            title: NSLocalizedString("common.reset", comment: ""),
            message: NSLocalizedString("analysis.clear.message", comment: ""),
            symbolName: "arrow.counterclockwise",
            options: [
                IconSelectionOption(
                    title: NSLocalizedString("analysis.clear.action", comment: ""),
                    isDestructive: true
                ) { [weak self] in
                    self?.performCountReset(rewindVideo: false)
                }
            ]
        )
    }
    
    func updateMovieControlUI() {
        guard currentMode == .movieFile else { return }
        
        // 一時停止中なら Playボタンを表示、Pauseボタンを隠す
        playButton.isHidden = !self.isVideoPaused
        pauseButton.isHidden = self.isVideoPaused
        
        if let player = player, let item = player.currentItem {
            let currentTime = CMTimeGetSeconds(player.currentTime())
            let duration = CMTimeGetSeconds(item.duration)
            
            // 現在地が「先頭」か「末尾」かを判定
            let isAtStart = currentTime <= 0.01
            let isAtEnd = !duration.isNaN && !currentTime.isNaN && currentTime >= duration - 0.1
            
            // 1. 先頭位置では戻る系ボタンを無効化
            let canGoBack = !isAtStart
            backwardButton.isEnabled = canGoBack
            fastBackwardButton.isEnabled = canGoBack
            backwardEndButton.isEnabled = canGoBack
            
            // 2. 末尾位置では進む系ボタンを無効化
            let canGoForward = !isAtEnd
            playButton.isEnabled = canGoForward
            forwardButton.isEnabled = canGoForward
            fastForwardButton.isEnabled = canGoForward
            
            // 3. 倍速テキスト（x2, x5）の表示リセット
            fastForwardButton.setTitle("", for: .normal)
            fastBackwardButton.setTitle("", for: .normal)
            fastForwardButton.tintColor = nil    // 標準色に戻す
            fastBackwardButton.tintColor = nil   // 標準色に戻す
            
            // 4. プレイヤーの状態に応じて、値（rate）を直接ラベルに代入する
            let rate = player.rate
            if rate > 1.0 {
                fastForwardButton.setTitle("x\(Int(rate))", for: .normal)
                fastForwardButton.tintColor = .systemPink // 早送り中の強調色
            } else if rate < 0.0 {
                fastBackwardButton.setTitle("x\(Int(abs(rate)))", for: .normal)
                fastBackwardButton.tintColor = .systemPink // 巻き戻し中の強調色
            }
        }
    }
    
    private func setMovieControlsVisibility(isCounting: Bool) {
        DispatchQueue.main.async {
            if isCounting {
                // 非表示アニメーション（下方移動＋フェードアウト）
                UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseIn, animations: {
                    self.movieButtonsStackView.transform = CGAffineTransform(translationX: 0, y: 15)
                    self.movieButtonsStackView.alpha = 0.0
                    self.movieButtonsStackView.isHidden = true
                })
            } else {
                // 表示アニメーション（元の位置へ戻しつつフェードイン）
                self.movieButtonsStackView.isHidden = false
                UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut, animations: {
                    self.movieButtonsStackView.transform = .identity // ズレをリセット
                    self.movieButtonsStackView.alpha = 1.0
                })
            }
        }
    }
    
    // MARK: - シークバーのアクション
    @IBAction func timeSliderTouchDown(_ sender: Any) {
        if self.isCountingVideo {
            // ストップボタンを押したのと同じ処理を走らせる（自動でプレビューモードに戻る）
            self.tapCountStopButton(self)
        }
        isSliderDragging = true
        player?.pause()
        self.isVideoPaused = true
        updateMovieControlUI()
    }
    
    @IBAction func timeSliderVlueChanged(_ sender: UISlider) {
        // ラベルやUIは、スライダーの動きに合わせて滑らかに更新する
        updateTimeLabel(seconds: Double(sender.value))
        updateMovieControlUI()
        
        // 前回のシーク処理中は重複要求をスキップ
        guard !isSeeking, let player = player else { return }
        
        // シーク中フラグをセット
        isSeeking = true
        let time = CMTime(seconds: Double(sender.value), preferredTimescale: 600)
        
        // 完了ハンドラ付き非同期シークを実行
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            // 完了後にロック解除
            self?.isSeeking = false
        }
    }
    
    @IBAction func timeSliderTouchUp(_ sender: UISlider) {
        isSliderDragging = false
        
        // スライダー操作終了時に最終位置へ正確にシーク
        let time = CMTime(seconds: Double(sender.value), preferredTimescale: 600)
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            self?.isSeeking = false
            self?.saveCurrentVideoStateIfNeeded()
        }
    }
    
    // MARK: - preference
    private func setupPreferenceConnection() {
        for childVC in self.children {
            var targetVC: PreferenceTableViewController?
            
            if let prefVC = childVC as? PreferenceTableViewController {
                targetVC = prefVC
            } else if let navVC = childVC as? UINavigationController,
                      let prefVC = navVC.topViewController as? PreferenceTableViewController {
                targetVC = prefVC
            }
            
            if let prefVC = targetVC {
                prefVC.onSettingsChanged = { [weak self] in
                    self?.applyCurrentSettings()
                }
                break
            }
        }
    }
    
    private func applyCurrentSettings() {
        let defaults = UserDefaults.standard
        
        let accuracy = defaults.float(forKey: Constants.accuracyKey)
        let overlap = defaults.float(forKey: Constants.overlapKey)
        let feedback = defaults.bool(forKey: Constants.feedbackKey)
        let lineMode = defaults.integer(forKey: Constants.lineModeKey)
        
        self.frameInterval = defaults.integer(forKey: Constants.frameIntervalKey)
        self.frameLineWidth = CGFloat(defaults.integer(forKey: Constants.boxWidthKey))
        self.labelFontSize = CGFloat(defaults.integer(forKey: Constants.fontSizeKey))
        
        self.showTotalCount = defaults.bool(forKey: Constants.showTotalKey)
        self.resultsViewController?.setShowTotal(self.showTotalCount)
        
        self.showAllLabels = defaults.bool(forKey: Constants.showAllLabelsKey)
        self.showCountingLine = defaults.bool(forKey: Constants.showCountingLineKey)
        self.showConfidenceScore = defaults.bool(forKey: Constants.showConfidenceScoreKey)
        self.enableAlertBorder = defaults.object(forKey: Constants.alertBorderKey) as? Bool ?? Constants.defaultAlertBorder
        self.enableEdgeFrameCount = defaults.object(forKey: Constants.edgeFrameCountKey) as? Bool ?? Constants.defaultEdgeFrameCount
        self.updateAlertBorderVisual()
        self.syncSafeRenderSettings()
        
        let alpha = defaults.float(forKey: Constants.transparencyKey)
        if !workspaceView.isDocked(preferenceShadowView) {
            self.preferenceContainerView.alpha = CGFloat(alpha)
        }
        if !workspaceView.isDocked(resultsShadowView) {
            self.resultsOuterView.alpha = CGFloat(alpha)
        }
        
        self.multipleObjectTrackingCounter.updateSettings(accuracy: accuracy, overlap: overlap, feedback: feedback, lineMode: lineMode)
        
        // デフォルトモデルIDをModelManagerから取得
        let safeDefaultModel = ModelManager.shared.models.first?.id ?? ""
        let selectedModelName = defaults.string(forKey: Constants.selectedModelKey) ?? safeDefaultModel
        
        // 未ロード状態からの選択でもモデル読み込みを実行
        if selectedModelName != self.currentLoadedModelName {
            self.debugLog("モデル変更: \(self.currentLoadedModelName) -> \(selectedModelName)")
            self.setupModel()
            self.updateTitleView()
        }
        
        if self.isVideoPaused && self.currentEngineMode != .counting {
            if let lastPixelBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastPixelBuffer)
            }
        }
    }
    
    // MARK: - Common Analysis Core
    func processFrame(pixelBuffer: CVPixelBuffer) {
        multipleObjectTrackingCounter.analyze(pixelBuffer: pixelBuffer, orientation: self.orientation)
        if self.countingDisplayMode == .liveCount {
            multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: true)
        }
        renderAndUpdateUI(pixelBuffer: pixelBuffer)
    }
    
    func renderAndUpdateUI(pixelBuffer: CVPixelBuffer) {
        // 非同期処理前に描画設定のスナップショットを取得
        let currentCounter = self.multipleObjectTrackingCounter.objectCounter
        let currentTotal = self.multipleObjectTrackingCounter.totalCount
        let currentLabels = self.multipleObjectTrackingCounter.objectLabels

        // スナップショット設定を渡して検出枠を描画
        guard let drawnImage = drawBox(
            pixelBuffer: pixelBuffer,
            objects: multipleObjectTrackingCounter.trackedObjects,
            ciContext: self.ciContext,
            orientation: self.videoImageOrientation,
            lineWidth: self.frameLineWidth,
            fontSize: self.labelFontSize,
            showLine: self.showCountingLine,
            tracker: self.multipleObjectTrackingCounter,
            isDragging: self.lineDragTarget != .none,
            screenSize: self.currentDisplaySize,
            showConfidence: self.showConfidenceScore,
            zoomScale: self.safeZoom.scale
        ) else { return }
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.displayView.image = drawnImage
            self.updateResultsView(objectCounter: currentCounter, totalCount: currentTotal, objectLabels: currentLabels)
            self.updateAlertBorderVisual()
        }
    }
    
    // MARK: - Engine Switcher (ハイブリッドエンジン)
    
    func switchAnalysisEngine(to mode: AnalysisEngineMode, startTimeOverride: CMTime? = nil) {
        self.currentEngineMode = mode
        
        switch mode {
        case .preview:
            backgroundAnalysisTask?.cancel()
            backgroundAnalysisTask = nil
            
            if let player = player {
                self.isSyncingPlayer = true // シーク同期開始
                
                player.seek(to: self.lastProcessedTime, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                    // シーク完了後のコールバック
                    self.isSyncingPlayer = false // シーク同期終了
                }
            }
            setMovieControlsVisibility(isCounting: false)
            self.isVideoPaused = true
            updateMovieControlUI()
            
        case .counting:
            player?.pause()
            self.isVideoPaused = true
            updateMovieControlUI()
            setMovieControlsVisibility(isCounting: true)
            
            guard let player = player, let asset = player.currentItem?.asset else { return }
            let currentTime = startTimeOverride ?? player.currentTime()
            
            Task {
                do {
                    let duration = try await asset.load(.duration)
                    self.startAssetReaderPipeline(asset: asset, startTime: currentTime, totalDuration: duration)
                } catch {
                    self.debugLog("動画長取得エラー: \(error)")
                }
            }
        }
    }
    
    private func startAssetReaderPipeline(asset: AVAsset, startTime: CMTime, totalDuration: CMTime) {
        backgroundAnalysisTask?.cancel()
        self.lastProcessedTime = startTime
        
        // バックグラウンド処理前にUI設定をキャプチャ
        let interval = self.frameInterval
        let currentOrientation = self.orientation
        let tracker = self.multipleObjectTrackingCounter
        
        let currentContext = self.ciContext!
        let currentVideoOrientation = self.videoImageOrientation
        self.syncSafeRenderSettings()
        
        backgroundAnalysisTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            
            do {
                guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { return }
                
                let reader = try AVAssetReader(asset: asset)
                let timeRange = CMTimeRange(start: startTime, duration: CMTimeSubtract(totalDuration, startTime))
                reader.timeRange = timeRange
                
                let outputSettings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
                let trackOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: outputSettings)
                trackOutput.alwaysCopiesSampleData = false
                
                guard reader.canAdd(trackOutput) else { return }
                reader.add(trackOutput)
                reader.startReading()
                
                var frameCount = 0
                var shouldContinue = true
                
                while reader.status == .reading && shouldContinue {
                    autoreleasepool {
                        if Task.isCancelled {
                            reader.cancelReading()
                            shouldContinue = false
                            return
                        }
                        
                        if let sampleBuffer = trackOutput.copyNextSampleBuffer() {
                            frameCount += 1
                            
                            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                            let currentSeconds = CMTimeGetSeconds(presentationTime)
                            
                            if frameCount % (interval + 1) == 0 {
                                if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                                    
                                    // 1. バックグラウンドでAI推論を実行
                                    tracker.analyze(pixelBuffer: pixelBuffer, orientation: currentOrientation)
                                    
                                    let currentObjects = tracker.trackedObjects
                                    let currentCounter = tracker.objectCounter
                                    let currentTotal = tracker.totalCount
                                    let currentLabels = tracker.objectLabels
                                    let latestZoom = self.safeZoom.scale
                                    let latestRender = self.safeRenderSettings.snapshot()
                                    // 2. 検出結果を描画
                                    let drawnImage = self.drawBox(
                                        pixelBuffer: pixelBuffer,
                                        objects: currentObjects,
                                        ciContext: currentContext,
                                        orientation: currentVideoOrientation,
                                        lineWidth: latestRender.lineWidth,
                                        fontSize: latestRender.fontSize,
                                        showLine: latestRender.showLine,
                                        tracker: tracker,
                                        isDragging: false,
                                        screenSize: latestRender.screenSize,
                                        showConfidence: latestRender.showConfidence,
                                        zoomScale: latestZoom
                                    )
                                    
                                    // 3. 描画画像とカウント結果をメインスレッドへ反映
                                    Task { @MainActor [weak self] in
                                        guard let self = self else { return }
                                        
                                        self.lastProcessedTime = presentationTime
                                        if !currentSeconds.isNaN {
                                            self.timeSlider.value = Float(currentSeconds)
                                            self.updateTimeLabel(seconds: currentSeconds)
                                        }
                                        if let image = drawnImage {
                                            self.displayView.image = image
                                        }
                                        self.updateResultsView(objectCounter: currentCounter, totalCount: currentTotal, objectLabels: currentLabels)
                                        self.updateAlertBorderVisual()
                                    }
                                }
                            }
                        } else {
                            shouldContinue = false
                        }
                    }
                }
                
                if reader.status == .completed && !Task.isCancelled {
                    // 動画末尾到達時：設定に応じて終了時フレームカウントを実行（tapCountStopButton 内で一元処理）
                    await MainActor.run {
                        self.hasCompletedVideo = true
                        self.tapCountStopButton(self)
                    }
                }
                
            } catch {
                Task { @MainActor in
                    self.debugLog("AssetReaderエラー: \(error)")
                }
            }
        }
    }
}

// MARK: - Camera Logic
extension AnalysisViewController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func setupCaptureSession() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureOrStartCaptureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self, granted, self.isViewVisible, self.currentMode == .camera else { return }
                    self.configureOrStartCaptureSession()
                }
            }
        case .denied, .restricted:
            self.debugLog("カメラ権限が許可されていません")
        @unknown default:
            break
        }
    }
    
    private func configureOrStartCaptureSession() {
        let targetOrientation = self.orientation
        
        if let existingSession = self.captureSession {
            Self.cameraSessionQueue.async { [weak self] in
                self?.applyVideoOrientation(targetOrientation, to: existingSession)
                if !existingSession.isRunning {
                    existingSession.startRunning()
                }
            }
            return
        }
        
        guard !isConfiguringCaptureSession else { return }
        isConfiguringCaptureSession = true
        let outputQueue = self.videoOutputQueue
        let requestedCameraID = self.selectedCameraUniqueID
        
        Self.cameraSessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            let device: AVCaptureDevice?
            if let cameraID = requestedCameraID, let specificDevice = AVCaptureDevice(uniqueID: cameraID) {
                device = specificDevice
            } else {
                device = AVCaptureDevice.default(for: .video)
            }
            
            guard let device = device else {
                DispatchQueue.main.async { self.isConfiguringCaptureSession = false }
                self.debugLog("カメラデバイスが見つかりません")
                return
            }
            
            let input: AVCaptureDeviceInput
            do {
                input = try AVCaptureDeviceInput(device: device)
            } catch {
                DispatchQueue.main.async { self.isConfiguringCaptureSession = false }
                self.debugLog("カメラ入力の作成エラー: \(error)")
                return
            }
            
            let session = AVCaptureSession()
            session.beginConfiguration()
            
            if session.canAddInput(input) {
                session.addInput(input)
            }
            
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
            output.setSampleBufferDelegate(self, queue: outputQueue)
            
            if session.canAddOutput(output) {
                session.addOutput(output)
            }
            
            self.applyVideoOrientation(targetOrientation, to: session)
            session.commitConfiguration()
            
            let rotationStorageKey = self.cameraRotationStorageKey(for: device)
            let savedRotationSteps = ((UserDefaults.standard.integer(forKey: rotationStorageKey) % 4) + 4) % 4
            LastSessionStore.saveLastCamera(device: device)
            
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.captureSession = session
                self.activeCameraRotationKey = rotationStorageKey
                self.baseImageOrientation = .up
                self.userRotationSteps = savedRotationSteps
                self.applyEffectiveImageOrientation()
                self.isConfiguringCaptureSession = false
                
                guard self.isViewVisible, self.currentMode == .camera else { return }
                let latestOrientation = self.orientation
                Self.cameraSessionQueue.async { [weak self] in
                    self?.applyVideoOrientation(latestOrientation, to: session)
                    if !session.isRunning {
                        session.startRunning()
                    }
                }
            }
        }
    }
    
    private func stopCaptureSession() {
        let session = self.captureSession
        Self.cameraSessionQueue.async {
            if let session = session, session.isRunning {
                session.stopRunning()
            }
        }
    }
    
    private func restartCaptureSessionIfNeeded() {
        guard currentMode == .camera, isViewVisible else { return }
        if let session = self.captureSession {
            let targetOrientation = self.orientation
            Self.cameraSessionQueue.async { [weak self] in
                self?.applyVideoOrientation(targetOrientation, to: session)
                if !session.isRunning {
                    session.startRunning()
                }
            }
        } else {
            setupCaptureSession()
        }
    }
    
    @objc private func handleCaptureSessionInterruptionEnded() {
        restartCaptureSessionIfNeeded()
    }
    
    @objc private func handleCaptureSessionRuntimeError(_ notification: Notification) {
        guard currentMode == .camera, isViewVisible else { return }
        if let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError {
            self.debugLog("カメラセッションエラー: \(error)")
            if error.code == .mediaServicesWereReset {
                self.captureSession = nil
                setupCaptureSession()
                return
            }
        }
        restartCaptureSessionIfNeeded()
    }
    
    @objc private func handleAppDidBecomeActive() {
        restartCaptureSessionIfNeeded()
    }

    @objc private func handleAppWillResignOrBackground() {
        saveCurrentVideoStateIfNeeded()
    }

    /// 外部カメラが解析中に接続された場合、カメラ切替ボタンの表示状態を更新する
    @objc private func handleCameraDeviceConnected(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.currentMode == .camera else { return }
            self.updateNavigationBar()
        }
    }

    /// 外部カメラが解析中に抜かれた場合、内蔵カメラへ安全にフォールバックする
    @objc private func handleCameraDeviceDisconnected(_ notification: Notification) {
        guard let disconnectedDevice = notification.object as? AVCaptureDevice else { return }
        let disconnectedID = disconnectedDevice.uniqueID
        let disconnectedName = disconnectedDevice.localizedName
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.currentMode == .camera else { return }
            self.updateNavigationBar()
            
            let activeInputDevice = (self.captureSession?.inputs.first as? AVCaptureDeviceInput)?.device
            let matchesActive = (activeInputDevice?.uniqueID == disconnectedID)
                || (self.selectedCameraUniqueID == disconnectedID)
            guard matchesActive else { return }
            
            self.debugLog("使用中のカメラが切断されました: \(disconnectedName)")
            self.stopCaptureSession()
            self.captureSession = nil
            self.selectedCameraUniqueID = nil
            
            let hasFallback = (AVCaptureDevice.default(for: .video) != nil)
            if hasFallback && self.isViewVisible {
                self.setupCaptureSession()
            }
            
            guard self.isViewVisible else { return }
            let messageKey = hasFallback
                ? "camera.external_disconnected.fallback_message"
                : "camera.external_disconnected.no_fallback_message"
            let alert = UIAlertController(
                title: NSLocalizedString("camera.external_disconnected.title", comment: ""),
                message: NSLocalizedString(messageKey, comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.ok", comment: ""), style: .default))
            self.present(alert, animated: true)
        }
    }
    
    nonisolated private func applyVideoOrientation(_ orientation: UIInterfaceOrientation, to session: AVCaptureSession) {
        guard let connection = session.outputs.first?.connection(with: .video) else { return }
        
        // USB-C 外部カメラの向き補正
        if #available(iOS 17.0, *),
           let inputDevice = (session.inputs.first as? AVCaptureDeviceInput)?.device,
           inputDevice.deviceType == .external {
            let targetAngle: CGFloat
            if ProcessInfo.processInfo.isiOSAppOnMac {
                // Apple Silicon Mac (Designed for iPad) の互換レイヤーでは 90° が正立向き
                targetAngle = 90
            } else {
                // iPadOS 17+ 実機の USB-C 外部カメラは RotationCoordinator の水平角（通常 0°）を使用
                let coordinator = AVCaptureDevice.RotationCoordinator(device: inputDevice, previewLayer: nil)
                targetAngle = coordinator.videoRotationAngleForHorizonLevelCapture
            }
            if connection.isVideoRotationAngleSupported(targetAngle) {
                connection.videoRotationAngle = targetAngle
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = ProcessInfo.processInfo.isiOSAppOnMac ? .portrait : .landscapeRight
            }
            return
        }
        
        guard connection.isVideoOrientationSupported else { return }
        switch orientation {
        case .portrait: connection.videoOrientation = .portrait
        case .landscapeLeft: connection.videoOrientation = .landscapeLeft
        case .landscapeRight: connection.videoOrientation = .landscapeRight
        case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
        default: connection.videoOrientation = .landscapeRight
        }
    }
    
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard currentMode == .camera, !isCountingVideo else { return }
        guard !isCameraPaused else { return }
        
        if frameCounter <= frameInterval {
            frameCounter = frameInterval
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            processFrame(pixelBuffer: pixelBuffer)
        } else {
            frameCounter -= 1
        }
    }
    
    func updateOrientation(to targetOrientation: UIInterfaceOrientation? = nil) {
        if let target = targetOrientation {
            self.orientation = target
        } else {
            let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            self.orientation = windowScene?.interfaceOrientation ?? .landscapeRight
        }
        
        guard let session = self.captureSession else { return }
        let currentOrientation = self.orientation
        Self.cameraSessionQueue.async { [weak self] in
            self?.applyVideoOrientation(currentOrientation, to: session)
        }
    }
}

// MARK: - Video File Logic (AVPlayer版)
extension AnalysisViewController {
    
    private func doReselect() {
        let isMovie = (self.currentMode == .movieFile)
        self.openFilePicker(isMovie: isMovie)
    }
    
    // 解析と動画再生を一時停止
    private func suspendCurrentMedia() {
        // カウント中ならストップ（エンジンをプレビューに戻す）
        if self.isCountingVideo {
            self.tapCountStopButton(self)
        }
        // 再生中なら一時停止
        if !self.isVideoPaused {
            self.tapPauseButton(self)
        }
    }

    private func cleanupCurrentMedia() {
        self.multipleObjectTrackingCounter.pauseCount()
        self.isCountingVideo = false
        self.isCameraCounting = false
        self.isCameraPaused = false
        self.pauseBadge?.alpha = 0.0
        
        // 解析エンジンと状態フラグを初期状態へリセット
        self.currentEngineMode = .preview
        self.isSyncingPlayer = false
        self.isProcessingPreviewFrame = false
        self.isSeeking = false
        self.hasCompletedVideo = false
        
        self.updateBottomToolbar()
        self.updateMovieControlUI()
        
        self.backgroundAnalysisTask?.cancel()
        self.backgroundAnalysisTask = nil
        
        self.displayLink?.invalidate()
        self.displayLink = nil
        self.player?.replaceCurrentItem(with: nil)
        self.player = nil
        self.videoOutput = nil
        
        if let oldURL = self.videoURL {
            if !LastSessionStore.isPersistentMediaURL(oldURL) {
                try? FileManager.default.removeItem(at: oldURL)
            }
            self.videoURL = nil
        }
        
        self.inputImage = nil
        self.imageFileName = nil
        self.countingDisplayMode = .livePaused
        self.userRotationSteps = 0
        self.baseImageOrientation = .up
        self.applyEffectiveImageOrientation()
        self.multipleObjectTrackingCounter.resetToLiveCount()
        self.multipleObjectTrackingCounter.trackedObjects.removeAll()
        self.multipleObjectTrackingCounter.resetCount()
        self.displayView.image = nil
        self.updateAlertBorderVisual()
        self.updateResultsView(objectCounter: [:], totalCount: 0, objectLabels: self.multipleObjectTrackingCounter.objectLabels)
        self.updateBottomToolbar()
    }

    private func openFilePicker(isMovie: Bool) {
        presentMediaSourceActionSheet(
            isMovie: isMovie,
            barButtonItem: reselectButton,
            onPhotoLibrary: { [weak self] in
                guard let self = self else { return }
                var config = PHPickerConfiguration()
                config.selectionLimit = 1
                config.filter = isMovie ? .videos : .images
                let picker = PHPickerViewController(configuration: config)
                picker.delegate = self
                self.present(picker, animated: true)
            },
            onFiles: { [weak self] in
                guard let self = self else { return }
                self.pendingDocumentPickerIsMovie = isMovie
                let types: [UTType] = isMovie ? [.movie] : [.image]
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
                picker.delegate = self
                self.present(picker, animated: true)
            }
        )
    }

    /// 動画モードの現在の再生位置・回転・カウント状態を永続保存する
    func saveCurrentVideoStateIfNeeded() {
        guard currentMode == .movieFile, let url = self.videoURL else { return }
        // 動画ファイルが永続領域に存在している場合のみ状態を保存
        guard LastSessionStore.isPersistentMediaURL(url) else { return }
        
        let rawSec: Double
        if currentEngineMode == .counting {
            rawSec = CMTimeGetSeconds(self.lastProcessedTime)
        } else if let player = self.player {
            rawSec = CMTimeGetSeconds(player.currentTime())
        } else {
            rawSec = Double(self.timeSlider?.value ?? 0)
        }
        let safeSec = (rawSec.isFinite && !rawSec.isNaN) ? max(0.0, rawSec) : 0.0
        let modeToSave: CountingDisplayMode = (self.countingDisplayMode == .cumulativeRunning) ? .cumulativePaused : self.countingDisplayMode
        let activeModelID = self.currentLoadedModelName.isEmpty
            ? (UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID)
            : self.currentLoadedModelName
        
        let state = SavedVideoState(
            fileName: url.lastPathComponent,
            currentTime: safeSec,
            userRotationSteps: self.userRotationSteps,
            countingDisplayModeRaw: modeToSave.rawValue,
            objectCounter: self.multipleObjectTrackingCounter.objectCounter,
            objectLabels: self.multipleObjectTrackingCounter.objectLabels,
            modelID: activeModelID,
            hasCompletedVideo: self.hasCompletedVideo,
            analysisEndDate: self.analysisEndDate
        )
        LastSessionStore.saveVideoState(state)
    }

    func setupVideoPlayer(url: URL) {
        self.isCountingVideo = false
        self.isVideoPaused = true
        self.hasCompletedVideo = false
        
        let stateToRestore = self.pendingVideoStateToRestore
        self.pendingVideoStateToRestore = nil
        if stateToRestore != nil {
            self.isSyncingPlayer = true
        }
        
        self.updateBottomToolbar()
        DispatchQueue.main.async { self.updateMovieControlUI() }
        
        let asset = AVAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        
        NotificationCenter.default.addObserver(self, selector: #selector(playerItemDidReachEnd), name: .AVPlayerItemDidPlayToEndTime, object: playerItem)
        
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        videoOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: attributes)
        playerItem.add(videoOutput!)
        
        player = AVPlayer(playerItem: playerItem)
        
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let duration = try await asset.load(.duration)
                self.videoDuration = CMTimeGetSeconds(duration)
                
                var loadedBaseOrientation: CGImagePropertyOrientation = .up
                if let track = try await asset.loadTracks(withMediaType: .video).first {
                    let fps = try await track.load(.nominalFrameRate)
                    self.frameRate = fps > 0 ? fps : 30.0
                    
                    let transform = try await track.load(.preferredTransform)
                    loadedBaseOrientation = self.getVideoOrientation(from: transform)
                }
                
                await MainActor.run {
                    self.baseImageOrientation = loadedBaseOrientation
                    self.timeSlider.maximumValue = Float(self.videoDuration)
                    self.movieLengthLabel.text = self.formatTime(seconds: self.videoDuration)
                    
                    if let saved = stateToRestore {
                        self.userRotationSteps = ((saved.userRotationSteps % 4) + 4) % 4
                        self.applyEffectiveImageOrientation()
                        
                        let activeModelID = self.currentLoadedModelName.isEmpty
                            ? (UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID)
                            : self.currentLoadedModelName
                        
                        if saved.modelID == activeModelID {
                            let restoredMode = CountingDisplayMode(rawValue: saved.countingDisplayModeRaw) ?? .livePaused
                            self.countingDisplayMode = (restoredMode == .cumulativeRunning) ? .cumulativePaused : restoredMode
                            self.hasCompletedVideo = saved.hasCompletedVideo
                            self.analysisEndDate = saved.analysisEndDate
                            self.multipleObjectTrackingCounter.restoreSavedCounts(
                                objectCounter: saved.objectCounter,
                                objectLabels: saved.objectLabels
                            )
                        } else {
                            // モデル変更時はカウント状態のみリセットし、動画と再生位置・回転を維持
                            self.countingDisplayMode = .livePaused
                            self.hasCompletedVideo = false
                            self.analysisEndDate = nil
                            self.multipleObjectTrackingCounter.resetToLiveCount()
                        }
                        
                        self.updateResultsView(
                            objectCounter: self.multipleObjectTrackingCounter.objectCounter,
                            totalCount: self.multipleObjectTrackingCounter.totalCount,
                            objectLabels: self.multipleObjectTrackingCounter.objectLabels
                        )
                        self.updateBottomToolbar()
                        self.onMovieStateChanged?()
                        
                        let maxSeek = max(0.0, self.videoDuration - 0.05)
                        let targetSec = min(max(0.0, saved.currentTime), maxSeek)
                        let targetTime = CMTime(seconds: targetSec, preferredTimescale: 600)
                        self.lastProcessedTime = targetTime
                        self.timeSlider.value = Float(targetSec)
                        self.updateTimeLabel(seconds: targetSec)
                        
                        if targetSec > 0.01, let player = self.player {
                            player.seek(to: targetTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                                DispatchQueue.main.async {
                                    guard let self = self else { return }
                                    self.isSyncingPlayer = false
                                    self.updateMovieControlUI()
                                    self.renderCurrentPausedVideoFrameIfAvailable(at: targetTime)
                                }
                            }
                        } else {
                            self.isSyncingPlayer = false
                            self.updateMovieControlUI()
                            self.renderCurrentPausedVideoFrameIfAvailable(at: .zero)
                        }
                    } else {
                        self.userRotationSteps = 0
                        self.applyEffectiveImageOrientation()
                        self.timeSlider.value = 0
                        self.updateTimeLabel(seconds: 0)
                        self.isSyncingPlayer = false
                        self.updateMovieControlUI()
                    }
                }
            } catch {
                await MainActor.run { self.isSyncingPlayer = false }
                self.debugLog("動画情報取得エラー: \(error)")
            }
        }
        
        displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired))
        displayLink?.add(to: .main, forMode: .common)
    }
    
    /// 復元シーク完了直後に静止フレームを確実に1回推論・描画する（displayLink 待ちによる無描画を防止）
    private func renderCurrentPausedVideoFrameIfAvailable(at time: CMTime) {
        guard currentMode == .movieFile, !isProcessingPreviewFrame, let output = self.videoOutput else { return }
        let queryTime = output.hasNewPixelBuffer(forItemTime: time) ? time : output.itemTime(forHostTime: CACurrentMediaTime())
        guard let pixelBuffer = output.copyPixelBuffer(forItemTime: queryTime, itemTimeForDisplay: nil) else { return }
        
        self.isProcessingPreviewFrame = true
        let currentOrientation = self.orientation
        let tracker = self.multipleObjectTrackingCounter
        let isLive = (self.countingDisplayMode == .liveCount)
        
        Task { @MainActor in
            await Task.detached(priority: .userInitiated) {
                tracker.analyze(pixelBuffer: pixelBuffer, orientation: currentOrientation, isStaticAnalysis: true)
                if isLive {
                    tracker.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
                }
            }.value
            self.renderAndUpdateUI(pixelBuffer: pixelBuffer)
            self.isProcessingPreviewFrame = false
        }
    }

    @objc func displayLinkFired() {
        if self.currentEngineMode == .counting { return }
        if self.isSyncingPlayer { return }
        
        guard let output = videoOutput, let _ = player?.currentItem else { return }
        
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        
        if output.hasNewPixelBuffer(forItemTime: itemTime) {
            let currentSeconds = CMTimeGetSeconds(itemTime)
            
            if currentSeconds <= 0.01 {
                self.multipleObjectTrackingCounter.trackedObjects.removeAll()
                DispatchQueue.main.async {
                    self.updateResultsView(
                        objectCounter: self.multipleObjectTrackingCounter.objectCounter,
                        totalCount: self.multipleObjectTrackingCounter.totalCount,
                        objectLabels: self.multipleObjectTrackingCounter.objectLabels
                    )
                }
            }
            
            if currentSeconds < self.videoDuration - 0.1 {
                if self.hasCompletedVideo {
                    self.hasCompletedVideo = false
                }
            }
            
            if !self.isProcessingPreviewFrame {
                if let pixelBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                    
                    self.isProcessingPreviewFrame = true
                    
                    let currentOrientation = self.orientation
                    let tracker = self.multipleObjectTrackingCounter
                    let isLive = (self.countingDisplayMode == .liveCount)
                    let shouldBuzz = isLive && !self.isVideoPaused && !self.isSliderDragging
                    
                    Task { @MainActor in
                        await Task.detached(priority: .userInitiated) {
                            tracker.analyze(pixelBuffer: pixelBuffer, orientation: currentOrientation)
                            if isLive {
                                tracker.syncLiveCountsFromCurrentFrame(triggerBuzzer: shouldBuzz)
                            }
                        }.value
                        
                        self.renderAndUpdateUI(pixelBuffer: pixelBuffer)
                        self.isProcessingPreviewFrame = false
                    }
                }
            }
            
        } else if self.isVideoPaused {
            let isFlashing = self.multipleObjectTrackingCounter.advanceFlashTimer()
            if isFlashing, let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
        }
        
        if !isSliderDragging {
            let currentSeconds = CMTimeGetSeconds(itemTime)
            if !currentSeconds.isNaN {
                timeSlider.value = Float(currentSeconds)
                updateTimeLabel(seconds: currentSeconds)
                updateMovieControlUI()
            }
        }
    }
    
    @objc func playerItemDidReachEnd(notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            self.player?.pause()
            self.isVideoPaused = true
            self.updateMovieControlUI()
            
            if self.isCountingVideo {
                self.isCountingVideo = false
                self.countingDisplayMode = .cumulativePaused
                self.analysisEndDate = Date()
                if self.enableEdgeFrameCount {
                    self.multipleObjectTrackingCounter.finalizeCountImmediately()
                } else {
                    self.multipleObjectTrackingCounter.pauseCount()
                }
                self.hasCompletedVideo = true
                self.updateBottomToolbar()
            }
            self.onMovieStateChanged?()
        }
    }
    
    func formatTime(seconds: Double) -> String {
        guard !seconds.isNaN else { return "00:00:00" }
        let totalSeconds = Int(seconds)
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        let f = Int((seconds - Double(totalSeconds)) * Double(frameRate))
        return String(format: "%02d:%02d:%02d", m, s, f)
    }
    
    func updateTimeLabel(seconds: Double) {
        currentTimeLabel.text = formatTime(seconds: seconds)
    }
    
    // MARK: - stillImage
    
    func processStillImage() {
        guard let image = self.inputImage else { return }
        
        // 1. 画像と向きの準備
        self.baseImageOrientation = image.imageOrientation.cgOrientation
        if !self.hasAppliedInitialStillRotation {
            self.userRotationSteps = ((self.initialStillRotationSteps % 4) + 4) % 4
            self.hasAppliedInitialStillRotation = true
        }
        self.applyEffectiveImageOrientation()
        let cgOrientation = self.videoImageOrientation
        let uiOrientation = convertToUIOrientation(cgOrientation)
        
        guard let ciImage = CIImage(image: image),
              let pixelBuffer = ciImage.toPixelBuffer() else { return }
        
        // 2. 解析を実行（静止画は開いた時点で画面内全オブジェクトを自動カウント）
        self.countingDisplayMode = .liveCount
        self.multipleObjectTrackingCounter.analyze(
            pixelBuffer: pixelBuffer,
            orientation: uiOrientation,
            isStaticAnalysis: true
        )
        self.multipleObjectTrackingCounter.syncLiveCountsFromCurrentFrame(triggerBuzzer: false)
        
        // 解析結果を描画して表示
        self.renderAndUpdateUI(pixelBuffer: pixelBuffer)
        
        // 静止画用ツールバーへ切り替え
        updateBottomToolbar()
    }
}

// MARK: - Helpers (スレッドセーフ版)
extension AnalysisViewController {
    
    nonisolated func drawBox(
        pixelBuffer: CVPixelBuffer,
        objects: [MultipleObjectTrackingCounter.ObjectTracker],
        ciContext: CIContext,
        orientation: CGImagePropertyOrientation,
        lineWidth: CGFloat,
        fontSize: CGFloat,
        showLine: Bool,
        tracker: MultipleObjectTrackingCounter,
        isDragging: Bool,
        screenSize: CGFloat,
        showConfidence: Bool,
        zoomScale: CGFloat
    ) -> UIImage? {
        
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        
        let size = ciImage.extent.size
        guard let cgContext = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 4 * Int(size.width), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cgContext.draw(cgImage, in: CGRect(origin: .zero, size: size))
        
        let imageDiagonal = hypot(size.width, size.height)
        let baseLineWidth = getScaledValue(baseValue: lineWidth, imageWidth: imageDiagonal, screenWidth: screenSize, minValue: 1.0)
        let scaledLineWidth = max(1.0, baseLineWidth / zoomScale) // 最低でも1pxは確保する
        
        let baseFontSize  = getScaledValue(baseValue: fontSize, imageWidth: imageDiagonal, screenWidth: screenSize, minValue: 5.0)
        let scaledFontSize = max(5.0, baseFontSize / zoomScale)   // 最低でも5ptは確保する
        
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ""
        let frameColorMode = UserDefaults.standard.integer(forKey: Constants.frameColorKey)
        let useCustomColor = (frameColorMode == 1)
        
        for object in objects {
            let aImageRect = toImageRect(rect: object.lastBounds, size: size)
            let invertedBox = CGRect(x: aImageRect.minX, y: size.height - aImageRect.maxY, width: aImageRect.width, height: aImageRect.height)
            
            var isDashed = false
            var strokeColor: CGColor
            
            if let customColor = UIColor.savedColorForLabel(object.lastLabel, modelID: currentModelID) {
                strokeColor = customColor.cgColor
            } else if useCustomColor {
                strokeColor = UIColor.colorForLabel(object.lastLabel, modelID: currentModelID).cgColor
            } else {
                strokeColor = object.lastColor?.cgColor ?? UIColor.gray.cgColor
            }
            
            // 枠色とカウント済み点線表示を独立して判定
            
            // 1. まず「色」の優先順位を決める
            if object.lostCount > 0 {
                strokeColor = Constants.lostBoxColor.cgColor
            } else if object.flashCount > 0 {
                strokeColor = Constants.countingboxColor.cgColor
            } else if !object.isConfirmed {
                strokeColor = Constants.newBoxColor.cgColor
            }
            
            // 2. カウント済みなら枠色に関わらず点線で描画
            if object.isCounted {
                isDashed = true
            }
            
            cgContext.setStrokeColor(strokeColor)
            cgContext.setLineWidth(scaledLineWidth) // 算出済みの線幅
            
            if isDashed {
                let dashPattern: [CGFloat] = [scaledLineWidth * 2, scaledLineWidth * 2]
                cgContext.setLineDash(phase: 0, lengths: dashPattern)
            } else {
                cgContext.setLineDash(phase: 0, lengths: [])
            }
            
            cgContext.stroke(invertedBox)
            cgContext.setLineDash(phase: 0, lengths: [])
            
            var labelText = object.lastLabel
            
            if showConfidence {
                // 最有力ラベルの信頼度スコアを取得
                let confidence = object.labelConfidences[object.lastLabel] ?? 0.0
                let formattedScore = String(format: "%.2f", confidence)
                labelText = "\(object.lastLabel) [\(formattedScore)]"
            }
            let font = UIFont.boldSystemFont(ofSize: scaledFontSize) // 算出済みのフォントサイズ
            let optimalTextColor = getContrastTextColor(for: strokeColor)
            let textAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: optimalTextColor]
            
            let textSize = labelText.size(withAttributes: textAttributes)
            let labelBackgroundRect = CGRect(x: invertedBox.minX, y: invertedBox.maxY, width: textSize.width, height: textSize.height)

            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: labelBackgroundRect.midY * 2)
            cgContext.scaleBy(x: 1.0, y: -1.0)
            
            UIGraphicsPushContext(cgContext)
            cgContext.setFillColor(strokeColor)
            cgContext.stroke(labelBackgroundRect, width:scaledLineWidth)
            cgContext.fill(labelBackgroundRect)

            labelText.draw(in: labelBackgroundRect, withAttributes: textAttributes)
            UIGraphicsPopContext()
            
            cgContext.restoreGState()
        }
        
        if showLine && tracker.movedEnough {
            drawCountingLine(in: cgContext, activeVector: tracker.activeVector, tracker: tracker, isDragging: isDragging, scaledLineWidth: scaledLineWidth)
        }
        
        guard let image = cgContext.makeImage() else { return nil }
        return UIImage(cgImage: image, scale: 1.0, orientation: .up)
    }
    
    nonisolated private func getVideoOrientation(from transform: CGAffineTransform) -> CGImagePropertyOrientation {
        if transform.a == 0 && transform.b == 1.0 && transform.c == -1.0 && transform.d == 0 {
            return .right
        } else if transform.a == 0 && transform.b == -1.0 && transform.c == 1.0 && transform.d == 0 {
            return .left
        } else if transform.a == -1.0 && transform.b == 0 && transform.c == 0 && transform.d == -1.0 {
            return .down
        } else {
            return .up
        }
    }
    
    nonisolated func getContrastTextColor(for cgColor: CGColor) -> UIColor {
        let uiColor = UIColor(cgColor: cgColor)
        var whiteComponent: CGFloat = 0.0
        if uiColor.getWhite(&whiteComponent, alpha: nil) {
            return whiteComponent > 0.6 ? .black : .white
        }
        return .white
    }
    
    nonisolated func drawCountingLine(in cgContext: CGContext, activeVector: CGPoint, tracker: MultipleObjectTrackingCounter, isDragging: Bool, scaledLineWidth: CGFloat) {
        cgContext.saveGState()
        let size = CGSize(width: cgContext.width, height: cgContext.height)
        
        let mainColor = isDragging ? UIColor.systemBlue : UIColor.yellow
        
        if tracker.lineMode == 0 {  //カウント判定ライン：自動（フロー）の場合
            let activeMag = (activeVector.x * activeVector.x + activeVector.y * activeVector.y).squareRoot()
            let centerX = size.width / 2; let centerY = size.height / 2
            let unitDx = -activeVector.x / activeMag; let unitDy = -activeVector.y / activeMag
            let lineDx = -unitDy; let lineDy = unitDx
            let length = max(size.width, size.height)
            
            cgContext.setStrokeColor(mainColor.cgColor)
            cgContext.setLineWidth(scaledLineWidth)
            // 線幅に連動して点線間隔を算出
            cgContext.setLineDash(phase: 0, lengths: [scaledLineWidth * 2.5, scaledLineWidth * 2.5])
            cgContext.beginPath()
            cgContext.move(to: CGPoint(x: centerX + lineDx * length, y: centerY + lineDy * length))
            cgContext.addLine(to: CGPoint(x: centerX - lineDx * length, y: centerY - lineDy * length))
            cgContext.strokePath()
            
            // 進行方向三角形のサイズを最小・最大値の範囲内に制限
            let baseTriangleSize = scaledLineWidth * 50.0 * activeMag
            let minTriangleSize: CGFloat = 15.0
            let maxTriangleSize: CGFloat = 80.0
            let finalTriangleSize = min(max(baseTriangleSize, minTriangleSize), maxTriangleSize)
            
            drawTriangle(in: cgContext, center: CGPoint(x: centerX, y: centerY), direction: CGPoint(x: unitDx, y: unitDy), size: finalTriangleSize, color: mainColor)
            
        } else {  //カウント判定ライン：手動の場合
            let p1 = CGPoint(x: tracker.manualP1.x * size.width, y: tracker.manualP1.y * size.height)
            let p2 = CGPoint(x: tracker.manualP2.x * size.width, y: tracker.manualP2.y * size.height)
            
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let lineLength = hypot(dx, dy)
            
            if lineLength > 0 {
                let unitDx = dx / lineLength
                let unitDy = dy / lineLength
                let maxLength = max(size.width, size.height) * 2.0
                
                let extendedP1 = CGPoint(x: p1.x - unitDx * maxLength, y: p1.y - unitDy * maxLength)
                let extendedP2 = CGPoint(x: p2.x + unitDx * maxLength, y: p2.y + unitDy * maxLength)
                
                cgContext.setStrokeColor(mainColor.cgColor)
                cgContext.setLineWidth(scaledLineWidth)
                cgContext.setLineDash(phase: 0, lengths: [])
                cgContext.beginPath()
                cgContext.move(to: extendedP1)
                cgContext.addLine(to: extendedP2)
                cgContext.strokePath()
                
                cgContext.setFillColor(mainColor.cgColor)
                // 端点の円半径を線幅に連動
                let r: CGFloat = scaledLineWidth * 3.0
                cgContext.fillEllipse(in: CGRect(x: p1.x - r, y: p1.y - r, width: r*2, height: r*2))
                cgContext.fillEllipse(in: CGRect(x: p2.x - r, y: p2.y - r, width: r*2, height: r*2))
                
                let nx = dy / lineLength; let ny = -dx / lineLength
                let mid = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
                // 進行方向三角形のサイズを線幅に連動
                drawTriangle(in: cgContext, center: mid, direction: CGPoint(x: nx, y: ny), size: scaledLineWidth * 10.0, color: mainColor)
            }
        }
        cgContext.restoreGState()
    }
    
    // 三角形を描く共通パーツ
    nonisolated private func drawTriangle(in cgContext: CGContext, center: CGPoint, direction: CGPoint, size: CGFloat, color: UIColor) {
        let nx = direction.x; let ny = direction.y
        let lx = -ny; let ly = nx // 横方向のベクトル
        
        let top = CGPoint(x: center.x + nx * size, y: center.y + ny * size)
        let left = CGPoint(x: center.x - nx * 0.2 * size + lx * size * 0.4, y: center.y - ny * 0.2 * size + ly * size * 0.4)
        let right = CGPoint(x: center.x - nx * 0.2 * size - lx * size * 0.4, y: center.y - ny * 0.2 * size - ly * size * 0.4)
        
        cgContext.setFillColor(color.cgColor)
        cgContext.beginPath()
        cgContext.move(to: top); cgContext.addLine(to: left); cgContext.addLine(to: right)
        cgContext.closePath()
        cgContext.fillPath()
    }
    
    nonisolated func drawDebugBox(in cgContext: CGContext, tracker: MultipleObjectTrackingCounter) {
        cgContext.saveGState()
        let size = CGSize(width: cgContext.width, height: cgContext.height)
        let debugScreenRect = CGRect(x: tracker.debugStaticObject.origin.x * size.width, y: tracker.debugStaticObject.origin.y * size.height, width: tracker.debugStaticObject.width * size.width, height: tracker.debugStaticObject.height * size.height)
        cgContext.setStrokeColor(UIColor.black.cgColor)
        cgContext.setLineWidth(10)
        cgContext.stroke(debugScreenRect)
        cgContext.restoreGState()
    }
    
    nonisolated func toImageRect(rect: CGRect, size: CGSize) -> CGRect {
        let vnBox = CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
        return VNImageRectForNormalizedRect(vnBox, Int(size.width), Int(size.height))
    }
    
    nonisolated func toNormalizedRect(rect: CGRect, size: CGSize) -> CGRect {
        let vnBox = CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
        return VNNormalizedRectForImageRect(vnBox, Int(size.width), Int(size.height))
    }
    
    nonisolated func getImageSize(pixelBuffer: CVPixelBuffer) -> CGSize {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        return CGSize(width: width, height: height)
    }
    
    // カウント結果のスナップショットを結果表示へ反映
    func updateResultsView(objectCounter: [String: Int], totalCount: Int, objectLabels: [String]) {
        if showAllLabels {
            resultsViewController?.objectLabels = objectLabels
        } else {
            let detectedLabels = objectLabels.filter { labelName in
                let count = objectCounter[labelName] ?? 0
                return count > 0
            }
            resultsViewController?.objectLabels = detectedLabels
        }
        
        // 引数で受け取ったスナップショットを使用
        resultsViewController?.totalValue = [Constants.totalLabelString : totalCount]
        resultsViewController?.updateResultsView(objectCounter: objectCounter)
    }
    
    private func generateDefaultTitle() -> String {
        if currentMode == .camera {
            // 1. カメラモード
            return NSLocalizedString("analysis.default_title.camera", comment: "")
            
        } else if currentMode == .stillImage {
            // 2. 静止画モード
            let fileName = self.imageFileName ?? NSLocalizedString("analysis.default_title.image_fallback", comment: "")
            return String(format: NSLocalizedString("analysis.default_title.file_format", comment: ""), fileName)
            
        } else {
            // 3. 動画モード
            guard let url = self.videoURL else { return NSLocalizedString("analysis.default_title.video_fallback", comment: "") }
            return String(format: NSLocalizedString("analysis.default_title.file_format", comment: ""), url.lastPathComponent)
        }
    }
    
    // ズーム時の余白スクロール抑制と中央配置の計算
    private func updateScrollLimits() {
        guard let image = displayView.image else { return }
        
        // 1. スクロールビューの表示サイズを取得
        let scrollViewSize = scrollView.bounds.size
        guard scrollViewSize.width > 0, scrollViewSize.height > 0 else { return }
        
        // 2. 映像の基準表示領域を取得
        let imageRect = AVMakeRect(aspectRatio: image.size, insideRect: CGRect(origin: .zero, size: scrollViewSize))
        let zoom = scrollView.zoomScale
        
        // 3. ズーム時の画像サイズと余白を計算
        let scaledImageWidth = imageRect.width * zoom
        let scaledImageHeight = imageRect.height * zoom
        let scaledPaddingX = imageRect.origin.x * zoom
        let scaledPaddingY = imageRect.origin.y * zoom
        
        var insetTop: CGFloat = 0
        var insetBottom: CGFloat = 0
        var insetLeft: CGFloat = 0
        var insetRight: CGFloat = 0
        
        // 縦方向のインセット計算（画面内なら中央固定、はみ出し時は端で停止）
        if scaledImageHeight <= scrollViewSize.height {
            let offset = scaledPaddingY - (scrollViewSize.height - scaledImageHeight) / 2.0
            insetTop = -offset
            insetBottom = -offset
        } else {
            insetTop = -scaledPaddingY
            insetBottom = -scaledPaddingY
        }
        
        // 横方向のインセット計算（画面内なら中央固定、はみ出し時は端で停止）
        if scaledImageWidth <= scrollViewSize.width {
            let offset = scaledPaddingX - (scrollViewSize.width - scaledImageWidth) / 2.0
            insetLeft = -offset
            insetRight = -offset
        } else {
            insetLeft = -scaledPaddingX
            insetRight = -scaledPaddingX
        }
        
        // 4. 算出したインセットを適用
        scrollView.contentInset = UIEdgeInsets(top: insetTop, left: insetLeft, bottom: insetBottom, right: insetRight)
    }
}

// MARK: - マニュアルラインのタッチ＆ドラッグ操作
extension AnalysisViewController {
    
    private func setupGestures() {
        // 画面全体でジェスチャーを受け取る
        self.view.isUserInteractionEnabled = true
        
        // 1. 長押し（移動・変形）
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleLineLongPress(_:)))
        longPressGesture.minimumPressDuration = 0.3
        longPressGesture.delegate = self // デリゲート設定
        self.view.addGestureRecognizer(longPressGesture) // view全体に追加
        
        // 2. ダブルタップ（リセット＆90度回転）
        let doubleTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleLineDoubleTap(_:)))
        doubleTapGesture.numberOfTapsRequired = 2
        doubleTapGesture.delegate = self
        self.view.addGestureRecognizer(doubleTapGesture)
        
        // 3. シングルタップ（180度反転）
        let singleTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleLineTap(_:)))
        singleTapGesture.numberOfTapsRequired = 1
        singleTapGesture.require(toFail: doubleTapGesture)
        singleTapGesture.delegate = self
        self.view.addGestureRecognizer(singleTapGesture)
        
        // 記憶の復元
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "ManualLineP1X") != nil {
            let p1X = CGFloat(defaults.double(forKey: "ManualLineP1X"))
            let p1Y = CGFloat(defaults.double(forKey: "ManualLineP1Y"))
            let p2X = CGFloat(defaults.double(forKey: "ManualLineP2X"))
            let p2Y = CGFloat(defaults.double(forKey: "ManualLineP2Y"))
            
            self.multipleObjectTrackingCounter.manualP1 = CGPoint(x: p1X, y: p1Y)
            self.multipleObjectTrackingCounter.manualP2 = CGPoint(x: p2X, y: p2Y)
        }
        
        let sliderTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleSliderTap(_:)))
        self.timeSlider.addGestureRecognizer(sliderTapGesture)
        
    }
    
    // スライダーのタップ位置へ直接移動
    @objc private func handleSliderTap(_ gesture: UITapGestureRecognizer) {
        let slider = self.timeSlider!
        
        // 1. スライダー内のタップ位置（X座標）を取得
        let pointTapped = gesture.location(in: slider)
        
        // 2. 左端を0%、右端を100%とした割合を計算
        let percentage = Float(pointTapped.x / slider.bounds.width)
        
        // 3. 割合から動画の秒数（value）を算出
        let delta = percentage * (slider.maximumValue - slider.minimumValue)
        let newValue = slider.minimumValue + delta
        
        // 4. スライダー値を更新
        slider.setValue(newValue, animated: false)
        
        // 5. valueChanged イベントを発行してシーク処理を起動
        slider.sendActions(for: .valueChanged)
    }
    
    @objc private func handleLineLongPress(_ gesture: UILongPressGestureRecognizer) {
        let tracker = self.multipleObjectTrackingCounter
        guard tracker.lineMode == 1, self.showCountingLine else { return }
        
        let location = gesture.location(in: self.displayView)
        
        // レターボックスを除いた実際の映像描画領域を算出
        guard let image = self.displayView.image else { return }
        let imageRect = AVMakeRect(aspectRatio: image.size, insideRect: self.displayView.bounds)
        
        // 映像描画領域を基準に正規化座標（0.0〜1.0）へ変換
        let touchNormX = (location.x - imageRect.origin.x) / imageRect.width
        let touchNormY = 1.0 - ((location.y - imageRect.origin.y) / imageRect.height)
        
        // タッチ判定エリアも映像サイズを基準に設定
        let touchRadius: CGFloat = 80.0 / max(imageRect.width, imageRect.height)
        
        switch gesture.state {
        case .began:
            
            let p1 = tracker.manualP1
            let p2 = tracker.manualP2
            let center = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
            
            let distP1 = hypot(touchNormX - p1.x, touchNormY - p1.y)
            let distP2 = hypot(touchNormX - p2.x, touchNormY - p2.y)
            let distCenter = hypot(touchNormX - center.x, touchNormY - center.y)
            
            // 操作範囲内のターゲット候補を抽出
            var candidates: [(target: LineDragTarget, distance: CGFloat)] = []
            
            if distP1 < touchRadius { candidates.append((.p1, distP1)) }
            if distP2 < touchRadius { candidates.append((.p2, distP2)) }
            if distCenter < touchRadius * 1.5 { candidates.append((.center, distCenter)) }
            
            // 最も距離が近いターゲットを選択
            if let bestMatch = candidates.min(by: { $0.distance < $1.distance }) {
                self.lineDragTarget = bestMatch.target
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
            } else {
                self.lineDragTarget = .none
            }
            
            self.lastTouchLocation = CGPoint(x: touchNormX, y: touchNormY)
            
            if self.lineDragTarget != .none {
                if let lastBuffer = tracker.newPixelBuffer {
                    self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                }
            }
            
        case .changed:
            guard self.lineDragTarget != .none else { return }
            
            if self.lineDragTarget == .p1 {
                tracker.manualP1 = CGPoint(x: touchNormX, y: touchNormY)
            } else if self.lineDragTarget == .p2 {
                tracker.manualP2 = CGPoint(x: touchNormX, y: touchNormY)
            } else if self.lineDragTarget == .center {
                let dx = touchNormX - self.lastTouchLocation.x
                let dy = touchNormY - self.lastTouchLocation.y
                tracker.manualP1.x += dx
                tracker.manualP1.y += dy
                tracker.manualP2.x += dx
                tracker.manualP2.y += dy
            }
            
            self.lastTouchLocation = CGPoint(x: touchNormX, y: touchNormY)
            
            // 画面内（0.0〜1.0）にクランプ
            tracker.manualP1.x = max(0.0, min(1.0, tracker.manualP1.x))
            tracker.manualP1.y = max(0.0, min(1.0, tracker.manualP1.y))
            tracker.manualP2.x = max(0.0, min(1.0, tracker.manualP2.x))
            tracker.manualP2.y = max(0.0, min(1.0, tracker.manualP2.y))
            
            selectionFeedback.selectionChanged()
            selectionFeedback.prepare()
            
            if let lastBuffer = tracker.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
            
        case .ended, .cancelled:
            if self.lineDragTarget != .none {
                lightFeedback.impactOccurred()
                lightFeedback.prepare()
            }
            self.lineDragTarget = .none
            
            let defaults = UserDefaults.standard
            defaults.set(Double(tracker.manualP1.x), forKey: "ManualLineP1X")
            defaults.set(Double(tracker.manualP1.y), forKey: "ManualLineP1Y")
            defaults.set(Double(tracker.manualP2.x), forKey: "ManualLineP2X")
            defaults.set(Double(tracker.manualP2.y), forKey: "ManualLineP2Y")
            
            if let lastBuffer = tracker.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }

        default:
            break
        }
    }
    
    @objc private func handleLineTap(_ gesture: UITapGestureRecognizer) {
        let tracker = self.multipleObjectTrackingCounter
        let location = gesture.location(in: self.displayView)
        guard let image = self.displayView.image else { return }
        
        let imageRect = AVMakeRect(aspectRatio: image.size, insideRect: self.displayView.bounds)
        let touchNormX = (location.x - imageRect.origin.x) / imageRect.width
        let touchNormY = 1.0 - ((location.y - imageRect.origin.y) / imageRect.height)
        let touchRadius: CGFloat = 80.0 / max(imageRect.width, imageRect.height)
        
        let p1 = tracker.manualP1
        let p2 = tracker.manualP2
        let center = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
        let distCenter = hypot(touchNormX - center.x, touchNormY - center.y)
        
        // 1. 手動モードで中央付近タップ時はラインを反転
        if tracker.lineMode == 1, self.showCountingLine, distCenter < touchRadius * 1.5 {
            tracker.manualP1 = p2
            tracker.manualP2 = p1

            rigidFeedback.impactOccurred()
            rigidFeedback.prepare() // 次回用prepare
            
            let defaults = UserDefaults.standard
            defaults.set(Double(tracker.manualP1.x), forKey: "ManualLineP1X")
            defaults.set(Double(tracker.manualP1.y), forKey: "ManualLineP1Y")
            defaults.set(Double(tracker.manualP2.x), forKey: "ManualLineP2X")
            defaults.set(Double(tracker.manualP2.y), forKey: "ManualLineP2Y")
            
            if let lastBuffer = tracker.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
        }
        // 2. それ以外の画面タップ：カメラは常に一時停止／再開のみ（カウントと非連動）、動画はモードに応じて操作
        else if currentMode == .camera {
            setCameraPaused(!self.isCameraPaused, haptic: true)
        } else if currentMode == .movieFile {
            switch countingDisplayMode {
            case .liveCount, .livePaused:
                if self.isVideoPaused {
                    if self.isVideoAtEnd() {
                        self.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    tapPlayButton(self)
                    lightFeedback.impactOccurred()
                    lightFeedback.prepare()
                } else {
                    tapPauseButton(self)
                    heavyFeedback.impactOccurred()
                    heavyFeedback.prepare()
                }
            case .cumulativeRunning:
                heavyFeedback.impactOccurred()
                heavyFeedback.prepare()
                tapCountStopButton(self)
            case .cumulativePaused:
                if isVideoAtEnd() {
                    return
                }
                lightFeedback.impactOccurred()
                lightFeedback.prepare()
                tapCountStartButton(self)
            }
        }
    }
    
    // ダブルタップによるカウントラインのリセットおよび90度回転
    @objc private func handleLineDoubleTap(_ gesture: UITapGestureRecognizer) {
        let tracker = self.multipleObjectTrackingCounter
        guard tracker.lineMode == 1, self.showCountingLine else { return }
        
        let location = gesture.location(in: self.displayView)
        guard let image = self.displayView.image else { return }
        
        let imageRect = AVMakeRect(aspectRatio: image.size, insideRect: self.displayView.bounds)
        let touchNormX = (location.x - imageRect.origin.x) / imageRect.width
        let touchNormY = 1.0 - ((location.y - imageRect.origin.y) / imageRect.height)
        
        // リセット操作用の判定エリア
        let touchRadius: CGFloat = 120.0 / max(imageRect.width, imageRect.height)
        
        let p1 = tracker.manualP1
        let p2 = tracker.manualP2
        let center = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
        
        let distCenter = hypot(touchNormX - center.x, touchNormY - center.y)
        
        // 判定ライン周辺をダブルタップした場合のみ実行
        if distCenter < touchRadius * 2.0 {
            
            // 4方向の基本プリセット位置（画面中心0.5に対して長さ0.6）
            let presets: [(p1: CGPoint, p2: CGPoint)] = [
                (CGPoint(x: 0.5, y: 0.8), CGPoint(x: 0.5, y: 0.2)), // 0: 縦線・左向き (初期状態)
                (CGPoint(x: 0.8, y: 0.5), CGPoint(x: 0.2, y: 0.5)), // 1: 横線・上向き
                (CGPoint(x: 0.5, y: 0.2), CGPoint(x: 0.5, y: 0.8)), // 2: 縦線・右向き
                (CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.8, y: 0.5))  // 3: 横線・下向き
            ]
            
            var nextIndex = 0
            
            // 現在の線が一致するプリセットを検索
            if let currentIndex = presets.firstIndex(where: {
                hypot($0.p1.x - tracker.manualP1.x, $0.p1.y - tracker.manualP1.y) < 0.05 &&
                hypot($0.p2.x - tracker.manualP2.x, $0.p2.y - tracker.manualP2.y) < 0.05
            }) {
                // プリセット一致時は90度回転
                nextIndex = (currentIndex + 1) % 4
            } else {
                // プリセット外の位置からは初期位置（0）へリセット
                nextIndex = 0
            }
            
            tracker.manualP1 = presets[nextIndex].p1
            tracker.manualP2 = presets[nextIndex].p2
            
            // リセット時の触覚フィードバック
            heavyFeedback.impactOccurred()
            heavyFeedback.prepare()
            
            // 保存
            let defaults = UserDefaults.standard
            defaults.set(Double(tracker.manualP1.x), forKey: "ManualLineP1X")
            defaults.set(Double(tracker.manualP1.y), forKey: "ManualLineP1Y")
            defaults.set(Double(tracker.manualP2.x), forKey: "ManualLineP2X")
            defaults.set(Double(tracker.manualP2.y), forKey: "ManualLineP2Y")
            
            // 即座に再描画
            if let lastBuffer = tracker.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
        }
    }
}

// MARK: - UIGestureRecognizerDelegate
extension AnalysisViewController: UIGestureRecognizerDelegate {
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        
        var currentView = touch.view
        while let view = currentView {
            // 1. UIControl上のタッチはジェスチャー対象外
            if view is UIControl {
                return false
            }
            
            // 2. 設定・結果パネルやツールバー上のタッチは対象外
            if view == self.preferenceShadowView || view == self.resultsShadowView || view == self.bottomToolbar || view == self.movieButtonsStackView {
                return false
            }
            
            currentView = view.superview
        }
        
        return true
    }
}

extension AnalysisViewController {
    // CGImagePropertyOrientation を UIInterfaceOrientation へ変換
    private func convertToUIOrientation(_ cgOrientation: CGImagePropertyOrientation) -> UIInterfaceOrientation {
        switch cgOrientation {
        case .right: return .landscapeRight
        case .left:  return .landscapeLeft
        case .down:  return .portraitUpsideDown
        default:     return .portrait
        }
    }
}

// MARK: - 解析画面内でのメディア再選択共通処理
extension AnalysisViewController {
    private func loadNewlyPickedVideo(_ tempURL: URL) {
        let persistedURL = LastSessionStore.persistPickedVideo(from: tempURL) ?? tempURL
        let activeModelID = self.currentLoadedModelName.isEmpty
            ? (UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID)
            : self.currentLoadedModelName
        let initialState = SavedVideoState(
            fileName: persistedURL.lastPathComponent,
            currentTime: 0,
            userRotationSteps: 0,
            countingDisplayModeRaw: CountingDisplayMode.livePaused.rawValue,
            objectCounter: [:],
            objectLabels: [],
            modelID: activeModelID,
            hasCompletedVideo: false,
            analysisEndDate: nil
        )
        LastSessionStore.saveVideoState(initialState)
        
        self.pendingVideoStateToRestore = nil
        self.cleanupCurrentMedia()
        self.videoURL = persistedURL
        self.currentMode = .movieFile
        self.updateNavigationBar()
        self.setupModel()
    }

    private func loadNewlyPickedStillImage(_ image: UIImage, fileName: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            LastSessionStore.persistPickedStillImage(image: image, originalFileName: fileName)
        }
        self.initialStillRotationSteps = 0
        self.hasAppliedInitialStillRotation = false
        self.cleanupCurrentMedia()
        self.inputImage = image
        self.currentMode = .stillImage
        self.imageFileName = fileName
        self.updateNavigationBar()
        self.setupModel()
    }
}

// MARK: - PHPickerViewControllerDelegate (再選択用)
extension AnalysisViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        
        guard let provider = results.first?.itemProvider else { return }
        
        // 一時停止
        self.suspendCurrentMedia()
        
        self.processPickedMedia(provider: provider) { [weak self] videoURL in
            self?.loadNewlyPickedVideo(videoURL)
        } onImageLoaded: { [weak self] image, fileName in
            self?.loadNewlyPickedStillImage(image, fileName: fileName)
        }
    }
}

// MARK: - UIDocumentPickerDelegate (再選択用: ファイル・クラウドストレージ対応)
extension AnalysisViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let isMovie = self.pendingDocumentPickerIsMovie
        
        // 一時停止
        self.suspendCurrentMedia()
        
        self.processPickedDocument(url: url, isMovie: isMovie) { [weak self] videoURL in
            self?.loadNewlyPickedVideo(videoURL)
        } onImageLoaded: { [weak self] image, fileName in
            self?.loadNewlyPickedStillImage(image, fileName: fileName)
        }
    }
}

// MARK: - UIScrollViewDelegate
extension AnalysisViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return self.displayView
    }
    
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        self.safeZoom.scale = scrollView.zoomScale
        updateScrollLimits()
        
        if self.currentMode == .stillImage || self.isVideoPaused {
            if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                self.renderAndUpdateUI(pixelBuffer: lastBuffer)
            }
        }
    }
}
