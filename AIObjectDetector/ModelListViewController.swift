//
//  ModelListViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import CoreML
import UniformTypeIdentifiers

class ModelListViewController: UITableViewController {
    
    // モデル変更通知コールバック
    var onModelChanged: (() -> Void)?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = NSLocalizedString("model_list.title", comment: "")
        
        // 左側：「閉じる」ボタン
        let closeButton = UIBarButtonItem(title: NSLocalizedString("common.close", comment: ""), style: .plain, target: self, action: #selector(tapCloseButton))
        closeButton.tintColor = .systemBlue
        self.navigationItem.leftBarButtonItem = closeButton
        
        let addButton = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(tapAddButton))
        addButton.tintColor = .systemBlue
        navigationItem.rightBarButtonItem = addButton
        
        // ドラッグ＆ドロップによる並び替えを有効化
        tableView.dragInteractionEnabled = true
        tableView.dragDelegate = self
        tableView.dropDelegate = self
    }
    
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }
    
    @objc func tapCloseButton() {
        // NavigationControllerにプッシュされている場合はpop、モーダル表示の場合はdismiss
        if let nav = self.navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            self.dismiss(animated: true, completion: nil)
        }
    }
    
    @objc func tapAddButton() {
        // .mlmodel / .mlpackage 選択用のUTType定義
        let mlmodelType = UTType("com.apple.coreml.model") ?? UTType(filenameExtension: "mlmodel")!
        let mlpackageType = UTType("com.apple.coreml.mlpackage") ?? UTType(importedAs: "com.apple.coreml.mlpackage", conformingTo: .package)
        
        let supportedTypes: [UTType] = [mlmodelType, mlpackageType]
        
        let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: supportedTypes, asCopy: true)
        documentPicker.delegate = self
        documentPicker.allowsMultipleSelection = false
        self.present(documentPicker, animated: true, completion: nil)
    }
    
    // MARK: - Table view data source
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return ModelManager.shared.models.count
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ModelCell", for: indexPath)
        let modelInfo = ModelManager.shared.models[indexPath.row]
        
        // セル表示構成（UIListContentConfiguration）
        var content = cell.defaultContentConfiguration()
        
        // 1. タイトルと標準モデル用鍵アイコンの設定
        if modelInfo.isLock {
            let lockImage = UIImage(systemName: "lock.fill")?.withTintColor(.systemGray, renderingMode: .alwaysOriginal)
            
            let attachment = NSTextAttachment()
            attachment.image = lockImage
            attachment.bounds = CGRect(x: 0, y: -2, width: 14, height: 14)
            
            let attributedString = NSMutableAttributedString(string: modelInfo.localizedDisplayName + "  ")
            attributedString.append(NSAttributedString(attachment: attachment))
            
            content.attributedText = attributedString
        } else {
            content.text = modelInfo.localizedDisplayName
        }
        
        // サブタイトルの設定
        content.secondaryText = modelInfo.id
        content.secondaryTextProperties.color = .systemGray
        
        // 2. アイコンの取得と設定
        let mainIcon = IconProvider.getIcon(for: Constants.totalLabelString, modelID: modelInfo.id)
        
        if mainIcon.isSymbolImage {
            // システムアイコンは青色で描画
            let config = UIImage.SymbolConfiguration(pointSize: 28, weight: .regular)
            content.image = mainIcon.withConfiguration(config).withRenderingMode(.alwaysTemplate)
            content.imageProperties.tintColor = .systemBlue
        } else {
            // ユーザー登録画像はそのままの色で描画
            content.image = mainIcon.withRenderingMode(.alwaysOriginal)
        }
        
        // アイコンサイズを40x40に統一
        let fixedSize = CGSize(width: 40, height: 40)
        content.imageProperties.maximumSize = fixedSize
        content.imageProperties.reservedLayoutSize = fixedSize // テキスト位置揃え用の予約サイズ
        content.imageProperties.cornerRadius = 0 // 角丸なし
        
        // 構成をセルへ適用
        cell.contentConfiguration = content
        
        // 3. 選択状態のチェックマーク ＋ メニューボタン（Mac／タップ操作対応）
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let isSelectedModel = (modelInfo.id == currentModelID)
        cell.accessoryType = .none
        cell.accessoryView = makeAccessoryView(for: modelInfo, isSelected: isSelectedModel)
        
        return cell
    }

    /// セル右端のアクセサリビュー（チェックマーク ＋ 「…」メニューボタン）を生成
    private func makeAccessoryView(for modelInfo: AIModelInfo, isSelected: Bool) -> UIView {
        let container = UIStackView()
        container.axis = .horizontal
        container.alignment = .center
        container.spacing = 6
        
        // チェックマーク（未選択時も幅を確保して「…」ボタンの縦位置を揃える）
        let checkConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        let checkImageView = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: checkConfig))
        checkImageView.tintColor = .systemBlue
        checkImageView.contentMode = .center
        checkImageView.alpha = isSelected ? 1.0 : 0.0
        checkImageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            checkImageView.widthAnchor.constraint(equalToConstant: 22),
            checkImageView.heightAnchor.constraint(equalToConstant: 22)
        ])
        
        // 「…」メニューボタン（1タップ／1クリックで開く）
        let menuButton = UIButton(type: .system)
        let menuConfig = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        menuButton.setImage(UIImage(systemName: "ellipsis.circle", withConfiguration: menuConfig), for: .normal)
        menuButton.tintColor = .secondaryLabel
        menuButton.menu = makeModelMenu(for: modelInfo)
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            menuButton.widthAnchor.constraint(equalToConstant: 36),
            menuButton.heightAnchor.constraint(equalToConstant: 36)
        ])
        
        container.addArrangedSubview(checkImageView)
        container.addArrangedSubview(menuButton)
        container.frame = CGRect(x: 0, y: 0, width: 64, height: 36)
        return container
    }

    /// モデル行の操作メニュー（「…」ボタン専用：行の長押しはドラッグ並び替えに専念させる）
    private func makeModelMenu(for modelInfo: AIModelInfo) -> UIMenu {
        let modelID = modelInfo.id
        var actions: [UIAction] = []
        
        // 1. ラベル管理アクション
        let iconManageAction = UIAction(
            title: NSLocalizedString("model_list.menu.label_management", comment: ""),
            image: UIImage(systemName: "photo.on.rectangle")
        ) { [weak self] _ in
            guard let self = self,
                  let latestModel = ModelManager.shared.models.first(where: { $0.id == modelID }) else { return }
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            self.openIconManagement(for: latestModel)
        }
        actions.append(iconManageAction)
        
        // 2. 名前変更アクション
        let renameAction = UIAction(
            title: NSLocalizedString("model_list.rename.title", comment: ""),
            image: UIImage(systemName: "pencil")
        ) { [weak self] _ in
            guard let self = self,
                  let index = ModelManager.shared.models.firstIndex(where: { $0.id == modelID }) else { return }
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            self.showRenameAlert(for: index)
        }
        if modelInfo.isLock {
            renameAction.attributes = .disabled
        }
        actions.append(renameAction)
        
        // 3. 削除アクション（標準モデル以外：マウス操作でも削除できるようにメニュー内に配置）
        if !modelInfo.isLock {
            let deleteAction = UIAction(
                title: NSLocalizedString("common.delete", comment: ""),
                image: UIImage(systemName: "trash"),
                attributes: .destructive
            ) { [weak self] _ in
                guard let self = self,
                      let index = ModelManager.shared.models.firstIndex(where: { $0.id == modelID }) else { return }
                self.confirmDeleteModel(at: IndexPath(row: index, section: 0), isFromSwipe: false)
            }
            actions.append(deleteAction)
        }
        
        return UIMenu(title: modelInfo.localizedDisplayName, children: actions)
    }
    
    // MARK: - セル操作（タップ・長押し・スワイプ）
    
    // タップでモデルを選択
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        
        let selectedModel = ModelManager.shared.models[indexPath.row]
        UserDefaults.standard.set(selectedModel.id, forKey: Constants.selectedModelKey)
        
        tableView.reloadData()
        onModelChanged?()
    }
    
    func showRenameAlert(for index: Int) {
        let modelInfo = ModelManager.shared.models[index]
        let alert = UIAlertController(title: NSLocalizedString("model_list.rename.title", comment: ""), message: nil, preferredStyle: .alert)
        
        alert.addTextField { textField in
            textField.text = modelInfo.localizedDisplayName
            textField.clearButtonMode = .always
        }
        
        let saveAction = UIAlertAction(title: NSLocalizedString("common.save", comment: ""), style: .default) { _ in
            if let newName = alert.textFields?.first?.text {
                ModelManager.shared.updateDisplayName(for: modelInfo.id, newName: newName)
                self.tableView.reloadData()
                self.onModelChanged?()
            }
        }
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel)
        
        alert.addAction(saveAction)
        alert.addAction(cancelAction)
        present(alert, animated: true)
    }
    
    // スワイプ削除
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            confirmDeleteModel(at: indexPath, isFromSwipe: true)
        }
    }

    private func confirmDeleteModel(at indexPath: IndexPath, isFromSwipe: Bool) {
        guard indexPath.row < ModelManager.shared.models.count else { return }
        
        // 1. 確認ダイアログを作成
        let alert = UIAlertController(
            title: NSLocalizedString("model_list.delete.title", comment: ""),
            message: NSLocalizedString("model_list.delete.message", comment: ""),
            preferredStyle: .alert
        )
        
        // 2. 削除アクション
        let deleteAction = UIAlertAction(title: NSLocalizedString("common.delete", comment: ""), style: .destructive) { _ in
            // 削除実行後にModelManagerとテーブルを更新
            ModelManager.shared.removeModel(at: indexPath.row)
            self.tableView.deleteRows(at: [indexPath], with: .fade)
            self.onModelChanged?()
            
            // 削除後にリロードして選択中チェックマークを更新
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.tableView.reloadData()
            }
        }
        
        // 3. キャンセルアクション
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel) { _ in
            if isFromSwipe {
                // キャンセル時はスワイプ状態を閉じる
                self.tableView.reloadRows(at: [indexPath], with: .automatic)
            }
        }
        
        // 4. 確認アラートを表示
        alert.addAction(cancelAction)
        alert.addAction(deleteAction)
        
        present(alert, animated: true)
    }
    
    // 標準（ロック）モデルはスワイプ削除不可
    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        if ModelManager.shared.models[indexPath.row].isLock {
            return .none
        }
        return .delete
    }
    
    // ラベル管理画面へ遷移
    func openIconManagement(for model: AIModelInfo) {
        let iconVC = LabelManagementViewController()
        iconVC.modelInfo = model
        
        self.navigationController?.pushViewController(iconVC, animated: true)
    }
}

// MARK: - UIDocumentPickerDelegate (ファイルインポート処理)
extension ModelListViewController: UIDocumentPickerDelegate {
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let sourceURL = urls.first else { return }
        
        self.debugLog("モデルのコンパイル・インポート開始")
        
        // インポート処理中のローディング表示
        showLoadingOverlay(message: NSLocalizedString("model_list.importing", comment: ""))
        
        Task {
            do {
                // 1. モデルのコンパイル
                let compiledURL = try await MLModel.compileModel(at: sourceURL)
                
                // 2. 保存先フォルダの準備
                let fileManager = FileManager.default
                let documentDir = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
                let modelsDirectory = documentDir.appendingPathComponent("ImportedModels")
                
                if !fileManager.fileExists(atPath: modelsDirectory.path) {
                    try fileManager.createDirectory(at: modelsDirectory, withIntermediateDirectories: true, attributes: nil)
                }
                
                // 3. 表示名と一意なモデルIDを生成
                let originalName = sourceURL.deletingPathExtension().lastPathComponent
                let uniqueID = "\(originalName)_\(Int(Date().timeIntervalSince1970))"
                let destinationURL = modelsDirectory.appendingPathComponent("\(uniqueID).mlmodelc")
                
                // 4. 既存ファイルがあれば削除して移動
                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.moveItem(at: compiledURL, to: destinationURL)
                
                // 5. 画面の更新（メインスレッド）
                await MainActor.run {
                    self.debugLog("モデルインポート完了")
                    self.hideLoadingOverlay()
                    self.showNewModelNameAlert(for: uniqueID, defaultName: originalName)
                }
                
            } catch {
                self.debugLog("モデルインポートエラー: \(error)")
                await MainActor.run {
                    self.hideLoadingOverlay()
                }
            }
        }
    }
    
    private func showNewModelNameAlert(for uniqueID: String, defaultName: String) {
        let alert = UIAlertController(
            title: NSLocalizedString("model_list.add.title", comment: ""),
            message: NSLocalizedString("model_list.add.message", comment: ""),
            preferredStyle: .alert
        )
        alert.addTextField { textField in
            textField.text = defaultName
            textField.clearButtonMode = .always
        }
        
        let saveAction = UIAlertAction(title: NSLocalizedString("common.add", comment: ""), style: .default) { _ in
            let displayName = alert.textFields?.first?.text ?? defaultName
            ModelManager.shared.addModel(id: uniqueID, displayName: displayName)
            self.tableView.reloadData()
        }
        alert.addAction(saveAction)
        present(alert, animated: true)
    }
}

// MARK: - UITableViewDragDelegate (ドラッグの開始)
extension ModelListViewController: UITableViewDragDelegate {
    
    // アプリ内並び替え用のドラッグアイテム生成
    func tableView(_ tableView: UITableView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        
        let itemProvider = NSItemProvider(object: "\(indexPath.row)" as NSString)
        let dragItem = UIDragItem(itemProvider: itemProvider)
        
        // 移動元IndexPathを保持
        dragItem.localObject = indexPath
        
        return [dragItem]
    }
}

// MARK: - UITableViewDropDelegate (ドロップ時の処理)
extension ModelListViewController: UITableViewDropDelegate {
    
    // ドロップ位置のプレビュー提案
    func tableView(_ tableView: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath destinationIndexPath: IndexPath?) -> UITableViewDropProposal {
        
        if tableView.hasActiveDrag {
            return UITableViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
        }
        return UITableViewDropProposal(operation: .cancel)
    }
    
    // ドロップ確定時の並び替え処理
    func tableView(_ tableView: UITableView, performDropWith coordinator: UITableViewDropCoordinator) {
        
        guard let item = coordinator.items.first,
              let sourceIndexPath = item.sourceIndexPath,
              let destinationIndexPath = coordinator.destinationIndexPath else { return }
        
        // 1. ModelManager内の順序を更新
        ModelManager.shared.moveModel(from: sourceIndexPath.row, to: destinationIndexPath.row)
        
        // 2. テーブル表示を更新
        tableView.performBatchUpdates({
            tableView.deleteRows(at: [sourceIndexPath], with: .automatic)
            tableView.insertRows(at: [destinationIndexPath], with: .automatic)
        }, completion: nil)
        
        // 3. ドロップアニメーションを完了
        coordinator.drop(item.dragItem, toRowAt: destinationIndexPath)
    }
}
