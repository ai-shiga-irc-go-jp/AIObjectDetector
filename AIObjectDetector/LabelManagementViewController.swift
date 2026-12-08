//
//  LabelManagementViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import CoreML
import PhotosUI

class LabelManagementViewController: UIViewController {
    
    var modelInfo: AIModelInfo!
    private var allLabels: [String] = [] // 本来の並び順を保持
    private var displayItems: [String] = [] // 画面に表示する（ソートされた）リスト
    private var currentTargetLabel: String?
    
    private let tableView = UITableView()
    private let segmentedControl = UISegmentedControl(items: [
        NSLocalizedString("label_mgmt.sort.default", comment: ""),
        NSLocalizedString("label_mgmt.sort.icon", comment: ""),
        NSLocalizedString("label_mgmt.sort.color", comment: ""),
        NSLocalizedString("label_mgmt.sort.sound", comment: "")
    ])
    
    // アイコン保存用のフォルダパス
    private var iconsDirectory: URL {
        let documentDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = documentDir.appendingPathComponent("ModelIcons")
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    
    // ファイルパス生成ルール
    private func getIconURL(for label: String) -> URL {
        let fileString = (label == Constants.mainIconString) ? Constants.totalImageFileString : label
        let safeLabel = fileString.replacingOccurrences(of: "/", with: "_")
        return iconsDirectory.appendingPathComponent("\(modelInfo.id)_\(safeLabel).png")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = String(format: NSLocalizedString("label_mgmt.title_format", comment: ""), modelInfo.localizedDisplayName)
        self.view.backgroundColor = .systemBackground
        
        setupUI()
        
        showLoadingOverlay(message: NSLocalizedString("label_mgmt.loading", comment: ""))
        loadModelLabels()
    }
    
    // MARK: - アイコン画像の保存
    private func saveIconImage(_ image: UIImage) {
        guard let targetLabel = currentTargetLabel else { return }
        
        DispatchQueue.main.async {
            if let data = image.pngData() {
                let url = self.getIconURL(for: targetLabel)
                try? data.write(to: url)
                self.applySort()
                // アイコン更新を通知
                NotificationCenter.default.post(name: NSNotification.Name("ModelIconDidUpdate"), object: nil)
            }
        }
    }
    
    // MARK: - UIのセットアップ
    private func setupUI() {
        let sortLabel = UILabel()
        sortLabel.text = NSLocalizedString("label_mgmt.sort.label", comment: "")
        sortLabel.font = UIFont.boldSystemFont(ofSize: 14)
        sortLabel.textColor = .systemGray
        
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addTarget(self, action: #selector(sortChanged), for: .valueChanged)
        
        let stackView = UIStackView(arrangedSubviews: [sortLabel, segmentedControl])
        stackView.axis = .horizontal
        stackView.spacing = 8
        stackView.alignment = .center
        
        let toolbar = UIToolbar()
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        
        let segmentItem = UIBarButtonItem(customView: stackView)
        toolbar.items = [flexSpace, segmentItem, flexSpace]
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(toolbar)
        
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "IconCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(tableView)
        
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            
            tableView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }
    
    // MARK: - AIモデルからラベルを読み込む
    private func loadModelLabels() {
        var labels = [Constants.mainIconString]
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            let modelURL: URL
            if self.modelInfo.isLock {
                guard let url = Bundle.main.url(forResource: self.modelInfo.id, withExtension: "mlmodelc") else { return }
                modelURL = url
            } else {
                let documentDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
                modelURL = documentDir.appendingPathComponent("ImportedModels").appendingPathComponent("\(self.modelInfo.id).mlmodelc")
            }
            
            do {
                let config = MLModelConfiguration()
                let model = try MLModel(contentsOf: modelURL, configuration: config)
                
                let extractedLabels = model.extractClasses()
                
                if !extractedLabels.isEmpty {
                    labels.append(contentsOf: extractedLabels)
                } else {
                    self.debugLog("モデルからラベルを取得できませんでした")
                }
                
                DispatchQueue.main.async {
                    self.allLabels = labels
                    self.applySort()
                    self.hideLoadingOverlay()
                }
            } catch {
                self.debugLog("ラベルの読み込みに失敗しました: \(error)")
                DispatchQueue.main.async {
                    self.allLabels = labels
                    self.applySort()
                    self.hideLoadingOverlay()
                }
            }
        }
    }
    
    // MARK: - ソート機能
    @objc private func sortChanged() {
        applySort()
    }
    
    private func applySort() {
        let totalLabel = Constants.mainIconString
        
        if segmentedControl.selectedSegmentIndex == 0 {
            // 0: 標準（元の順番）
            displayItems = allLabels
        } else {
            var prioritized: [String] = []
            var regular: [String] = []
            
            for label in allLabels where label != totalLabel {
                let safeLabel = label.replacingOccurrences(of: "/", with: "_")
                
                // 設定状況の判定用キー・フラグ
                let hasPhoto = FileManager.default.fileExists(atPath: getIconURL(for: label).path)
                let symbolKey = "CustomSymbol_\(modelInfo.id)_\(safeLabel)"
                let hasSymbol = (UserDefaults.standard.string(forKey: symbolKey) != nil)
                let buzzerKey = "BuzzerState_\(modelInfo.id)_\(safeLabel)"
                let buzzerState = UserDefaults.standard.integer(forKey: buzzerKey)
                let colorKey = "CustomColor_\(modelInfo.id)_\(label)"
                let hasColor = (UserDefaults.standard.string(forKey: colorKey) != nil)
                
                let isPrioritized: Bool
                switch segmentedControl.selectedSegmentIndex {
                case 1: // 1: アイコン設定済優先
                    isPrioritized = hasPhoto || hasSymbol
                case 2: // 2: 枠色設定済優先
                    isPrioritized = hasColor
                case 3: // 3: サウンド設定済優先
                    isPrioritized = buzzerState != 0
                default:
                    isPrioritized = false
                }
                
                if isPrioritized {
                    prioritized.append(label)
                } else {
                    regular.append(label)
                }
            }
            displayItems = [totalLabel] + prioritized + regular
        }
        tableView.reloadData()
    }
}

// MARK: - UITableView
extension LabelManagementViewController: UITableViewDelegate, UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return displayItems.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "IconCell", for: indexPath)
        let labelName = displayItems[indexPath.row]
        
        // ValueCellスタイルで表示
        var content = UIListContentConfiguration.valueCell()
        
        content.text = (labelName == Constants.mainIconString) ? Constants.localizedMainIconLabel : labelName
        if labelName == Constants.mainIconString {
            content.textProperties.font = UIFont.boldSystemFont(ofSize: 17)
        }
        
        let fixedSize = CGSize(width: 40, height: 40)
        content.imageProperties.maximumSize = fixedSize
        content.imageProperties.reservedLayoutSize = fixedSize
        content.imageProperties.cornerRadius = 0
        
        let requestLabel = (labelName == Constants.mainIconString) ? Constants.totalLabelString : labelName
        let displayIcon = IconProvider.getIcon(for: requestLabel, modelID: modelInfo.id)
        
        let safeLabel = requestLabel.replacingOccurrences(of: "/", with: "_")
        let hasCustomPhoto = FileManager.default.fileExists(atPath: getIconURL(for: labelName).path)
        let symbolKey = "CustomSymbol_\(modelInfo.id)_\(safeLabel)"
        let hasCustomSymbol = (UserDefaults.standard.string(forKey: symbolKey) != nil)
        
        // アイコン描画
        if hasCustomPhoto {
            content.image = displayIcon.withRenderingMode(.alwaysOriginal)
            content.secondaryText = nil
        } else if hasCustomSymbol {
            let config = UIImage.SymbolConfiguration(pointSize: 28, weight: .regular)
            content.image = displayIcon.withConfiguration(config).withRenderingMode(.alwaysTemplate)
            content.imageProperties.tintColor = .systemBlue
            content.secondaryText = nil
        } else if !displayIcon.isSymbolImage {
            content.image = displayIcon.withRenderingMode(.alwaysOriginal)
            content.secondaryText = nil
        } else {
            let config = UIImage.SymbolConfiguration(pointSize: 28, weight: .regular)
            content.image = displayIcon.withConfiguration(config).withRenderingMode(.alwaysTemplate)
            content.imageProperties.tintColor = .systemGray4
            content.secondaryText = nil
        }
        
        cell.contentConfiguration = content
        cell.accessoryType = .none
        
        // ラベル用カスタムAccessoryView（カラーピッカー＋ブザーボタン）
        let modelID = self.modelInfo.id
        
        if labelName == Constants.mainIconString {
            cell.accessoryView = nil
        } else {
            // 1. カラーピッカー（32x32固定）
            let colorWell = UIColorWell()
            colorWell.title = String(format: NSLocalizedString("label_mgmt.color_well.title_format", comment: ""), labelName)
            
            colorWell.translatesAutoresizingMaskIntoConstraints = false
            colorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true
            colorWell.heightAnchor.constraint(equalToConstant: 32).isActive = true
            
            if let customColor = UIColor.savedColorForLabel(requestLabel, modelID: modelID) {
                colorWell.selectedColor = customColor
            } else {
                colorWell.selectedColor = .systemGray5
            }
            
            let colorAction = UIAction { action in
                guard let well = action.sender as? UIColorWell, let newColor = well.selectedColor else { return }
                
                let colorKey = "CustomColor_\(modelID)_\(requestLabel)"
                UserDefaults.standard.set(newColor.toHexString(), forKey: colorKey)
                
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                NotificationCenter.default.post(name: Constants.settingsRequireRedrawNotification, object: nil)
            }
            colorWell.addAction(colorAction, for: .valueChanged)
            
            // 長押しによる色リセット用ジェスチャー
            let longPress = ColorWellLongPressGesture(target: self, action: #selector(handleColorWellLongPress(_:)))
            longPress.requestLabel = requestLabel
            colorWell.addGestureRecognizer(longPress)
            
            // 2. ブザーボタン（36x36固定）
            let buzzerKey = "BuzzerState_\(modelID)_\(safeLabel)"
            let buzzerState = UserDefaults.standard.integer(forKey: buzzerKey)
            
            let buzzerBtn = UIButton(type: .system)
            
            buzzerBtn.translatesAutoresizingMaskIntoConstraints = false
            buzzerBtn.widthAnchor.constraint(equalToConstant: 36).isActive = true
            buzzerBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
            
            let iconConfig = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
            
            var iconName = "speaker.slash.fill"
            var iconColor: UIColor = .systemGray4
            if buzzerState == 1 {
                iconName = "speaker.wave.3.fill"
                iconColor = .systemBlue
            } else if buzzerState == 2 {
                iconName = "speaker.badge.exclamationmark.fill"
                iconColor = .systemPink
            }
            
            buzzerBtn.setImage(UIImage(systemName: iconName, withConfiguration: iconConfig), for: .normal)
            buzzerBtn.tintColor = iconColor
            
            let buzzerAction = UIAction { [weak self] _ in
                guard let self = self else { return }
                let nextState = (buzzerState + 1) % 3
                UserDefaults.standard.set(nextState, forKey: buzzerKey)
                
                if nextState == 1 {
                    SoundManager.shared.playSound(name: Constants.correctSoundName)
                } else if nextState == 2 {
                    SoundManager.shared.playSound(name: Constants.incorrectSoundName)
                } else {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                self.tableView.reloadRows(at: [indexPath], with: .none)
            }
            buzzerBtn.addAction(buzzerAction, for: .touchUpInside)
            
            // 3. StackViewで横並び配置（幅: 32 + 16 + 36 = 84）
            let stackView = UIStackView(arrangedSubviews: [colorWell, buzzerBtn])
            stackView.axis = .horizontal
            stackView.spacing = 16
            stackView.alignment = .center
            
            stackView.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
            
            cell.accessoryView = stackView
        }
        
        return cell
    }
    
    // カラーボタン長押し時の色リセット処理
    @objc private func handleColorWellLongPress(_ gesture: ColorWellLongPressGesture) {
        guard gesture.state == .began else { return }
        
        let requestLabel = gesture.requestLabel
        let colorKey = "CustomColor_\(modelInfo.id)_\(requestLabel)"
        
        // 未設定（デフォルト）の場合は処理しない
        if UserDefaults.standard.string(forKey: colorKey) != nil {
            
            // 長押し検知時に触覚フィードバックを実行
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            
            let alert = UIAlertController(
                title: NSLocalizedString("label_mgmt.color_clear.title", comment: ""),
                message: String(format: NSLocalizedString("label_mgmt.color_clear.message_format", comment: ""), requestLabel),
                preferredStyle: .alert
            )
            
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.clear", comment: ""), style: .destructive) { [weak self] _ in
                // 1. 保存色を削除
                UserDefaults.standard.removeObject(forKey: colorKey)
                
                // 2. ソート順と表示を更新
                self?.applySort()
                
                // 3. 解析画面へ再描画を通知
                NotificationCenter.default.post(name: Constants.settingsRequireRedrawNotification, object: nil)
            })
            
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel))
            self.present(alert, animated: true)
        }
    }
    
    // セルタップ時の処理（メニュー表示）
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let labelName = displayItems[indexPath.row]
        showActionSheet(for: labelName)
    }
    
    private func showActionSheet(for label: String) {
        self.currentTargetLabel = label
        let displayLabel = (label == Constants.mainIconString) ? Constants.localizedMainIconLabel : label
        
        let alert = UIAlertController(
            title: String(format: NSLocalizedString("label_mgmt.icon_sheet.title_format", comment: ""), displayLabel),
            message: NSLocalizedString("label_mgmt.icon_sheet.message", comment: ""),
            preferredStyle: .actionSheet
        )
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.system", comment: ""), style: .default) { _ in
            self.presentSymbolPicker(for: label)
        })
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.in_app", comment: ""), style: .default) { _ in
            self.presentInAppImagePicker(for: label)
        })
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.camera", comment: ""), style: .default) { _ in
            self.presentCamera()
        })
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.photo_library", comment: ""), style: .default) { _ in
            self.presentPhotoPicker()
        })
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.files", comment: ""), style: .default) { _ in
            self.presentDocumentPicker()
        })
        
        let iconURL = getIconURL(for: label)
        let requestLabel = (label == Constants.mainIconString) ? Constants.totalLabelString : label
        let safeLabel = requestLabel.replacingOccurrences(of: "/", with: "_")
        let symbolKey = "CustomSymbol_\(modelInfo.id)_\(safeLabel)"
        
        let hasPhoto = FileManager.default.fileExists(atPath: iconURL.path)
        let hasSymbol = (UserDefaults.standard.string(forKey: symbolKey) != nil)
        
        if hasPhoto || hasSymbol {
            alert.addAction(UIAlertAction(title: NSLocalizedString("label_mgmt.icon_sheet.remove", comment: ""), style: .destructive) { _ in
                try? FileManager.default.removeItem(at: iconURL)
                UserDefaults.standard.removeObject(forKey: symbolKey)
                self.applySort()
                NotificationCenter.default.post(name: NSNotification.Name("ModelIconDidUpdate"), object: nil)
            })
        }
        
        alert.addAction(UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }
}
// MARK: - PHPickerViewController (写真アプリからの選択)
extension LabelManagementViewController: PHPickerViewControllerDelegate {
    
    private func presentPhotoPicker() {
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }
    
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        
        provider.loadObject(ofClass: UIImage.self) { [weak self] image, error in
            guard let self = self, let uiImage = image as? UIImage else { return }
            self.saveIconImage(uiImage)
        }
    }
}

// MARK: - UIDocumentPickerDelegate (ファイル・Dropbox・Google Drive対応)
extension LabelManagementViewController: UIDocumentPickerDelegate {
    
    private func presentDocumentPicker() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if let imageData = try? Data(contentsOf: url),
           let image = UIImage(data: imageData) {
            self.saveIconImage(image)
        }
    }
}

// MARK: - UIImagePickerControllerDelegate (カメラ対応)
extension LabelManagementViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    
    private func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            let alert = UIAlertController(
                title: NSLocalizedString("common.error", comment: ""),
                message: NSLocalizedString("label_mgmt.camera_unavailable", comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("common.ok", comment: ""), style: .default))
            present(alert, animated: true)
            return
        }
        
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        present(picker, animated: true)
    }
    
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
        picker.dismiss(animated: true)
        if let image = info[.originalImage] as? UIImage {
            self.saveIconImage(image)
        }
    }
}

// MARK: - システムアイコン選択画面
extension LabelManagementViewController {
    
    private func presentSymbolPicker(for targetLabel: String) {
        let pickerVC = SymbolPickerViewController()
        pickerVC.initialSearchText = (targetLabel == Constants.mainIconString) ? "" : targetLabel
        
        pickerVC.onSymbolSelected = { [weak self] symbolName in
            guard let self = self else { return }
            
            let requestLabel = (targetLabel == Constants.mainIconString) ? Constants.totalLabelString : targetLabel
            let safeLabel = requestLabel.replacingOccurrences(of: "/", with: "_")
            let symbolKey = "CustomSymbol_\(self.modelInfo.id)_\(safeLabel)"
            
            UserDefaults.standard.set(symbolName, forKey: symbolKey)
            
            let iconURL = self.getIconURL(for: targetLabel)
            try? FileManager.default.removeItem(at: iconURL)
            
            self.applySort()
            NotificationCenter.default.post(name: NSNotification.Name("ModelIconDidUpdate"), object: nil)
        }
        
        let nav = UINavigationController(rootViewController: pickerVC)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
        }
        present(nav, animated: true)
    }
}

// MARK: - 検索機能付きシステムアイコン選択画面
class SymbolPickerViewController: UITableViewController, UISearchResultsUpdating {
    var onSymbolSelected: ((String) -> Void)?
    var initialSearchText: String = ""
    
    let searchController = UISearchController(searchResultsController: nil)
    
    let allSymbols = [
        "car", "car.fill", "bus", "bus.fill", "tram", "tram.fill", "bicycle", "airplane", "ferry.fill", "figure.walk", "figure.run",
        "leaf", "leaf.fill", "tree", "tree.fill", "pawprint", "pawprint.fill", "bird", "bird.fill", "fish", "fish.fill", "ant", "ant.fill", "hare", "tortoise", "flame", "drop.fill",
        "apple.logo", "carrot", "carrot.fill", "cup.and.saucer.fill", "takeoutbag.and.cup.and.straw.fill", "wineglass.fill", "mug.fill",
        "cube.box", "cube.box.fill", "shippingbox", "shippingbox.fill", "tag", "tag.fill", "ticket", "ticket.fill", "key.fill", "lock.fill", "lock.open.fill", "battery.100",
        "iphone", "ipad", "desktopcomputer", "laptopcomputer", "tv", "headphones", "gamecontroller.fill", "mic.fill", "camera", "camera.fill", "photo", "photo.fill",
        "person", "person.fill", "person.2.fill", "house", "house.fill", "building.2", "building.2.fill", "star", "star.fill", "heart", "heart.fill", "bolt", "bolt.fill",
        "cart", "cart.fill", "bag", "bag.fill", "gift", "gift.fill", "magnifyingglass", "gearshape.fill", "wrench.and.screwdriver.fill", "trash", "trash.fill",
        "plus.circle.fill", "minus.circle.fill", "checkmark.circle.fill", "xmark.circle.fill", "exclamationmark.triangle.fill", "info.circle.fill", "questionmark.circle.fill"
    ]
    
    var filteredSymbols: [String] = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = NSLocalizedString("label_mgmt.symbol_picker.title", comment: "")
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString("common.close", comment: ""), style: .done, target: self, action: #selector(close))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "SymbolCell")
        
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = NSLocalizedString("label_mgmt.symbol_picker.placeholder", comment: "")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        
        filteredSymbols = allSymbols
        
        if !initialSearchText.isEmpty {
            searchController.searchBar.text = initialSearchText
            updateSearchResults(for: searchController)
        }
    }
    
    @objc func close() { dismiss(animated: true) }
    
    func updateSearchResults(for searchController: UISearchController) {
        guard let searchText = searchController.searchBar.text?.lowercased(), !searchText.isEmpty else {
            filteredSymbols = allSymbols
            tableView.reloadData()
            return
        }
        
        var results = allSymbols.filter { $0.contains(searchText) }
        
        if !results.contains(searchText), UIImage(systemName: searchText) != nil {
            results.insert(searchText, at: 0)
        }
        
        let fillText = searchText + ".fill"
        if !results.contains(fillText), UIImage(systemName: fillText) != nil {
            results.insert(fillText, at: 1)
        }
        
        filteredSymbols = results
        tableView.reloadData()
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return filteredSymbols.count
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SymbolCell", for: indexPath)
        let symbolName = filteredSymbols[indexPath.row]
        
        var content = UIListContentConfiguration.cell()
        content.text = symbolName
        
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
        content.image = UIImage(systemName: symbolName, withConfiguration: config)
        content.imageProperties.tintColor = .systemBlue
        
        cell.contentConfiguration = content
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        onSymbolSelected?(filteredSymbols[indexPath.row])
        dismiss(animated: true)
    }
}

// MARK: - アプリ内画像選択画面
extension LabelManagementViewController {
    
    private func presentInAppImagePicker(for targetLabel: String) {
        let pickerVC = InAppImagePickerViewController()
        
        pickerVC.onImageSelected = { [weak self] selectedImage in
            guard let self = self else { return }
            self.saveIconImage(selectedImage)
        }
        
        let nav = UINavigationController(rootViewController: pickerVC)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
        }
        present(nav, animated: true)
    }
}

// MARK: - アプリ内画像（Assets）専用ピッカー
class InAppImagePickerViewController: UITableViewController {
    var onImageSelected: ((UIImage) -> Void)?
    
    let availableImages = [
        "01", "02", "03", "04", "05", "06", "07", "08", "09", "10",
        "F", "total"
    ]
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = NSLocalizedString("label_mgmt.in_app_picker.title", comment: "")
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString("common.close", comment: ""), style: .done, target: self, action: #selector(close))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "InAppImageCell")
    }
    
    @objc func close() { dismiss(animated: true) }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return availableImages.count
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "InAppImageCell", for: indexPath)
        let imageName = availableImages[indexPath.row]
        
        var content = UIListContentConfiguration.cell()
        content.text = imageName
        
        if let img = UIImage(named: imageName) {
            content.image = img
            let fixedSize = CGSize(width: 40, height: 40)
            content.imageProperties.maximumSize = fixedSize
            content.imageProperties.reservedLayoutSize = fixedSize
            content.imageProperties.cornerRadius = 8
        } else {
            content.text = String(format: NSLocalizedString("label_mgmt.in_app_picker.load_failed_format", comment: ""), imageName)
            content.textProperties.color = .systemRed
        }
        
        cell.contentConfiguration = content
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let imageName = availableImages[indexPath.row]
        if let img = UIImage(named: imageName) {
            onImageSelected?(img)
        }
        dismiss(animated: true)
    }
}

// ラベル名を保持する長押しジェスチャー
class ColorWellLongPressGesture: UILongPressGestureRecognizer {
    var requestLabel: String = ""
}
