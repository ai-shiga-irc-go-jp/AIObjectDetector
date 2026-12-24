//
//  PreferenceTableViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import SafariServices

class PreferenceTableViewController: UITableViewController {
    
    // 設定変更通知コールバック
    var onSettingsChanged: (() -> Void)?
    
    @IBOutlet weak var modelSelectButton: UIButton!
    @IBOutlet weak var detectThresholdSlider: UISlider!
    @IBOutlet weak var showDetectThresholdSegmentedControl: UISegmentedControl!
    @IBOutlet weak var detectThresholdTextField: UITextField!
    @IBOutlet weak var overlapThresholdSlider: UISlider!
    @IBOutlet weak var overlapThresholdTextField: UITextField!
    @IBOutlet weak var frameIntervalSlider: UISlider!
    @IBOutlet weak var frameIntervalTextField: UITextField!
    @IBOutlet weak var frameColorSegmentedControl: UISegmentedControl!
    @IBOutlet weak var frameLineWidthSlider: UISlider!
    @IBOutlet weak var frameLineWidthTextField: UITextField!
    @IBOutlet weak var labelTextSizeSlider: UISlider!
    @IBOutlet weak var labelTextSizeTextField: UITextField!
    @IBOutlet weak var transparencySlider: UISlider!
    @IBOutlet weak var transparencyTextField: UITextField!
    @IBOutlet weak var countingLineSegmentedControl: UISegmentedControl!
    @IBOutlet weak var showCountingLineSegmentedControl: UISegmentedControl!
    @IBOutlet weak var edgeFrameCountSegmentedControl: UISegmentedControl!
    @IBOutlet weak var showTotalSegmentedControl: UISegmentedControl!
    @IBOutlet weak var feedbackSegmentedControl: UISegmentedControl!
    @IBOutlet weak var alertBorderSegmentedControl: UISegmentedControl!
    @IBOutlet weak var resultsLabelSegmentedControl: UISegmentedControl!
    @IBOutlet weak var versionLabelButton: UIButton!
    
    //小数点二桁以上の変化だけ保存するための一時保存用変数
    private var lastDetectThresholdSliderValue: Float = -1.0
    private var lastOverlapThresholdSliderValue: Float = -1.0

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.keyboardDismissMode = .onDrag
        
        setupSegmentedControlsUI()
        setupSupportFooter()
        loadSettings()
        updateModelButtonDisplay()
        setupVersionLabel()
        setupTextFieldDelegates()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSupportFooterLayoutIfNeeded()
    }

    private func updateSupportFooterLayoutIfNeeded() {
        guard let footer = tableView.tableFooterView else { return }
        let targetWidth = tableView.bounds.width
        guard targetWidth > 0 else { return }
        
        let fittingSize = footer.systemLayoutSizeFitting(
            CGSize(width: targetWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let targetHeight = ceil(fittingSize.height)
        if abs(footer.frame.width - targetWidth) > 0.5 || abs(footer.frame.height - targetHeight) > 0.5 {
            footer.frame = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
            tableView.tableFooterView = footer
        }
    }
    
    // MARK: - 設定の読み込みとUI反映
    
    // MARK: - セグメンテッドコントロールの見た目調整
    private func setupSegmentedControlsUI() {
        // 1. 通常時の文字色
        let normalTextAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.label
        ]
        
        // 2. 選択時の文字色
        let selectedTextAttributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.white
        ]
        
        // 3. 対象のUISegmentedControl一覧
        let segmentedControls = [
            showDetectThresholdSegmentedControl,
            countingLineSegmentedControl,
            showCountingLineSegmentedControl,
            edgeFrameCountSegmentedControl,
            showTotalSegmentedControl,
            feedbackSegmentedControl,
            alertBorderSegmentedControl,
            resultsLabelSegmentedControl,
            frameColorSegmentedControl
        ]
        
        // 4. 各コントロールへ一括適用
        for sc in segmentedControls {
            sc?.setTitleTextAttributes(normalTextAttributes, for: .normal)
            sc?.setTitleTextAttributes(selectedTextAttributes, for: .selected)
        }
    }
    
    
    private func loadSettings() {
        let defaults = UserDefaults.standard
        
        // 保存値がなければデフォルト値を使用
        let accuracy = defaults.object(forKey: Constants.accuracyKey) as? Float ?? Constants.defaultAccuracy
        detectThresholdSlider.value = accuracy
        detectThresholdTextField.text = String(format: "%.2f", accuracy)
        
        let overlap = defaults.object(forKey: Constants.overlapKey) as? Float ?? Constants.defaultOverlap
        overlapThresholdSlider.value = overlap
        overlapThresholdTextField.text = String(format: "%.2f", overlap)
        
        let interval = defaults.object(forKey: Constants.frameIntervalKey) as? Int ?? Constants.defaultFrameInterval
        frameIntervalSlider.value = Float(interval)
        frameIntervalTextField.text = "\(interval)"
        
        let boxWidth = defaults.object(forKey: Constants.boxWidthKey) as? Int ?? Constants.defaultBoxWidth
        frameLineWidthSlider.value = Float(boxWidth)
        frameLineWidthTextField.text = "\(boxWidth)"
        
        let fontSize = defaults.object(forKey: Constants.fontSizeKey) as? Int ?? Constants.defaultFontSize
        labelTextSizeSlider.value = Float(fontSize)
        labelTextSizeTextField.text = "\(fontSize)"
        
        let alpha = defaults.object(forKey: Constants.transparencyKey) as? Float ?? Constants.defaultTransparency
        transparencySlider.value = alpha
        transparencyTextField.text = String(format: "%.2f", alpha)
        
        let lineMode = defaults.object(forKey: Constants.lineModeKey) as? Int ?? Constants.defaultLineMode
        countingLineSegmentedControl.selectedSegmentIndex = lineMode

        let showLine = defaults.object(forKey: Constants.showCountingLineKey) as? Bool ?? Constants.defaultShowCountingLine
        showCountingLineSegmentedControl.selectedSegmentIndex = showLine ? 0 : 1
        
        let edgeFrameCount = defaults.object(forKey: Constants.edgeFrameCountKey) as? Bool ?? Constants.defaultEdgeFrameCount
        edgeFrameCountSegmentedControl.selectedSegmentIndex = edgeFrameCount ? 0 : 1
        
        let showTotal = defaults.object(forKey: Constants.showTotalKey) as? Bool ?? Constants.defaultShowTotal
        showTotalSegmentedControl.selectedSegmentIndex = showTotal ? 0 : 1
        
        let feedback = defaults.object(forKey: Constants.feedbackKey) as? Bool ?? Constants.defaultFeedback
        feedbackSegmentedControl.selectedSegmentIndex = feedback ? 0 : 1
        
        let showAllLabels = defaults.object(forKey: Constants.showAllLabelsKey) as? Bool ?? Constants.defaultShowAllLabels
        resultsLabelSegmentedControl.selectedSegmentIndex = showAllLabels ? 0 : 1
        
        let frameColor = defaults.object(forKey: Constants.frameColorKey) as? Int ?? Constants.defaultFrameColor
        frameColorSegmentedControl.selectedSegmentIndex = frameColor
        
        // 信頼度スコアの表示設定を読み込み
        let showConfidence = defaults.object(forKey: Constants.showConfidenceScoreKey) as? Bool ?? Constants.defaultShowConfidenceScore
        showDetectThresholdSegmentedControl.selectedSegmentIndex = showConfidence ? 0 : 1
        
        // 警告時の赤枠表示設定を読み込み
        let alertBorder = defaults.object(forKey: Constants.alertBorderKey) as? Bool ?? Constants.defaultAlertBorder
        alertBorderSegmentedControl.selectedSegmentIndex = alertBorder ? 0 : 1
    }
    // MARK: - 値の変更と保存（スライダー）
    
    @IBAction func detectThresholdSliderValueChanged(_ sender: UISlider) {
        // 1. 小数点第2位で丸める
        let roundedValue = round(sender.value * 100) / 100
        
        // 2. テキスト表示を更新
        detectThresholdTextField.text = String(format: "%.2f", roundedValue)
        
        if roundedValue != lastDetectThresholdSliderValue {
            self.lastDetectThresholdSliderValue = roundedValue
            
            // UserDefaultsへ保存し再推論を通知
            saveSetting(value: roundedValue, key: Constants.accuracyKey, requiresReanalysis: true)        }
    }
    
    @IBAction func overlapThresholdSliderValueChanged(_ sender: UISlider) {
        // 1. 小数点第2位で丸める
        let roundedValue = round(sender.value * 100) / 100
        
        // 2. テキスト表示を更新
        overlapThresholdTextField.text = String(format: "%.2f", roundedValue)
        
        if roundedValue != lastOverlapThresholdSliderValue {
            self.lastOverlapThresholdSliderValue = roundedValue
            
            // UserDefaultsへ保存し再推論を通知
            saveSetting(value: roundedValue, key: Constants.overlapKey, requiresReanalysis: true)
        }
    }
    
    @IBAction func frameIntervalSliderValueChanged(_ sender: UISlider) {
        let intVal = Int(sender.value)
        frameIntervalTextField.text = "\(intVal)"
        saveSetting(value: intVal, key: Constants.frameIntervalKey, requiresReanalysis: false)
    }
    
    @IBAction func frameLineWidthSliderValueChanged(_ sender: UISlider) {
        let intVal = Int(sender.value)
        frameLineWidthTextField.text = "\(intVal)"
        saveSetting(value: intVal, key: Constants.boxWidthKey, requiresReanalysis: false)
    }
    
    @IBAction func labelTextSizeSliderValueChanged(_ sender: UISlider) {
        let intVal = Int(sender.value)
        labelTextSizeTextField.text = "\(intVal)"
        saveSetting(value: intVal, key: Constants.fontSizeKey, requiresReanalysis: false)
    }
    
    @IBAction func transparencySliderValueChanged(_ sender: UISlider) {
        transparencyTextField.text = String(format: "%.2f", sender.value)
        saveSetting(value: sender.value, key: Constants.transparencyKey, requiresReanalysis: false)
    }
    
    // MARK: - 値の変更と保存（テキストフィールド）
    
    @IBAction func detectThresholdTextFieldEdited(_ sender: UITextField) {
        if let val = Float(sender.text ?? "") {
            // スライダーの最小〜最大値の範囲内にクランプ
            let clampedVal = max(detectThresholdSlider.minimumValue, min(val, detectThresholdSlider.maximumValue))
            
            detectThresholdSlider.value = clampedVal
            sender.text = String(format: "%.2f", clampedVal)
            saveSetting(value: clampedVal, key: Constants.accuracyKey, requiresReanalysis: true)
        }
    }
    
    @IBAction func overlapThresholdTextFieldEdited(_ sender: UITextField) {
        if let val = Float(sender.text ?? "") {
            let clampedVal = max(overlapThresholdSlider.minimumValue, min(val, overlapThresholdSlider.maximumValue))
            
            overlapThresholdSlider.value = clampedVal
            sender.text = String(format: "%.2f", clampedVal)
            saveSetting(value: clampedVal, key: Constants.overlapKey, requiresReanalysis: true)
        }
    }
    
    @IBAction func frameIntervalTextFieldEdited(_ sender: UITextField) {
        if let val = Int(sender.text ?? "") {
            let minVal = Int(frameIntervalSlider.minimumValue)
            let maxVal = Int(frameIntervalSlider.maximumValue)
            let clampedVal = max(minVal, min(val, maxVal))
            
            frameIntervalSlider.value = Float(clampedVal)
            sender.text = "\(clampedVal)"
            saveSetting(value: clampedVal, key: Constants.frameIntervalKey, requiresReanalysis: false)
        }
    }
    
    @IBAction func frameLineWidthTextFieldEdited(_ sender: UITextField) {
        if let val = Int(sender.text ?? "") {
            let minVal = Int(frameLineWidthSlider.minimumValue)
            let maxVal = Int(frameLineWidthSlider.maximumValue)
            let clampedVal = max(minVal, min(val, maxVal))
            
            frameLineWidthSlider.value = Float(clampedVal)
            sender.text = "\(clampedVal)"
            saveSetting(value: clampedVal, key: Constants.boxWidthKey, requiresReanalysis: false)
        }
    }
    
    @IBAction func labelTextSizeTextFieldEdited(_ sender: UITextField) {
        if let val = Int(sender.text ?? "") {
            let minVal = Int(labelTextSizeSlider.minimumValue)
            let maxVal = Int(labelTextSizeSlider.maximumValue)
            let clampedVal = max(minVal, min(val, maxVal))
            
            labelTextSizeSlider.value = Float(clampedVal)
            sender.text = "\(clampedVal)"
            saveSetting(value: clampedVal, key: Constants.fontSizeKey, requiresReanalysis: false)
        }
    }
    
    @IBAction func transparencyTextFieldEdited(_ sender: UITextField) {
        if let val = Float(sender.text ?? "") {
            let clampedVal = max(transparencySlider.minimumValue, min(val, transparencySlider.maximumValue))
            transparencySlider.value = clampedVal
            sender.text = String(format: "%.2f", clampedVal)
            saveSetting(value: clampedVal, key: Constants.transparencyKey, requiresReanalysis: false)
        }
    }
    // MARK: - 値の変更と保存（セグメンテッドコントロール）
    
    @IBAction func frameColorSegmentedControlVlueChanged(_ sender: UISegmentedControl) {
        let frameColorMode = sender.selectedSegmentIndex
        saveSetting(value: frameColorMode, key: Constants.frameColorKey, requiresReanalysis: false)
    }
    
    @IBAction func countingLineSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let modeIndex = sender.selectedSegmentIndex
        // モード変更時はカウント判定が変わるため再推論を実行
        saveSetting(value: modeIndex, key: Constants.lineModeKey, requiresReanalysis: true)
    }
    
    @IBAction func showCountingLineSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let showLine = sender.selectedSegmentIndex == 0
        saveSetting(value: showLine, key: Constants.showCountingLineKey, requiresReanalysis: false)
    }

    @IBAction func edgeFrameCountSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let enabled = sender.selectedSegmentIndex == 0
        saveSetting(value: enabled, key: Constants.edgeFrameCountKey, requiresReanalysis: false)
    }
    
    @IBAction func showTotalSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let showTotal = sender.selectedSegmentIndex == 0
        saveSetting(value: showTotal, key: Constants.showTotalKey, requiresReanalysis: false)
    }
    
    @IBAction func feedbackSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let feedback = sender.selectedSegmentIndex == 0
        saveSetting(value: feedback, key: Constants.feedbackKey, requiresReanalysis: false)
    }

    @IBAction func alertBorderSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let enabled = sender.selectedSegmentIndex == 0
        saveSetting(value: enabled, key: Constants.alertBorderKey, requiresReanalysis: false)
    }
    
    @IBAction func resultsLabelSegumentedControlValueChanged(_ sender: UISegmentedControl) {
        let showAllLabels = sender.selectedSegmentIndex == 0
        saveSetting(value: showAllLabels, key: Constants.showAllLabelsKey, requiresReanalysis: false)
    }
    
    @IBAction func showDetectThresholdSegmentedControlValueChanged(_ sender: UISegmentedControl) {
        let showConfidence = sender.selectedSegmentIndex == 0
        saveSetting(value: showConfidence, key: Constants.showConfidenceScoreKey, requiresReanalysis: false)
    }
    
    // MARK: - デフォルト値へリセット
    func resetToDefaultValue() {
        let defaults = UserDefaults.standard
        // 1. UserDefaultsにデフォルト値を上書き保存する
        defaults.set(Constants.defaultAccuracy, forKey: Constants.accuracyKey)
        defaults.set(Constants.defaultOverlap, forKey: Constants.overlapKey)
        defaults.set(Constants.defaultFrameInterval, forKey: Constants.frameIntervalKey)
        defaults.set(Constants.defaultBoxWidth, forKey: Constants.boxWidthKey)
        defaults.set(Constants.defaultFontSize, forKey: Constants.fontSizeKey)
        defaults.set(Constants.defaultShowTotal, forKey: Constants.showTotalKey)
        defaults.set(Constants.defaultLineMode, forKey: Constants.lineModeKey)
        defaults.set(Constants.defaultShowCountingLine, forKey: Constants.showCountingLineKey)
        defaults.set(Constants.defaultTransparency, forKey: Constants.transparencyKey)
        defaults.set(Constants.defaultFeedback, forKey: Constants.feedbackKey)
        defaults.set(Constants.defaultShowAllLabels, forKey: Constants.showAllLabelsKey)
        defaults.set(Constants.defaultFrameColor, forKey: Constants.frameColorKey)
        defaults.set(Constants.defaultShowConfidenceScore, forKey: Constants.showConfidenceScoreKey)
        defaults.set(Constants.defaultAlertBorder, forKey: Constants.alertBorderKey)
        defaults.set(Constants.defaultEdgeFrameCount, forKey: Constants.edgeFrameCountKey)
        
        NotificationCenter.default.post(name: Constants.settingsRequireReanalysisNotification, object: nil)
        loadSettings()
        onSettingsChanged?()
    }
    
    // MARK: - 画面遷移（セグエ）の準備
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if let nav = segue.destination as? UINavigationController,
           let modelListVC = nav.topViewController as? ModelListViewController {
            
            // モデル変更時のコールバックを設定
            modelListVC.onModelChanged = { [weak self] in
                // 1. モデル選択ボタンの表示名を更新
                self?.updateModelButtonDisplay()
                
                // 2. 解析画面へモデル変更を通知
                self?.onSettingsChanged?()
            }
        }
    }
    
    // MARK: - モデル選択ボタンの表示更新
    func updateModelButtonDisplay() {
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        
        // ModelManagerから現在のモデルの表示名を取得
        let displayName = ModelManager.shared.models.first(where: { $0.id == currentModelID })?.localizedDisplayName ?? NSLocalizedString("common.unselected", comment: "")
        
        modelSelectButton.setTitle(displayName, for: .normal)
    }
    
    // 設定値を保存し、必要に応じて再推論または再描画を通知
    private func saveSetting(value: Any, key: String, requiresReanalysis: Bool = true) {
        UserDefaults.standard.set(value, forKey: key)
        
        // 変更種別に応じた通知を発行
        let notificationName = requiresReanalysis ? Constants.settingsRequireReanalysisNotification : Constants.settingsRequireRedrawNotification
        NotificationCenter.default.post(name: notificationName, object: nil)
        
        onSettingsChanged?()
    }
    
    // アプリのバージョン・ビルド番号を表示
    private func setupVersionLabel() {
        let unknown = NSLocalizedString("common.unknown", comment: "")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? unknown
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? unknown
        versionLabelButton.setTitle("\(version) (Build \(build))", for: .normal)
    }

    // サポート・プライバシーポリシーリンク用フッターを設定
    private func setupSupportFooter() {
        let footerHeight: CGFloat = 140
        let footerView = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: footerHeight))
        footerView.backgroundColor = .clear

        let headerLabel = UILabel()
        headerLabel.text = NSLocalizedString("settings.support.header", comment: "")
        headerLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        headerLabel.textColor = .secondaryLabel

        let manualButton = makeLinkButton(
            title: NSLocalizedString("settings.support.manual", comment: ""),
            systemImageName: "book",
            action: #selector(tapAppManualButton)
        )
        let privacyButton = makeLinkButton(
            title: NSLocalizedString("settings.support.privacy_policy", comment: ""),
            systemImageName: "hand.raised",
            action: #selector(tapPrivacyPolicyButton)
        )

        let stackView = UIStackView(arrangedSubviews: [headerLabel, manualButton, privacyButton])
        stackView.axis = .vertical
        stackView.spacing = 8
        stackView.setCustomSpacing(10, after: manualButton)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        footerView.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: footerView.topAnchor, constant: 12),
            stackView.bottomAnchor.constraint(equalTo: footerView.bottomAnchor, constant: -16),
            stackView.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 16),
            stackView.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -16),
            manualButton.heightAnchor.constraint(equalToConstant: 35),
            privacyButton.heightAnchor.constraint(equalToConstant: 35)
        ])

        tableView.tableFooterView = footerView
        updateSupportFooterLayoutIfNeeded()
    }

    private func makeLinkButton(title: String, systemImageName: String, action: Selector) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.title = title
        config.image = UIImage(systemName: systemImageName)
        config.imagePadding = 8
        config.cornerStyle = .dynamic
        config.baseForegroundColor = .label

        let button = UIButton(configuration: config)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func tapAppManualButton() {
        openInAppBrowser(urlString: Constants.appManualURLString)
    }

    @objc private func tapPrivacyPolicyButton() {
        openInAppBrowser(urlString: Constants.privacyPolicyURLString)
    }

    private func openInAppBrowser(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        let safariVC = SFSafariViewController(url: url)
        safariVC.modalPresentationStyle = .pageSheet
        safariVC.dismissButtonStyle = .done
        let presenter = self.navigationController ?? self.parent ?? self
        presenter.present(safariVC, animated: true)
    }
    
    // 各テキストフィールドのDelegateを設定
    private func setupTextFieldDelegates() {
        detectThresholdTextField.delegate = self
        overlapThresholdTextField.delegate = self
        frameIntervalTextField.delegate = self
        frameLineWidthTextField.delegate = self
        labelTextSizeTextField.delegate = self
        transparencyTextField.delegate = self
    }
}
    
// MARK: - UITextFieldDelegate (キーボードの完了ボタン対応)
extension PreferenceTableViewController: UITextFieldDelegate {
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        // キーボードを閉じてEditing Did Endを発火
        textField.resignFirstResponder()
        
        return true
    }
}
