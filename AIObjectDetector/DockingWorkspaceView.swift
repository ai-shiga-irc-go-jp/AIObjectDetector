//
//  DockingWorkspaceView.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

// パネルのドッキング・ドラッグ移動・リサイズを管理するワークスペースビュー
class DockingWorkspaceView: UIView {
    
    // レイアウト・操作判定用定数
    
    // サイズ・マージン関連
    private let minPanelWidth: CGFloat = 200.0          // 最小幅
    private let minPanelHeight: CGFloat = 100.0         // 最小高さ
    private let visibleMargin: CGFloat = 100.0          // 移動時に画面内に最低限残すサイズ
    private let navBarTopMargin: CGFloat = 20.0         // ナビバーを避けるための上部マージン
    private let maxInitialWidth: CGFloat = 700.0        // 初回表示の最大幅
    private let maxInitialHeight: CGFloat = 700.0       // 初回表示の最大高さ
    private let initialHorizontalMargin: CGFloat = 20.0 // 初回表示の左右マージン
    private let initialVerticalMargin: CGFloat = 100.0  // 初回表示の上下マージン
    
    // ジェスチャー・判定エリア関連
    private let longPressDuration: TimeInterval = 0.5   // 長押しが反応するまでの時間（秒）
    private let resizeEdgeWidth: CGFloat = 30.0         // リサイズ判定になるフチの太さ
    private let dockEdgeThreshold: CGFloat = 30.0       // 端から何ptでドッキング＆ゴースト表示するか
    private let undockPullDistance: CGFloat = 50.0      // ドッキング状態から引き剥がすのに必要な引っ張り距離
    private let hapticTickDistance: CGFloat = 12.0      // 触覚フィードバックを発生させる移動距離しきい値
    
    // 画面回転・レイアウト変化の検知しきい値
    private let rotationDetectThreshold: CGFloat = 10.0 // 画面回転とみなすサイズ変化量
    
    // 見た目・アニメーション関連
    private let panelCornerRadius: CGFloat = 20.0       // パネルの角丸サイズ
    private let draggingAlpha: CGFloat = 0.85           // ドラッグ中のパネルの透明度
    private let ghostPreviewAlpha: CGFloat = 0.3        // ゴーストプレビューの透明度
    private let activeBorderWidth: CGFloat = 3.0        // ドラッグ中のハイライト枠線の太さ
    
    // 管理対象パネル
    private weak var mainContentView: UIView!
    private weak var prefPanel: UIView!
    private weak var resultsPanel: UIView!
    
    // 内部のレイヤー群
    private var horizontalDockStackView: UIStackView!
    private var verticalDockStackView: UIStackView!
    private var floatingLayer: PassThroughView!
    private var dockPreviewView: UIView! // ゴーストプレビュー
    
    // ドラッグ時の座標計算用
    private var prefLeadingConstraint: NSLayoutConstraint!
    private var prefTopConstraint: NSLayoutConstraint!
    private var resultsLeadingConstraint: NSLayoutConstraint!
    private var resultsTopConstraint: NSLayoutConstraint!
    
    private var prefDockedTopConstraint: NSLayoutConstraint!
    private var resultsDockedTopConstraint: NSLayoutConstraint!
    
    private var initialPanLeading: CGFloat = 0
    private var initialPanTop: CGFloat = 0
    
    // リサイズ用のサイズ制約
    private var prefWidthConstraint: NSLayoutConstraint!
    private var prefHeightConstraint: NSLayoutConstraint!
    private var resultsWidthConstraint: NSLayoutConstraint!
    private var resultsHeightConstraint: NSLayoutConstraint!
    
    private var initialResizeWidth: CGFloat = 0
    private var initialResizeHeight: CGFloat = 0
    
    // 手動でサイズを変えたら、自動高さ調整をストップするフラグ
    private var isResultsManuallyResized = false
    
    // ジェスチャーの仕分けに使う「取っ手」を記憶する変数
    private weak var resultsDragHandle: UIView?
    
    // 今「移動」しているのか「リサイズ」しているのかの判定用
    enum PanAction {
        case move
        case resize(edges: UIRectEdge)
        case none
    }
    private var currentPanAction: PanAction = .none
    private var gestureStartLocation: CGPoint = .zero
    private var lastHapticFrame: CGRect = .zero
    // 画面回転時の計算用
    private var previousBoundsSize: CGSize = .zero
    private var isWorkspaceReady = false
    
    // 振動エンジン（Haptic Feedback）
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
    
    // ドッキング状態の管理
    enum DockState: Int {
        case floating = 0
        case dockedRight = 1
        case dockedLeft = 2
        case dockedBottom = 3
    }
    private var prefDockState: DockState = .floating
    private var resultsDockState: DockState = .floating
    
    // 状態変更通知コールバック
    var onDockStateChanged: ((UIView, DockState) -> Void)?
    
    func isDocked(_ panel: UIView) -> Bool {
        if panel == prefPanel { return prefDockState != .floating }
        if panel == resultsPanel { return resultsDockState != .floating }
        return false
    }
    
    // MARK: - Setup
    func setupWorkspace(mainContent: UIView, prefPanel: UIView, resultsPanel: UIView, resultsDragHandle: UIView? = nil) {
        self.mainContentView = mainContent
        self.prefPanel = prefPanel
        self.resultsPanel = resultsPanel
        self.resultsDragHandle = resultsDragHandle
        
        mainContent.removeFromSuperview()
        prefPanel.removeFromSuperview()
        resultsPanel.removeFromSuperview()
        
        mainContent.translatesAutoresizingMaskIntoConstraints = false
        prefPanel.translatesAutoresizingMaskIntoConstraints = false
        resultsPanel.translatesAutoresizingMaskIntoConstraints = false
        
        mainContent.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        mainContent.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        verticalDockStackView = PassThroughStackView(arrangedSubviews: [mainContent])
        verticalDockStackView.axis = .vertical
        verticalDockStackView.distribution = .fill
        verticalDockStackView.alignment = .fill
        verticalDockStackView.translatesAutoresizingMaskIntoConstraints = false
        
        horizontalDockStackView = PassThroughStackView(arrangedSubviews: [verticalDockStackView])
        horizontalDockStackView.axis = .horizontal
        horizontalDockStackView.distribution = .fill
        horizontalDockStackView.alignment = .fill
        horizontalDockStackView.translatesAutoresizingMaskIntoConstraints = false
        
        self.addSubview(horizontalDockStackView)
        
        NSLayoutConstraint.activate([
            horizontalDockStackView.topAnchor.constraint(equalTo: self.topAnchor),
            horizontalDockStackView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            horizontalDockStackView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            horizontalDockStackView.trailingAnchor.constraint(equalTo: self.trailingAnchor)
        ])
        
        horizontalDockStackView.alignment = .bottom
        verticalDockStackView.topAnchor.constraint(equalTo: horizontalDockStackView.topAnchor).isActive = true
        
        floatingLayer = PassThroughView()
        floatingLayer.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(floatingLayer)
        floatingLayer.layer.zPosition = 20
        
        NSLayoutConstraint.activate([
            floatingLayer.topAnchor.constraint(equalTo: self.topAnchor),
            floatingLayer.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            floatingLayer.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            floatingLayer.trailingAnchor.constraint(equalTo: self.trailingAnchor)
        ])
        
        // ゴーストプレビュービューの初期化
        dockPreviewView = UIView()
        dockPreviewView.backgroundColor = self.tintColor.withAlphaComponent(ghostPreviewAlpha)
        dockPreviewView.layer.cornerRadius = panelCornerRadius
        dockPreviewView.layer.masksToBounds = true
        dockPreviewView.alpha = 0
        self.insertSubview(dockPreviewView, belowSubview: floatingLayer)
        dockPreviewView.layer.zPosition = 10
        
        floatingLayer.addSubview(prefPanel)
        floatingLayer.addSubview(resultsPanel)
        setupShadow(for: prefPanel, cornerRadius: panelCornerRadius)
        setupShadow(for: resultsPanel, cornerRadius: panelCornerRadius)
        
        prefWidthConstraint = prefPanel.widthAnchor.constraint(equalToConstant: 360)
        prefWidthConstraint.priority = UILayoutPriority(999)
        prefWidthConstraint.isActive = true
        
        prefHeightConstraint = prefPanel.heightAnchor.constraint(equalToConstant: 200)
        prefHeightConstraint.priority = UILayoutPriority(999)
        prefHeightConstraint.isActive = true
        
        resultsWidthConstraint = resultsPanel.widthAnchor.constraint(equalToConstant: 360)
        resultsWidthConstraint.priority = UILayoutPriority(999)
        resultsWidthConstraint.isActive = true
        
        resultsHeightConstraint = resultsPanel.heightAnchor.constraint(equalToConstant: 150)
        resultsHeightConstraint.priority = UILayoutPriority(999)
        resultsHeightConstraint.isActive = true
        
        prefLeadingConstraint = prefPanel.leadingAnchor.constraint(equalTo: floatingLayer.leadingAnchor)
        prefTopConstraint = prefPanel.topAnchor.constraint(equalTo: floatingLayer.topAnchor)
        resultsLeadingConstraint = resultsPanel.leadingAnchor.constraint(equalTo: floatingLayer.leadingAnchor)
        resultsTopConstraint = resultsPanel.topAnchor.constraint(equalTo: floatingLayer.topAnchor)
        
        prefDockedTopConstraint = prefPanel.topAnchor.constraint(equalTo: self.safeAreaLayoutGuide.topAnchor)
        resultsDockedTopConstraint = resultsPanel.topAnchor.constraint(equalTo: self.safeAreaLayoutGuide.topAnchor)
        
        NSLayoutConstraint.activate([
            prefLeadingConstraint, prefTopConstraint,
            resultsLeadingConstraint, resultsTopConstraint
        ])
        
        self.layoutIfNeeded()
        loadWorkspaceState()
        setupGestures()
        
        isWorkspaceReady = true
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        
        guard isWorkspaceReady else { return }
        guard case .none = currentPanAction else { return }
        guard prefLeadingConstraint != nil else { return }
        
        let currentBoundsSize = self.bounds.size
        if currentBoundsSize.width == 0 || currentBoundsSize.height == 0 { return }
        
        if previousBoundsSize != .zero && previousBoundsSize != currentBoundsSize {
            let widthDiff = abs(previousBoundsSize.width - currentBoundsSize.width)
            let heightDiff = abs(previousBoundsSize.height - currentBoundsSize.height)
            
            if widthDiff > rotationDetectThreshold || heightDiff > rotationDetectThreshold {
                repositionPanel(leading: prefLeadingConstraint, top: prefTopConstraint, w: prefWidthConstraint, h: prefHeightConstraint, oldScreenSize: previousBoundsSize, newScreenSize: currentBoundsSize)
                repositionPanel(leading: resultsLeadingConstraint, top: resultsTopConstraint, w: resultsWidthConstraint, h: resultsHeightConstraint, oldScreenSize: previousBoundsSize, newScreenSize: currentBoundsSize)
            }
        }
        
        previousBoundsSize = currentBoundsSize
        
        adjustPanelToFitScreen(leading: prefLeadingConstraint, top: prefTopConstraint, w: prefWidthConstraint, h: prefHeightConstraint)
        adjustPanelToFitScreen(leading: resultsLeadingConstraint, top: resultsTopConstraint, w: resultsWidthConstraint, h: resultsHeightConstraint)
    }
    
    private func repositionPanel(leading: NSLayoutConstraint, top: NSLayoutConstraint, w: NSLayoutConstraint, h: NSLayoutConstraint, oldScreenSize: CGSize, newScreenSize: CGSize) {
        let oldCenterX = leading.constant + (w.constant / 2.0)
        let oldCenterY = top.constant + (h.constant / 2.0)
        let normalizedX = oldCenterX / oldScreenSize.width
        let normalizedY = oldCenterY / oldScreenSize.height
        let newCenterX = normalizedX * newScreenSize.width
        let newCenterY = normalizedY * newScreenSize.height
        leading.constant = newCenterX - (w.constant / 2.0)
        top.constant = newCenterY - (h.constant / 2.0)
    }
    
    private func adjustPanelToFitScreen(leading: NSLayoutConstraint, top: NSLayoutConstraint, w: NSLayoutConstraint, h: NSLayoutConstraint) {
        if self.bounds.width == 0 || self.bounds.height == 0 { return }
        let safeArea = self.safeAreaInsets
        var isModified = false
        
        let maxAvailableWidth = self.bounds.width - safeArea.left - safeArea.right
        if w.constant > maxAvailableWidth && maxAvailableWidth > minPanelWidth {
            w.constant = maxAvailableWidth
            isModified = true
        }
        
        let minLeading = -(w.constant - visibleMargin)
        let maxLeading = self.bounds.width - visibleMargin
        let minTop = safeArea.top + navBarTopMargin
        let maxTop = self.bounds.height - visibleMargin
        
        if leading.constant < minLeading { leading.constant = minLeading; isModified = true }
        else if leading.constant > maxLeading { leading.constant = maxLeading; isModified = true }
        
        if top.constant < minTop { top.constant = minTop; isModified = true }
        else if top.constant > maxTop { top.constant = maxTop; isModified = true }
        
        if isModified { saveWorkspaceState() }
    }
    
    // MARK: - Save & Load
    private func loadWorkspaceState() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "PrefX") != nil {
            prefLeadingConstraint.constant = CGFloat(defaults.float(forKey: "PrefX"))
            prefTopConstraint.constant = CGFloat(defaults.float(forKey: "PrefY"))
            prefWidthConstraint.constant = CGFloat(defaults.float(forKey: "PrefW"))
            prefHeightConstraint.constant = CGFloat(defaults.float(forKey: "PrefH"))
            
            resultsLeadingConstraint.constant = CGFloat(defaults.float(forKey: "ResultsX"))
            resultsTopConstraint.constant = CGFloat(defaults.float(forKey: "ResultsY"))
            resultsWidthConstraint.constant = CGFloat(defaults.float(forKey: "ResultsW"))
            resultsHeightConstraint.constant = CGFloat(defaults.float(forKey: "ResultsH"))
            
            isResultsManuallyResized = defaults.bool(forKey: "ResultsManuallyResized")
            
            let savedPrefState = DockState(rawValue: defaults.integer(forKey: "PrefDockState")) ?? .floating
            let savedResultsState = DockState(rawValue: defaults.integer(forKey: "ResultsDockState")) ?? .floating
            
            // floating以外の状態はアニメーションなしで復元
            if savedPrefState != .floating {
                dockPanel(prefPanel, to: savedPrefState, animated: false)
            }
            if savedResultsState != .floating {
                dockPanel(resultsPanel, to: savedResultsState, animated: false)
            }
        } else {
            let safeArea = self.safeAreaInsets
            let availableW = self.bounds.width - safeArea.left - safeArea.right - (initialHorizontalMargin * 2)
            let availableH = self.bounds.height - safeArea.top - safeArea.bottom - (initialVerticalMargin * 2)
            let actualW = min(maxInitialWidth, availableW)
            let actualH = min(maxInitialHeight, availableH)
            let startX = safeArea.left + (availableW + (initialHorizontalMargin * 2) - actualW) / 2
            let startY = safeArea.top + (availableH + (initialVerticalMargin * 2) - actualH) / 2
            
            prefLeadingConstraint.constant = startX
            prefTopConstraint.constant = startY
            prefWidthConstraint.constant = actualW
            prefHeightConstraint.constant = actualH
            
            resultsLeadingConstraint.constant = startX
            resultsTopConstraint.constant = startY
            resultsWidthConstraint.constant = actualW
            resultsHeightConstraint.constant = actualH
        }
    }
    
    private func saveWorkspaceState() {
        let defaults = UserDefaults.standard
        defaults.set(Float(prefLeadingConstraint.constant), forKey: "PrefX")
        defaults.set(Float(prefTopConstraint.constant), forKey: "PrefY")
        defaults.set(Float(prefWidthConstraint.constant), forKey: "PrefW")
        defaults.set(Float(prefHeightConstraint.constant), forKey: "PrefH")
        
        defaults.set(Float(resultsLeadingConstraint.constant), forKey: "ResultsX")
        defaults.set(Float(resultsTopConstraint.constant), forKey: "ResultsY")
        defaults.set(Float(resultsWidthConstraint.constant), forKey: "ResultsW")
        defaults.set(Float(resultsHeightConstraint.constant), forKey: "ResultsH")
        
        defaults.set(isResultsManuallyResized, forKey: "ResultsManuallyResized")
        defaults.set(prefDockState.rawValue, forKey: "PrefDockState")
        defaults.set(resultsDockState.rawValue, forKey: "ResultsDockState")
    }
    
    func updateResultsPanelHeight(_ targetHeight: CGFloat) {
        if isResultsManuallyResized { return }
        let newHeight = max(1, targetHeight)
        self.resultsHeightConstraint.constant = newHeight
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut, animations: {
            self.layoutIfNeeded()
        })
    }
    
    private func setupGestures() {
        let prefPan = UILongPressGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        prefPan.minimumPressDuration = longPressDuration
        // ジェスチャーデリゲートを設定
        prefPan.delegate = self
        prefPanel.addGestureRecognizer(prefPan)
        
        let resultsPan = UILongPressGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        resultsPan.minimumPressDuration = longPressDuration
        // ジェスチャーデリゲートを設定
        resultsPan.delegate = self
        resultsPanel.addGestureRecognizer(resultsPan)
    }
    
    // パネルの移動・リサイズ処理
    @objc private func handlePan(_ recognizer: UILongPressGestureRecognizer) {
        guard let draggedView = recognizer.view else { return }
        
        let isPref = (draggedView == prefPanel)
        
        let leadingConstraint = isPref ? prefLeadingConstraint : resultsLeadingConstraint
        let topConstraint = isPref ? prefTopConstraint : resultsTopConstraint
        let wConstraint = isPref ? prefWidthConstraint : resultsWidthConstraint
        let hConstraint = isPref ? prefHeightConstraint : resultsHeightConstraint
        
        switch recognizer.state {
        case .began:
            let currentState = isPref ? prefDockState : resultsDockState
            let touchLocInSelf = recognizer.location(in: self)
            let loc = recognizer.location(in: draggedView)
            
            draggedView.layer.borderColor = self.tintColor.cgColor
            draggedView.layer.borderWidth = activeBorderWidth
            
            initialPanLeading = leadingConstraint!.constant
            initialPanTop = topConstraint!.constant

            // 触覚フィードバックの基準位置を現在のフレームに設定
            lastHapticFrame = draggedView.frame

            // 1. リサイズ対象のエッジ判定
            var edges: UIRectEdge = []
            if loc.x < resizeEdgeWidth { edges.insert(.left) }
            if loc.x > draggedView.bounds.width - resizeEdgeWidth { edges.insert(.right) }
            if loc.y < resizeEdgeWidth { edges.insert(.top) }
            if loc.y > draggedView.bounds.height - resizeEdgeWidth { edges.insert(.bottom) }
            
            // ドッキング中は内側の境界辺のみリサイズ対象とする
            if currentState == .dockedRight {
                edges = edges.contains(.left) ? [.left] : []
            } else if currentState == .dockedLeft {
                edges = edges.contains(.right) ? [.right] : []
            } else if currentState == .dockedBottom {
                edges = edges.contains(.top) ? [.top] : []
            }
            
            // 2. リサイズまたは移動モードを決定
            if !edges.isEmpty {
                // 境界辺を掴んだ場合: リサイズモード
                currentPanAction = .resize(edges: edges)
                initialResizeWidth = wConstraint!.constant
                initialResizeHeight = hConstraint!.constant
                if !isPref { isResultsManuallyResized = true }
                gestureStartLocation = touchLocInSelf
                
                // リサイズ時は触覚フィードバックと枠線表示のみ適用
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
                
                draggedView.layer.cornerRadius = self.panelCornerRadius
            } else {
                // パネル中央付近を掴んだ場合: 移動モード
                currentPanAction = .move
                gestureStartLocation = touchLocInSelf
                
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
                
                // 移動時は半透明とドロップシャドウを適用
                draggedView.alpha = self.draggingAlpha
                draggedView.layer.shadowOpacity = 0.4
                draggedView.layer.shadowOffset = CGSize(width: 0, height: 12)
                draggedView.layer.shadowRadius = 15
                draggedView.layer.cornerRadius = self.panelCornerRadius
                
                if currentState == .floating {
                     floatingLayer.bringSubviewToFront(draggedView)
                }
            }
            
        case .changed:
            let currentLocation = recognizer.location(in: self)
            let translation = CGPoint(
                x: currentLocation.x - gestureStartLocation.x,
                y: currentLocation.y - gestureStartLocation.y
            )
            
            switch currentPanAction {
            case .move:
                let currentState = isPref ? prefDockState : resultsDockState
                
                if currentState != .floating {
                    draggedView.transform = CGAffineTransform(translationX: translation.x, y: translation.y)
                } else {
                    var adjustedTranslationY = translation.y
                    let limitTop = self.safeAreaInsets.top
                    if initialPanTop + adjustedTranslationY < limitTop {
                        adjustedTranslationY = limitTop - initialPanTop
                    }
                    draggedView.transform = CGAffineTransform(translationX: translation.x, y: adjustedTranslationY)
                }
                
                // ゴーストプレビュー処理
                var targetPreviewFrame: CGRect? = nil
                
                if currentLocation.x >= self.bounds.width - dockEdgeThreshold {
                    let w = wConstraint!.constant
                    targetPreviewFrame = CGRect(x: self.bounds.width - w, y: self.safeAreaInsets.top, width: w, height: self.bounds.height - self.safeAreaInsets.top)
                } else if currentLocation.x <= dockEdgeThreshold {
                    let w = wConstraint!.constant
                    targetPreviewFrame = CGRect(x: 0, y: self.safeAreaInsets.top, width: w, height: self.bounds.height - self.safeAreaInsets.top)
                } else if currentLocation.y >= self.bounds.height - dockEdgeThreshold {
                    let h = hConstraint!.constant
                    targetPreviewFrame = CGRect(x: 0, y: self.bounds.height - h, width: self.bounds.width, height: h)
                }
                
                if let frame = targetPreviewFrame {
                    if self.dockPreviewView.alpha == 0 {
                        self.dockPreviewView.frame = frame
                        UIView.animate(withDuration: 0.2) { self.dockPreviewView.alpha = 1.0 }
                    } else {
                        UIView.animate(withDuration: 0.1) { self.dockPreviewView.frame = frame }
                    }
                } else {
                    if self.dockPreviewView.alpha > 0 {
                        UIView.animate(withDuration: 0.2) { self.dockPreviewView.alpha = 0 }
                    }
                }
                
            case .resize(let edges):
                let currentState = isPref ? prefDockState : resultsDockState
                
                var newWidth = initialResizeWidth
                var newHeight = initialResizeHeight
                
                // 1. 純粋に「移動量」から新しいサイズを計算
                if edges.contains(.right) { newWidth += translation.x }
                if edges.contains(.bottom) { newHeight += translation.y }
                if edges.contains(.left) { newWidth -= translation.x }
                if edges.contains(.top) { newHeight -= translation.y }
                
                // 2. 最小サイズのガード
                if newWidth < minPanelWidth { newWidth = minPanelWidth }
                if newHeight < minPanelHeight { newHeight = minPanelHeight }
                
                // ドッキング中のみ最大サイズ制限を適用
                if currentState != .floating {
                    let maxWidth = self.bounds.width - 50
                    let maxHeight = self.bounds.height - 50 - self.safeAreaInsets.top
                    let effectiveMaxWidth = max(maxWidth, initialResizeWidth)
                    let effectiveMaxHeight = max(maxHeight, initialResizeHeight)
                    
                    if newWidth > effectiveMaxWidth { newWidth = effectiveMaxWidth }
                    if newHeight > effectiveMaxHeight { newHeight = effectiveMaxHeight }
                }
                
                // 3. 幅・高さの制約を更新
                wConstraint!.constant = newWidth
                hConstraint!.constant = newHeight
                
                // 4. 浮遊中なら、座標（Top / Leading）も合わせて補正する
                if currentState == .floating {
                    var newLeading = initialPanLeading
                    var newTop = initialPanTop
                    
                    if edges.contains(.left) { newLeading += translation.x }
                    if edges.contains(.top) { newTop += translation.y }
                    
                    // 上端ガード（浮遊時のみ）
                    let limitTop = self.safeAreaInsets.top
                    if edges.contains(.top) && newTop < limitTop {
                        newTop = limitTop
                        hConstraint!.constant = (initialPanTop + initialResizeHeight) - limitTop
                    }
                    
                    // 浮遊時は最小サイズ下限のみ補正
                    if newWidth == minPanelWidth && edges.contains(.left) { newLeading = initialPanLeading + (initialResizeWidth - minPanelWidth) }
                    if newHeight == minPanelHeight && edges.contains(.top) { newTop = initialPanTop + (initialResizeHeight - minPanelHeight) }
                    
                    leadingConstraint!.constant = newLeading
                    topConstraint!.constant = newTop
                }
                
                // レイアウトを即時更新
                self.layoutIfNeeded()
                
            case .none: break
            }
            
            // パネルの実際の移動・サイズ変化量に基づいて触覚フィードバックを実行
            let currentFrame = draggedView.frame
            let moveDist = hypot(currentFrame.midX - lastHapticFrame.midX, currentFrame.midY - lastHapticFrame.midY)
            let resizeDist = hypot(currentFrame.width - lastHapticFrame.width, currentFrame.height - lastHapticFrame.height)
            
            if max(moveDist, resizeDist) >= hapticTickDistance {
                selectionFeedback.selectionChanged()
                selectionFeedback.prepare()
                lastHapticFrame = currentFrame
            }
            
        case .ended, .cancelled:
            let currentLocation = recognizer.location(in: self)
            let translation = CGPoint(
                x: currentLocation.x - gestureStartLocation.x,
                y: currentLocation.y - gestureStartLocation.y
            )
            var isMove = false
            if case .move = currentPanAction { isMove = true }
            
            let currentState = isPref ? prefDockState : resultsDockState
            
            // 操作終了時のクリーンアップ
            draggedView.layer.borderWidth = 0.0
            UIView.animate(withDuration: 0.2) {
                self.dockPreviewView.alpha = 0
            }
            
            if isMove {
                // 最優先判定：ドッキングエリアでの指離し
                var targetDockState: DockState? = nil
                
                if currentLocation.x >= self.bounds.width - dockEdgeThreshold {
                    targetDockState = .dockedRight
                } else if currentLocation.x <= dockEdgeThreshold {
                    targetDockState = .dockedLeft
                } else if currentLocation.y >= self.bounds.height - dockEdgeThreshold {
                    targetDockState = .dockedBottom
                }
                
                if let target = targetDockState {
                    if currentState == target {
                        impactFeedback.impactOccurred()
                        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5, options: .curveEaseOut, animations: {
                            draggedView.transform = .identity
                            draggedView.alpha = 1.0
                            draggedView.layer.shadowOpacity = 0
                            draggedView.layer.cornerRadius = 0
                        })
                    } else {
                        draggedView.transform = .identity
                        dockPanel(draggedView, to: target)
                        saveWorkspaceState()
                    }
                    currentPanAction = .none
                    return
                }
                
                // ドッキングエリア外での指離し時はアンドック
                if currentState != .floating {
                    let finalAbsoluteFrame = draggedView.convert(draggedView.bounds, to: self)
                    draggedView.transform = .identity
                    undockPanel(draggedView, finalAbsoluteFrame: finalAbsoluteFrame)
                    saveWorkspaceState()
                    currentPanAction = .none
                    return
                }
                
                // 浮遊中だった場合の着地判定（バウンスバック）
                let safeArea = self.safeAreaInsets
                let limitTop = safeArea.top
                
                var finalTranslationY = translation.y
                if initialPanTop + finalTranslationY < limitTop {
                    finalTranslationY = limitTop - initialPanTop
                }
                
                draggedView.transform = .identity
                leadingConstraint!.constant = initialPanLeading + translation.x
                topConstraint!.constant = initialPanTop + finalTranslationY
                self.layoutIfNeeded()
                
                var needsBounceBack = false
                let minLeading = -(draggedView.bounds.width - visibleMargin)
                let maxLeading = self.bounds.width - visibleMargin
                let minTop = safeArea.top + navBarTopMargin - (draggedView.bounds.height - visibleMargin)
                let maxTop = self.bounds.height - visibleMargin
                
                if leadingConstraint!.constant < minLeading { leadingConstraint!.constant = minLeading; needsBounceBack = true }
                else if leadingConstraint!.constant > maxLeading { leadingConstraint!.constant = maxLeading; needsBounceBack = true }
                
                if topConstraint!.constant < minTop { topConstraint!.constant = minTop; needsBounceBack = true }
                else if topConstraint!.constant > maxTop { topConstraint!.constant = maxTop; needsBounceBack = true }
                
                if needsBounceBack {
                    impactFeedback.impactOccurred()
                    UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5, options: .curveEaseOut, animations: {
                        self.layoutIfNeeded()
                        draggedView.alpha = 1.0
                        draggedView.layer.shadowOpacity = 0.15
                        draggedView.layer.shadowOffset = CGSize(width: 0, height: 2)
                        draggedView.layer.shadowRadius = 4
                    }) { _ in self.saveWorkspaceState() }
                } else {
                    UIView.animate(withDuration: 0.2) {
                        draggedView.alpha = 1.0
                        draggedView.layer.shadowOpacity = 0.15
                        draggedView.layer.shadowOffset = CGSize(width: 0, height: 2)
                        draggedView.layer.shadowRadius = 4
                    }
                    self.saveWorkspaceState()
                }
                currentPanAction = .none
                
            } else {
                // リサイズ操作の終了処理
                
                // ドッキング中リサイズはそのまま確定
                if currentState != .floating {
                    UIView.animate(withDuration: 0.2) {
                        self.layoutIfNeeded()
                        draggedView.layer.cornerRadius = 0
                    }
                    self.saveWorkspaceState()
                    currentPanAction = .none
                    return
                }

                // 浮遊中リサイズの終了位置補正
                let safeArea = self.safeAreaInsets
                let limitLeft: CGFloat = visibleMargin
                let limitRight: CGFloat = self.bounds.width - visibleMargin
                let limitTop: CGFloat = safeArea.top + navBarTopMargin + visibleMargin
                let limitBottom: CGFloat = self.bounds.height - visibleMargin
                
                let currentRight = leadingConstraint!.constant + wConstraint!.constant
                let currentBottom = topConstraint!.constant + hConstraint!.constant
                
                var needsBounceBack = false
                
                if currentRight < limitLeft { wConstraint!.constant = limitLeft - leadingConstraint!.constant; needsBounceBack = true }
                if leadingConstraint!.constant > limitRight {
                    let currentFixedRight = leadingConstraint!.constant + wConstraint!.constant
                    leadingConstraint!.constant = limitRight
                    wConstraint!.constant = currentFixedRight - limitRight
                    needsBounceBack = true
                }
                if currentBottom < limitTop { hConstraint!.constant = limitTop - topConstraint!.constant; needsBounceBack = true }
                if topConstraint!.constant > limitBottom {
                    let currentFixedBottom = topConstraint!.constant + hConstraint!.constant
                    topConstraint!.constant = limitBottom
                    hConstraint!.constant = currentFixedBottom - limitBottom
                    needsBounceBack = true
                }
                
                if wConstraint!.constant < minPanelWidth { wConstraint!.constant = minPanelWidth; needsBounceBack = true }
                if hConstraint!.constant < minPanelHeight { hConstraint!.constant = minPanelHeight; needsBounceBack = true }
                
                if needsBounceBack {
                    impactFeedback.impactOccurred()
                    UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5, options: .curveEaseOut, animations: {
                        self.layoutIfNeeded()
                        draggedView.alpha = 1.0
                        draggedView.layer.shadowOpacity = 0.15
                        draggedView.layer.shadowOffset = CGSize(width: 0, height: 2)
                        draggedView.layer.shadowRadius = 4
                    }) { _ in self.saveWorkspaceState() }
                } else {
                    UIView.animate(withDuration: 0.2) {
                        draggedView.alpha = 1.0
                        draggedView.layer.shadowOpacity = 0.15
                        draggedView.layer.shadowOffset = CGSize(width: 0, height: 2)
                        draggedView.layer.shadowRadius = 4
                    }
                    self.saveWorkspaceState()
                }
                currentPanAction = .none
            }
            
        default: break
        }
    }
    
    // 指定位置へのドッキング実行
    private func dockPanel(_ panel: UIView, to state: DockState, animated: Bool = true) {
        let isPref = (panel == prefPanel)
        if isPref { prefDockState = state } else { resultsDockState = state }
        
        let leading = isPref ? prefLeadingConstraint : resultsLeadingConstraint
        let top = isPref ? prefTopConstraint : resultsTopConstraint
        let wConstraint = isPref ? prefWidthConstraint : resultsWidthConstraint
        let hConstraint = isPref ? prefHeightConstraint : resultsHeightConstraint
        
        // セーフエリアTop制約
        let dockedTop = isPref ? prefDockedTopConstraint : resultsDockedTopConstraint
        
        // 1. 浮遊用の座標ルールを無効化する
        leading?.isActive = false
        top?.isActive = false
        dockedTop?.isActive = false
        
        // ドッキング時の最大サイズ制限を適用
        let maxWidth = self.bounds.width - 50
        let maxHeight = self.bounds.height - 50 - self.safeAreaInsets.top
        
        // 2. ドッキング方向に応じて幅・高さの制約を切り替え
        if state == .dockedLeft || state == .dockedRight {
            if let w = wConstraint, w.constant > maxWidth {
                w.constant = maxWidth // 制限幅内に収める
            }
            wConstraint?.isActive = true
            hConstraint?.isActive = false
        } else if state == .dockedBottom {
            if let h = hConstraint, h.constant > maxHeight {
                h.constant = maxHeight // 制限高さ内に収める
            }
            wConstraint?.isActive = false
            hConstraint?.isActive = true
        }
        
        // 3. 浮遊レイヤーから対象StackViewへ移動
        panel.removeFromSuperview()
        
        if state == .dockedRight {
            horizontalDockStackView.addArrangedSubview(panel)
        } else if state == .dockedLeft {
            horizontalDockStackView.insertArrangedSubview(panel, at: 0)
        } else if state == .dockedBottom {
            verticalDockStackView.addArrangedSubview(panel)
        }
        
        // StackView追加後にTop制約を有効化
        if state == .dockedLeft || state == .dockedRight {
            dockedTop?.isActive = true
        }
        
        // 4. アニメーションと状態通知
        if animated {
            impactFeedback.impactOccurred(intensity: 1.0)
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5, options: .curveEaseOut, animations: {
                panel.layer.shadowOpacity = 0
                panel.layer.cornerRadius = 0
                panel.alpha = 1.0
                
                self.onDockStateChanged?(panel, state)
                self.layoutIfNeeded()
            })
        } else {
            panel.layer.shadowOpacity = 0
            panel.layer.cornerRadius = 0
            panel.alpha = 1.0
            self.layoutIfNeeded()
            
            DispatchQueue.main.async {
                self.onDockStateChanged?(panel, state)
            }
        }
    }
    
    // アンドック実行（浮遊状態へ戻す）
    private func undockPanel(_ panel: UIView, finalAbsoluteFrame: CGRect) {
        let isPref = (panel == prefPanel)
        if isPref { prefDockState = .floating } else { resultsDockState = .floating }
        
        let leading = isPref ? prefLeadingConstraint : resultsLeadingConstraint
        let top = isPref ? prefTopConstraint : resultsTopConstraint
        let wConstraint = isPref ? prefWidthConstraint : resultsWidthConstraint
        let hConstraint = isPref ? prefHeightConstraint : resultsHeightConstraint
                
        panel.removeFromSuperview()
        floatingLayer.addSubview(panel)
        
        leading?.constant = finalAbsoluteFrame.minX
        top?.constant = finalAbsoluteFrame.minY
        
        leading?.isActive = true
        top?.isActive = true
        wConstraint?.isActive = true
        hConstraint?.isActive = true
        
        selectionFeedback.selectionChanged()
        UIView.animate(withDuration: 0.2) {
            panel.layer.shadowOpacity = 0.15
            panel.layer.shadowOffset = CGSize(width: 0, height: 2)
            panel.layer.shadowRadius = 4
            panel.layer.cornerRadius = self.panelCornerRadius
            panel.alpha = 1.0
            
            self.onDockStateChanged?(panel, .floating)
            self.layoutIfNeeded()
        }
    }
    
    private func setupShadow(for panel: UIView, cornerRadius: CGFloat) {
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.15
        panel.layer.shadowOffset = CGSize(width: 0, height: 2)
        panel.layer.shadowRadius = 4
        panel.layer.masksToBounds = false
        panel.layer.cornerRadius = cornerRadius
    }
}

// MARK: - UIGestureRecognizerDelegate
extension DockingWorkspaceView: UIGestureRecognizerDelegate {
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // UIControl上のタッチではパネル移動ジェスチャーを無効化
        var currentView = touch.view
        while let view = currentView {
            if view is UIControl {
                return false
            }
            currentView = view.superview
        }
        
        return true
    }
}
