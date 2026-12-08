//
//  MainViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import PhotosUI
import UniformTypeIdentifiers

class MainViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    
    var ongoingAnalysisVC: AnalysisViewController?
    var allLogs: [ResultsLog] = []
    var displayedLogs: [ResultsLog] = []
    let logKey = Constants.logKey
    // MARK: - Navigation Bar Buttons
    private var selectBarButton: UIBarButtonItem!
    private var shareBarButton: UIBarButtonItem!
    private var currentButtonsAxis: NSLayoutConstraint.Axis?
    private var landscapeModelMinWidthConstraint: NSLayoutConstraint?
    private var landscapeModelMaxWidthConstraint: NSLayoutConstraint?
        
    @IBOutlet weak var buttonsStackView: UIStackView!
    @IBOutlet weak var buttonsInnerStackView: UIStackView!
    @IBOutlet weak var modelIconStackView: UIStackView!
    @IBOutlet weak var modelIconImageView: UIImageView!
    @IBOutlet weak var modelLabel: UILabel!
    @IBOutlet weak var movieFileButton: UIButton!
    @IBOutlet weak var stillImageButton: UIButton!
    @IBOutlet weak var logTableView: UITableView!
    @IBOutlet weak var shareButton: UIButton!
    @IBOutlet weak var deleteButton: UIButton!
    @IBOutlet weak var selectButton: UIButton!
    
    @IBAction func tapRealtimeButton(_ sender: Any) {
        gotoRealtimeAnalysisView()
    }
    
    @IBAction func tapMovieFileButton(_ sender: Any) {
        openMovieFilePicker()
    }
    
    @IBAction func tapStillImageButton(_ sender: Any) {
        openStillImagePicker()
    }
    
    @IBAction func tapPreferenceButton(_ sender: Any) {
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "preferenceContainerViewController") else {
            self.debugLog("preferenceContainerViewControllerが見つかりません")
            return
        }
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    @IBAction func tapShareButton(_ sender: UIButton) {
        shareSelectedLogs(sender: sender)
    }
    
    @IBAction func tapDeleteButton(_ sender: UIButton) {
        doDelete()
    }
    
    @IBAction func tapSelectButton(_ sender: UIButton) {
        toggleSelectionMode()
    }
    
    

    override func viewDidLoad() {
        super.viewDidLoad()
        
        registerInitialSettings()
        logTableView.delegate = self
        logTableView.dataSource = self
        
        // 編集時の複数選択を有効化
        logTableView.allowsMultipleSelectionDuringEditing = true
        // 初期状態では共有・削除ボタンを非表示
        shareButton.isHidden = true
        deleteButton.isHidden = true

        setupModelAreaTapGesture()
        setupResponsiveLayoutConstraints()
    }
    
    private func setupResponsiveLayoutConstraints() {
        let minWidth = modelIconStackView.widthAnchor.constraint(greaterThanOrEqualToConstant: 100)
        minWidth.priority = UILayoutPriority(999)
        landscapeModelMinWidthConstraint = minWidth
        
        let maxWidth = modelIconStackView.widthAnchor.constraint(lessThanOrEqualTo: buttonsStackView.widthAnchor, multiplier: 0.3)
        maxWidth.priority = UILayoutPriority(999)
        landscapeModelMaxWidthConstraint = maxWidth
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        loadLogs()
        updateMainIcon()
        updateMovieButton()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        
        // モデル増減があればアラート表示
        ModelManager.shared.presentSyncAlertIfNeeded(on: self)
    }
    
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        
        // 画面サイズに応じてスタックの向きと幅制約を切り替え
        let currentSize = self.view.bounds.size
        guard currentSize.width > 0, currentSize.height > 0 else { return }
        
        let newAxis: NSLayoutConstraint.Axis = currentSize.width > currentSize.height ? .horizontal : .vertical
        guard currentButtonsAxis != newAxis else { return }
        currentButtonsAxis = newAxis
        
        let isHorizontal = (newAxis == .horizontal)
        buttonsStackView.axis = newAxis
        buttonsStackView.alignment = isHorizontal ? .center : .fill
        buttonsStackView.spacing = isHorizontal ? 12 : 8
        buttonsInnerStackView.axis = newAxis
        
        landscapeModelMinWidthConstraint?.isActive = isHorizontal
        landscapeModelMaxWidthConstraint?.isActive = isHorizontal
    }
    
    // MARK: - 複数削除のメインロジック
    private func doDelete() {
        // 1. 選択されている行のインデックスを取得
        guard let selectedIndexPaths = logTableView.indexPathsForSelectedRows, !selectedIndexPaths.isEmpty else {
            let alert = UIAlertController(
                title: NSLocalizedString("common.error", comment: ""),
                message: NSLocalizedString("main.history.delete.select_error", comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.ok", comment: ""), style: .default))
            self.present(alert, animated: true)
            return
        }
        
        // 2. 削除確認ダイアログを表示
        let alert = UIAlertController(
            title: NSLocalizedString("main.history.delete.title", comment: ""),
            message: String(format: NSLocalizedString("main.history.delete.confirm_multiple", comment: ""), selectedIndexPaths.count),
            preferredStyle: .alert
        )
        
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel)
        let deleteAction = UIAlertAction(title: NSLocalizedString("common.delete", comment: ""), style: .destructive) { [weak self] _ in
            self?.performMultipleDeletion(for: selectedIndexPaths)
        }
        
        alert.addAction(cancelAction)
        alert.addAction(deleteAction)
        self.present(alert, animated: true)
    }
    
    private func performMultipleDeletion(for indexPaths: [IndexPath]) {
        // インデックスずれ防止のため降順（後ろから）で削除
        let sortedIndexPaths = indexPaths.sorted { $0.row > $1.row }
        
        for indexPath in sortedIndexPaths {
            let logToDelete = displayedLogs[indexPath.row]
            
            // 1. 表示用の配列から削除
            displayedLogs.remove(at: indexPath.row)
            
            // 2. 保存用配列（allLogs）からも削除
            if let indexInAllLogs = allLogs.firstIndex(where: { $0.date == logToDelete.date }) {
                allLogs.remove(at: indexInAllLogs)
            }
        }
        
        // 3. 最新の配列をUserDefaultsに保存
        if let encodedData = try? JSONEncoder().encode(allLogs) {
            UserDefaults.standard.set(encodedData, forKey: logKey)
        }
        
        // 4. テーブルビューからアニメーション付きで削除
        logTableView.deleteRows(at: sortedIndexPaths, with: .fade)
        
        // 5. 空メッセージを更新
        updateEmptyMessage()
        
        // 6. 選択モードを解除
        toggleSelectionMode()
    }
    
    
    // MARK: - 選択モードの切り替え
    private func toggleSelectionMode() {
        let willEdit = !logTableView.isEditing
        
        // 1. テーブルビューを編集モードに切り替え
        logTableView.setEditing(willEdit, animated: true)
        
        // アニメーション前にレイアウトを確定
        self.view.layoutIfNeeded()
        
        if willEdit {
            selectButton.tintColor = .systemPink
            
            // 表示状態と透明度をアニメーションで切り替え
            UIView.animate(withDuration: 0.3) {
                self.shareButton.isHidden = false
                self.deleteButton.isHidden = false
                self.shareButton.alpha = 1
                self.deleteButton.alpha = 1
                self.view.layoutIfNeeded() // 幅を縮小
            }
            
        } else {
            selectButton.tintColor = .systemBlue
            
            UIView.animate(withDuration: 0.3) {
                self.shareButton.isHidden = true
                self.deleteButton.isHidden = true
                self.shareButton.alpha = 0
                self.deleteButton.alpha = 0
                self.view.layoutIfNeeded() // 幅を復元
            }
        }
    }
    
    // MARK: - CSV Export & Share (MainViewController / 複数件対応)
    private func shareSelectedLogs(sender: UIButton) {
        guard let selectedIndexPaths = logTableView.indexPathsForSelectedRows, !selectedIndexPaths.isEmpty else {
            let alert = UIAlertController(
                title: NSLocalizedString("common.error", comment: ""),
                message: NSLocalizedString("main.history.export.select_error", comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.ok", comment: ""), style: .default))
            self.present(alert, animated: true)
            return
        }
        
        // 1. 選択されたログの配列を作成
        let selectedLogs = selectedIndexPaths.map { displayedLogs[$0.row] }
        
        // 2. 選択ログからCSVファイルを生成
        guard let csvURL = CSVExporter.generateCSV(from: selectedLogs) else { return }
        
        // 3. 共有シートを表示
        let activityVC = UIActivityViewController(activityItems: [csvURL], applicationActivities: nil)
        activityVC.popoverPresentationController?.sourceView = sender
        activityVC.popoverPresentationController?.sourceRect = sender.bounds
        
        self.present(activityVC, animated: true) {
            self.toggleSelectionMode() // 終わったら選択モード解除
        }
    }


    // MARK: - 初期設定の登録
    private func registerInitialSettings() {
        let defaultSettings: [String: Any] = [
            Constants.accuracyKey: Constants.defaultAccuracy,
            Constants.overlapKey: Constants.defaultOverlap,
            Constants.frameIntervalKey: Constants.defaultFrameInterval,
            Constants.boxWidthKey: Constants.defaultBoxWidth,
            Constants.fontSizeKey: Constants.defaultFontSize,
            Constants.transparencyKey: Constants.defaultTransparency,
            Constants.lineModeKey: Constants.defaultLineMode,
            Constants.showCountingLineKey: Constants.defaultShowCountingLine,
            Constants.showTotalKey: Constants.defaultShowTotal,
            Constants.feedbackKey: Constants.defaultFeedback,
            Constants.showAllLabelsKey: Constants.defaultShowAllLabels,
            Constants.frameColorKey: Constants.defaultFrameColor,
            Constants.showConfidenceScoreKey: Constants.defaultShowConfidenceScore,
            Constants.selectedModelKey: ModelManager.shared.safeDefaultModelID
        ]
        UserDefaults.standard.register(defaults: defaultSettings)
    }
    
    // MARK: - モデルエリアのタップ設定
    private func setupModelAreaTapGesture() {
        // 画像とラベルのタップ判定を有効化
        modelIconImageView.isUserInteractionEnabled = true
        modelLabel.isUserInteractionEnabled = true
        
        // アイコンのタップジェスチャー
        let iconTap = UITapGestureRecognizer(target: self, action: #selector(didTapModelArea))
        modelIconImageView.addGestureRecognizer(iconTap)
        
        // ラベルのタップジェスチャー
        let labelTap = UITapGestureRecognizer(target: self, action: #selector(didTapModelArea))
        modelLabel.addGestureRecognizer(labelTap)
    }
    
    @objc private func didTapModelArea() {
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "ModelListViewController") as? ModelListViewController else {
            return
        }
        
        vc.onModelChanged = { [weak self] in
            self?.updateMainIcon()
        }
        
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    func loadLogs() {
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        
        // 履歴読み込み中にローディング表示
        self.showLoadingOverlay(message: NSLocalizedString("main.history.loading", comment: ""))
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            var loadedLogs: [ResultsLog] = []
            if let data = UserDefaults.standard.data(forKey: self.logKey),
               let decoded = try? JSONDecoder().decode([ResultsLog].self, from: data) {
                loadedLogs = decoded
            }
            
            DispatchQueue.main.async {
                self.allLogs = loadedLogs
                
                self.displayedLogs = loadedLogs.filter { log in
                    let logModelID = log.modelID ?? ModelManager.shared.safeDefaultModelID
                    return logModelID == currentModelID
                }
                
                self.logTableView.reloadData()
                self.updateEmptyMessage()
                self.hideLoadingOverlay()
            }
        }
    }
    
    // MARK: - メインアイコンの更新メソッド
    private func updateMainIcon() {
        guard let mainIconImageView = modelIconImageView else { return }
        
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let iconImage = IconProvider.getIcon(for: Constants.totalLabelString, modelID: currentModelID)
        
        mainIconImageView.image = iconImage
        mainIconImageView.layer.cornerRadius = 20
        mainIconImageView.clipsToBounds = true
        
        // モデル表示名をラベルへ反映
        if let modelLabel = self.modelLabel {
            if let modelInfo = ModelManager.shared.models.first(where: { $0.id == currentModelID }) {
                modelLabel.text = modelInfo.localizedDisplayName
            } else {
                // ModelManager未登録時はIDをそのまま表示
                modelLabel.text = currentModelID
            }
            modelIconStackView.setNeedsLayout()
            buttonsStackView.setNeedsLayout()
        }
    }
    
    // MARK: - 履歴なしメッセージの管理
    func updateEmptyMessage() {
        if displayedLogs.isEmpty {
            let emptyLabel = UILabel()
            emptyLabel.text = NSLocalizedString("main.history.empty", comment: "")
            emptyLabel.textColor = .systemGray
            emptyLabel.textAlignment = .center
            emptyLabel.font = UIFont.systemFont(ofSize: 18, weight: .medium)
            
            logTableView.backgroundView = emptyLabel
            logTableView.separatorStyle = .none
            selectButton.isHidden = true
        } else {
            logTableView.backgroundView = nil
            logTableView.separatorStyle = .singleLine
            selectButton.isHidden = false
        }
    }
    
    // --- 以下、既存の遷移メソッド ---
    func gotoRealtimeAnalysisView(){
        let vc = getAnalysysViewController()
        vc.currentMode = .camera
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    func gotoVideoFileAnalysisView(with videoURL: URL) {
        let vc = getAnalysysViewController()
        vc.currentMode = .movieFile
        vc.videoURL = videoURL
        self.ongoingAnalysisVC = vc
        
        vc.onMovieStateChanged = { [weak self] in
            self?.updateMovieButton()
        }
        
        self.navigationController?.pushViewController(vc, animated: true)
    }
    
    private func getAnalysysViewController() -> AnalysisViewController{
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "AnalysisViewController") as? AnalysisViewController else {
            fatalError("error: AnalysisViewController not found")
        }
        return vc
    }
    
    func openMovieFilePicker(){
        // カウント中または完了済みの解析画面があれば復帰
        if let ongoingVC = self.ongoingAnalysisVC, (ongoingVC.isCountingVideo || ongoingVC.hasCompletedVideo) {
            self.debugLog("進行中の解析画面へ復帰")
            self.navigationController?.pushViewController(ongoingVC, animated: true)
            return
        }
        
        if let _ = self.ongoingAnalysisVC {
            self.ongoingAnalysisVC = nil
        }
        
        var config = PHPickerConfiguration()
        config.filter = .videos
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }
    
    func openStillImagePicker(){
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .images // 静止画のみ選択可
        
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }
    
    func gotoStillImageAnalysisView(with image: UIImage, fileName: String) {
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "AnalysisViewController") as? AnalysisViewController else { return }
        
        vc.inputImage = image
        vc.currentMode = .stillImage
        
        // ファイル名を渡す
        vc.imageFileName = fileName
        
        self.navigationController?.pushViewController(vc, animated: true)
    }

    func updateMovieButton() {
        
        // 1. Storyboardで設定された現在のフォントを取得
        let currentFont = movieFileButton.titleLabel?.font ?? UIFont.preferredFont(forTextStyle: .body)
        
        var container = AttributeContainer()
        // 2. 取得したフォントをボタンタイトルに適用
        container.font = currentFont
        
        movieFileButton.configuration?.titleAlignment = .center
        
        if let ongoingVC = ongoingAnalysisVC {
            if ongoingVC.isCountingVideo {
                movieFileButton.configuration?.attributedTitle = AttributedString(NSLocalizedString("main.button.video_count_running", comment: ""), attributes: container)
                movieFileButton.tintColor = .systemPink
            } else if ongoingVC.hasCompletedVideo {
                movieFileButton.configuration?.attributedTitle = AttributedString(NSLocalizedString("main.button.video_count_completed", comment: ""), attributes: container)
                movieFileButton.tintColor = .systemPink
            } else {
                movieFileButton.configuration?.attributedTitle = AttributedString(NSLocalizedString("main.button.video_count", comment: ""), attributes: container)
                movieFileButton.tintColor = .systemBlue
            }
        } else {
            movieFileButton.configuration?.attributedTitle = AttributedString(NSLocalizedString("main.button.video_count", comment: ""), attributes: container)
            movieFileButton.tintColor = .systemBlue
        }
    }
    
    // --- TableView Methods ---
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return displayedLogs.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "logCell", for: indexPath)
        let log = displayedLogs[indexPath.row]
        
        cell.detailTextLabel?.text = log.title
        
        let formatter = DateFormatter()
        formatter.dateFormat = "YYYY/MM/dd HH:mm:ss"
        cell.textLabel?.text = formatter.string(from: log.date)
        
        cell.imageView?.image = UIImage(systemName: log.iconName)
        cell.imageView?.tintColor = .systemBlue
        
        return cell
    }
    
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return CGFloat.leastNormalMagnitude
    }
    
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return CGFloat.leastNormalMagnitude
    }
    
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let logToDelete = displayedLogs[indexPath.row]
            displayedLogs.remove(at: indexPath.row)
            
            if let indexInAllLogs = allLogs.firstIndex(where: { $0.date == logToDelete.date }) {
                allLogs.remove(at: indexInAllLogs)
            }
            
            if let encodedData = try? JSONEncoder().encode(allLogs) {
                UserDefaults.standard.set(encodedData, forKey: logKey)
            }
            
            tableView.deleteRows(at: [indexPath], with: .fade)
            updateEmptyMessage()
        }
    }
    
    func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        return NSLocalizedString("common.delete", comment: "")
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if tableView.isEditing { return }

        let selectedLog = displayedLogs[indexPath.row]
        if let detailVC = storyboard?.instantiateViewController(withIdentifier: "LogDetailVC") as? LogDetailViewController {
            detailVC.log = selectedLog
            navigationController?.pushViewController(detailVC, animated: true)
        }
    }
}

// MARK: - 動画/静止画 選択のデリゲート
extension MainViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        
        // 共通拡張メソッドでメディアを抽出して遷移
        self.processPickedMedia(provider: provider) { [weak self] videoURL in
            self?.gotoVideoFileAnalysisView(with: videoURL)
        } onImageLoaded: { [weak self] image, fileName in
            self?.gotoStillImageAnalysisView(with: image, fileName: fileName)
        }
    }
}
