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
    @IBOutlet weak var preferenceButtonItem: UIBarButtonItem!
    @IBOutlet weak var reselectButton: UIBarButtonItem!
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
    // 画面の対角線長（描画スケール基準）
    private lazy var currentDisplaySize: CGFloat = {
        let size = UIScreen.main.bounds.size
        return hypot(size.width, size.height)
    }()
    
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
    
    // スレッドセーフなズーム倍率の保持用
    private let safeZoom = ThreadSafeZoom()
    
    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        ciContext = CIContext()
        setupModel()
        setupSubViews()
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
        setInteractivePopGesturesEnabled(true)
        isViewVisible = false
        if currentMode == .camera {
            stopCaptureSession()
        }
        if hasCompletedVideo {
            hasCompletedVideo = false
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
        
        if let windowSize = self.view.window?.bounds.size {
            // ウィンドウ全体の対角線長を記録
            self.currentDisplaySize = hypot(windowSize.width, windowSize.height)
        }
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
                    
                    if self.currentMode == .movieFile && self.isVideoPaused {
                        if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                            self.multipleObjectTrackingCounter.trackedObjects.removeAll()
                            self.multipleObjectTrackingCounter.analyze(pixelBuffer: lastBuffer, orientation: self.orientation)
                            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                        }
                    }
                }
            } catch {
                self.debugLog("モデル読み込みエラー: \(error)")
                DispatchQueue.main.async { self.hideLoadingOverlay() }
            }
        }
    }
    
    func setupSubViews() {
        resultsShadowView.isHidden = true
        preferenceShadowView.isHidden = true
        updateBottomToolbar()
        
        updateToolbarButtonColors()
        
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
        if currentMode == .movieFile {
            reselectButton.image = UIImage(systemName: "film.fill")
            reselectButton.isHidden = false
        } else if currentMode == .stillImage {
            reselectButton.image = UIImage(systemName: "photo.fill")
            reselectButton.isHidden = false
        } else {
            reselectButton.isHidden = true
        }
    }

    func updateBottomToolbar() {
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        var items: [UIBarButtonItem] = [flexSpace]
        
        // 1. 枠線カウントボタンは全モード共通
        items.append(self.countFrameButtonItem)
        
        // 2. モードごとのカウント判定
        if currentMode == .camera {
            // カメラモード
            if isCameraCounting {
                items.append(self.countStopButtonItem)
            } else {
                items.append(self.countStartButtonItem)
            }
        } else if currentMode == .movieFile {
            // 動画モード
            if isCountingVideo {
                items.append(self.countStopButtonItem)
            } else {
                items.append(self.countStartButtonItem)
            }
        }
        // 静止画モード(.stillImage)の場合は、ここには何も追加しない（＝ボタンが出ない）
        
        // 3. 結果表示ボタンは全モード共通
        items.append(self.resultsButtonItem)
        
        self.bottomToolbar.setItems(items, animated: true)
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
        updateToolbarButtonColors()
    }
    
    func switchToCameraMode() {
        currentMode = .camera
        isCountingVideo = false
        isCameraCounting = false
        self.isCameraPaused = false
        self.isCameraPaused = false
        self.pauseBadge?.alpha = 0.0  // モード切替時にバッジを非表示
        self.videoImageOrientation = .up
        self.multipleObjectTrackingCounter.imageOrientation = .up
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
            if self.currentMode == .stillImage, let image = self.inputImage {
                targetOrientation = self.convertToUIOrientation(image.imageOrientation.cgOrientation)
            } else {
                targetOrientation = self.orientation
            }
            
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }
                
                // 新しい設定値で再推論を実行
                tracker.analyze(pixelBuffer: lastBuffer, orientation: targetOrientation, isStaticAnalysis: true)
                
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
    
    @IBAction func tapCountStartButton(_ sender: Any) {
        // フラグとエンジン状態を更新
        if currentMode == .movieFile {
            self.isCountingVideo = true
            self.switchAnalysisEngine(to: .counting)
        } else if currentMode == .camera {
            self.isCameraCounting = true
        }
        
        multipleObjectTrackingCounter.startCount()
        
        // 状態確定後にツールバーを更新
        self.updateBottomToolbar()
    }
    
    @IBAction func tapCountStopButton(_ sender: Any) {
        // フラグとエンジン状態を更新
        if currentMode == .movieFile {
            self.isCountingVideo = false
            self.switchAnalysisEngine(to: .preview)
        } else {
            self.isCountingVideo = false // 念のためのリセット
            self.isCameraCounting = false
        }
        
        multipleObjectTrackingCounter.stopCount()
        self.analysisEndDate = Date()
        showResults()
        self.onMovieStateChanged?()
        
        // 状態確定後にツールバーを更新
        self.updateBottomToolbar()
    }
    
    @IBAction func tapResultsButton(_ sender: Any) {
        // 結果パネルの表示をアニメーション切替
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: {
            self.resultsShadowView.isHidden.toggle()
            self.view.layoutIfNeeded()
        })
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
            
            self.resultsShadowView.isHidden = true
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
    
    @IBAction func tapCountResetButton(_ sender: Any) {
        let alert = UIAlertController(
            title: NSLocalizedString("common.clear", comment: ""),
            message: NSLocalizedString("analysis.clear.message", comment: ""),
            preferredStyle: .alert
        )
        let resetAction = UIAlertAction(title: NSLocalizedString("analysis.clear.action", comment: ""), style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            
            // 追跡対象を維持したままカウント値のみリセット
            self.multipleObjectTrackingCounter.clearCountDataOnly()
            
            // 結果パネルの表示を更新
            self.updateResultsView(
                objectCounter: self.multipleObjectTrackingCounter.objectCounter,
                totalCount: self.multipleObjectTrackingCounter.totalCount,
                objectLabels: self.multipleObjectTrackingCounter.objectLabels
            )
            // 再描画してカウント済み枠表示を解除
            if self.currentMode == .stillImage || self.isVideoPaused {
                if let lastBuffer = self.multipleObjectTrackingCounter.newPixelBuffer {
                    self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                }
            }
        }
        
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel)
        alert.addAction(resetAction)
        alert.addAction(cancelAction)
        present(alert, animated: true)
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
        }
    }
    
    // MARK: - Engine Switcher (ハイブリッドエンジン)
    
    func switchAnalysisEngine(to mode: AnalysisEngineMode) {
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
            let currentTime = player.currentTime()
            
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
        let currentLineWidth = self.frameLineWidth
        let currentFontSize = self.labelFontSize
        let currentShowLine = self.showCountingLine
        let currentScreenWidth = self.currentDisplaySize
        let currentShowConfidence = self.showConfidenceScore
        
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
                                    // 2. 検出結果を描画
                                    let drawnImage = self.drawBox(
                                        pixelBuffer: pixelBuffer,
                                        objects: currentObjects,
                                        ciContext: currentContext,
                                        orientation: currentVideoOrientation,
                                        lineWidth: currentLineWidth,
                                        fontSize: currentFontSize,
                                        showLine: currentShowLine,
                                        tracker: tracker,
                                        isDragging: false,
                                        screenSize: currentScreenWidth,
                                        showConfidence: currentShowConfidence,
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
                                    }
                                }
                            }
                        } else {
                            shouldContinue = false
                        }
                    }
                }
                
                if reader.status == .completed && !Task.isCancelled {
                    tracker.countFramingObjects(isConfirmed: true)
                    await MainActor.run {
                        self.hasCompletedVideo = true
                        if let lastBuffer = tracker.newPixelBuffer {
                            self.renderAndUpdateUI(pixelBuffer: lastBuffer)
                        }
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
        
        Self.cameraSessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            guard let device = AVCaptureDevice.default(for: .video) else {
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
            
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.captureSession = session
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
    
    nonisolated private func applyVideoOrientation(_ orientation: UIInterfaceOrientation, to session: AVCaptureSession) {
        guard let connection = session.outputs.first?.connection(with: .video) else { return }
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
        self.multipleObjectTrackingCounter.stopCount()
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
            try? FileManager.default.removeItem(at: oldURL)
            self.videoURL = nil
        }
        
        self.inputImage = nil
        self.imageFileName = nil
        self.multipleObjectTrackingCounter.trackedObjects.removeAll()
        self.multipleObjectTrackingCounter.resetCount()
        self.displayView.image = nil
        self.updateResultsView(objectCounter: [:], totalCount: 0, objectLabels: self.multipleObjectTrackingCounter.objectLabels)
    }

    private func openFilePicker(isMovie: Bool) {
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = isMovie ? .videos : .images
        
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func setupVideoPlayer(url: URL) {
        self.isCountingVideo = false
        self.isVideoPaused = true
        self.hasCompletedVideo = false
        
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
                
                if let track = try await asset.loadTracks(withMediaType: .video).first {
                    let fps = try await track.load(.nominalFrameRate)
                    self.frameRate = fps > 0 ? fps : 30.0
                    
                    let transform = try await track.load(.preferredTransform)
                    self.videoImageOrientation = self.getVideoOrientation(from: transform)
                    self.multipleObjectTrackingCounter.imageOrientation = self.videoImageOrientation
                }
                
                await MainActor.run {
                    self.timeSlider.maximumValue = Float(self.videoDuration)
                    self.timeSlider.value = 0
                    self.updateTimeLabel(seconds: 0)
                    self.movieLengthLabel.text = self.formatTime(seconds: self.videoDuration)
                }
            } catch {
                self.debugLog("動画情報取得エラー: \(error)")
            }
        }
        
        displayLink = CADisplayLink(target: self, selector: #selector(displayLinkFired))
        displayLink?.add(to: .main, forMode: .common)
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
                    
                    Task { @MainActor in
                        await Task.detached(priority: .userInitiated) {
                            tracker.analyze(pixelBuffer: pixelBuffer, orientation: currentOrientation)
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
                self.analysisEndDate = Date()
                self.multipleObjectTrackingCounter.countFramingObjects(isConfirmed: true)
                self.hasCompletedVideo = true
                self.updateBottomToolbar()
                self.showResults()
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
        let cgOrientation = image.imageOrientation.cgOrientation
        let uiOrientation = convertToUIOrientation(cgOrientation)
        
        // drawBoxでの描画用に画像の向きを保持
        self.videoImageOrientation = cgOrientation
        self.multipleObjectTrackingCounter.imageOrientation = cgOrientation
        
        guard let ciImage = CIImage(image: image),
              let pixelBuffer = ciImage.toPixelBuffer() else { return }
        
        // 2. 解析を実行
        self.multipleObjectTrackingCounter.analyze(
            pixelBuffer: pixelBuffer,
            orientation: uiOrientation,
            isStaticAnalysis: true
        )
        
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
        // 2. それ以外のタップ時はフリーズを切り替え
        else if currentMode == .camera {
            self.isCameraPaused.toggle()
            
            // PAUSEDバッジの表示をアニメーション更新
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                // フリーズ中なら不透明（1.0）、動いていれば透明（0.0）
                self.pauseBadge.alpha = self.isCameraPaused ? 1.0 : 0.0
                // 出る時は元のサイズ（identity）、消える時は少し縮む（0.8）
                self.pauseBadge.transform = self.isCameraPaused ? .identity : CGAffineTransform(scaleX: 0.8, y: 0.8)
            }
            
            if self.isCameraPaused {
                heavyFeedback.impactOccurred()
                heavyFeedback.prepare() // 次回用prepare
            } else {
                lightFeedback.impactOccurred()
                lightFeedback.prepare() // 次回用prepare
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
            
            // 2. 設定・結果パネル上のタッチは対象外（ドラッグ・リサイズ操作を優先）
            if view == self.preferenceShadowView || view == self.resultsShadowView {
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

// MARK: - PHPickerViewControllerDelegate (再選択用)
extension AnalysisViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        
        guard let provider = results.first?.itemProvider else { return }
        
        // 一時停止
        self.suspendCurrentMedia()
        
        self.processPickedMedia(provider: provider) { [weak self] videoURL in
            // 動画の場合
            self?.cleanupCurrentMedia()
            self?.videoURL = videoURL
            self?.currentMode = .movieFile
            self?.updateNavigationBar()
            self?.setupModel()
            
        } onImageLoaded: { [weak self] image, fileName in
            
            // 静止画の場合
            self?.cleanupCurrentMedia()
            self?.inputImage = image
            self?.currentMode = .stillImage
            
            // ファイル名を保持
            self?.imageFileName = fileName
            
            self?.updateNavigationBar()
            self?.setupModel()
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
