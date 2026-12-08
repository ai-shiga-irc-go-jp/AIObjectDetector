//
//  ModelManager.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import UIKit

// AIモデル情報
struct AIModelInfo: Codable, Equatable {
    var id: String          // モデルファイルID（.mlmodelcのベース名）
    var displayName: String // 表示名
    var isLock: Bool        // 削除・編集不可の標準モデルなら true

    // 標準モデルは現在の言語に応じた表示名を返す（ユーザー追加モデルは登録名を維持）
    var localizedDisplayName: String {
        if isLock {
            switch id {
            case "yolo26n":
                return NSLocalizedString("model.default.yolo26n", comment: "")
            case "strawberry-createml":
                return NSLocalizedString("model.default.strawberry", comment: "")
            case "nut-r-yolo11n":
                return NSLocalizedString("model.default.nut", comment: "")
            default:
                return displayName
            }
        }
        return displayName
    }
}

// AIモデル一覧を管理するシングルトン
class ModelManager : DebugLoggable{
    static let shared = ModelManager()
    private let listKey = "saved_aimodels_list"
    
    // 現在のモデルリスト
    var models: [AIModelInfo] = []
    
    var safeDefaultModelID: String {
        return models.first?.id ?? "" // リストが空っぽなら空文字を返す
    }
    
    // 初期設定＆名前引き当て用の「デフォルトモデル一覧」
    static let defaultModels: [AIModelInfo] = [
        AIModelInfo(id: "strawberry-createml", displayName: NSLocalizedString("model.default.strawberry", comment: ""), isLock: true)
    ]
    
    private init() {
        loadModels()
        // 起動時に保存リストと実ファイルを同期
        syncModelsWithFileSystem()
    }
    
    // MARK: - 実態との同期ロジック
    // 同期結果の通知メッセージ
    var pendingSyncMessage: String? = nil
    
    func syncModelsWithFileSystem() {
        self.debugLog("モデルの整合性チェック開始")
        
        var actualFiles: [String: URL] = [:]
        // 1. アプリ内（Bundle）の標準モデル
        if let bundleURLs = Bundle.main.urls(forResourcesWithExtension: "mlmodelc", subdirectory: nil) {
            for url in bundleURLs {
                let id = url.deletingPathExtension().lastPathComponent
                actualFiles[id] = url
            }
        }
        
        // 2. ユーザー追加分（Documents/ImportedModels）
        let documentDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let importedDir = documentDir.appendingPathComponent("ImportedModels")
        if let importedURLs = try? FileManager.default.contentsOfDirectory(at: importedDir, includingPropertiesForKeys: nil) {
            for url in importedURLs where url.pathExtension == "mlmodelc" {
                let id = url.deletingPathExtension().lastPathComponent
                actualFiles[id] = url
            }
        }
        
        var updatedList: [AIModelInfo] = []
        
        // 増減したモデル名の記録用
        var removedNames: [String] = []
        var addedNames: [String] = []
        
        // 保存リストにあり実ファイルがないモデルを削除
        for savedModel in self.models {
            if actualFiles.keys.contains(savedModel.id) {
                updatedList.append(savedModel)
                actualFiles.removeValue(forKey: savedModel.id)
            } else {
                removedNames.append(savedModel.localizedDisplayName)
                cleanupDeletedModelData(modelID: savedModel.id)
            }
        }
        
        // 保存リストになく実ファイルがあるモデルを追加
        for (newID, url) in actualFiles {
            let isBundleModel = url.path.contains(Bundle.main.bundlePath)
            
            // 標準モデル一覧に定義があればその表示名を採用
            let defaultName = ModelManager.defaultModels.first(where: { $0.id == newID })?.displayName
            let finalDisplayName = defaultName ?? newID
            
            let newModel = AIModelInfo(id: newID, displayName: finalDisplayName, isLock: isBundleModel)
            updatedList.append(newModel)
            
            addedNames.append(newModel.localizedDisplayName)
        }
        
        self.models = updatedList
        saveModels()
        
        let currentID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? self.safeDefaultModelID
        if !self.models.contains(where: { $0.id == currentID }) {
            UserDefaults.standard.set(self.safeDefaultModelID, forKey: Constants.selectedModelKey)
        }
        
        // 変更があれば通知メッセージを作成
        if !addedNames.isEmpty || !removedNames.isEmpty {
            var msg = ""
            if !addedNames.isEmpty {
                msg += NSLocalizedString("model_sync.added_header", comment: "") + "\n" + addedNames.joined(separator: "\n") + "\n\n"
            }
            if !removedNames.isEmpty {
                msg += NSLocalizedString("model_sync.removed_header", comment: "") + "\n" + removedNames.joined(separator: "\n")
            }
            self.pendingSyncMessage = msg.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    
    // 同期結果の通知アラートを表示
    func presentSyncAlertIfNeeded(on viewController: UIViewController) {
        guard let message = pendingSyncMessage else { return }
        
        let alert = UIAlertController(title: NSLocalizedString("model_sync.alert.title", comment: ""), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("common.confirm", comment: ""), style: .default, handler: nil))
        
        DispatchQueue.main.async {
            viewController.present(alert, animated: true)
            self.pendingSyncMessage = nil // 表示後にメッセージをクリア
        }
    }
    
    // 保存されているリストを読み込む
    func loadModels() {
        if let data = UserDefaults.standard.data(forKey: listKey),
           let savedModels = try? JSONDecoder().decode([AIModelInfo].self, from: data) {
            self.models = savedModels
        } else {
            self.models = ModelManager.defaultModels
            saveModels()
        }
    }
    
    // リストを保存する
    func saveModels() {
        if let data = try? JSONEncoder().encode(models) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
    }
    
    // モデルを新しく追加する（ユーザー追加分は鍵なし: false）
    func addModel(id: String, displayName: String) {
        let newModel = AIModelInfo(id: id, displayName: displayName, isLock: false)
        models.append(newModel)
        saveModels()
    }
    
    // 既存モデルの名前を変更する
    func updateDisplayName(for id: String, newName: String) {
        if let index = models.firstIndex(where: { $0.id == id }) {
            models[index].displayName = newName
            saveModels()
        }
    }
    
    // モデル削除時に関連ファイル・履歴を一括削除
    func removeModel(at index: Int) {
        // 1. ロック（標準）モデルは削除不可
        guard !models[index].isLock else { return }
        
        // 2. 削除対象のモデルIDを保持
        let targetModelID = models[index].id
        
        // 3. リストから削除して保存
        models.remove(at: index)
        saveModels()
        
        // 4. 関連ファイル・アイコン・履歴を削除
        cleanupDeletedModelData(modelID: targetModelID)
    }
    
    // 並び替え用
    func moveModel(from sourceIndex: Int, to destinationIndex: Int) {
        let movedModel = models.remove(at: sourceIndex)
        models.insert(movedModel, at: destinationIndex)
        saveModels()
    }
    
    // MARK: - 関連データ削除
    private func cleanupDeletedModelData(modelID: String) {
        let fileManager = FileManager.default
        let documentDir = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        
        // 1. モデルファイル本体（.mlmodelc）を削除
        let modelURL = documentDir.appendingPathComponent("ImportedModels").appendingPathComponent("\(modelID).mlmodelc")
        if fileManager.fileExists(atPath: modelURL.path) {
            try? fileManager.removeItem(at: modelURL)
            self.debugLog("モデル本体を削除: \(modelID)")
        }
        
        // 2. 関連アイコン画像を削除
        let iconsDir = documentDir.appendingPathComponent("ModelIcons")
        if let fileNames = try? fileManager.contentsOfDirectory(atPath: iconsDir.path) {
            for fileName in fileNames {
                if fileName.hasPrefix("\(modelID)_") {
                    let fileURL = iconsDir.appendingPathComponent(fileName)
                    try? fileManager.removeItem(at: fileURL)
                    self.debugLog("アイコン削除: \(fileName)")
                }
            }
        }
        
        // 3. 関連履歴を削除
        let logKey = Constants.logKey
        if let data = UserDefaults.standard.data(forKey: logKey),
           var allLogs = try? JSONDecoder().decode([ResultsLog].self, from: data) {
            
            let originalCount = allLogs.count
            allLogs.removeAll { $0.modelID == modelID }
            
            if allLogs.count < originalCount {
                if let encodedData = try? JSONEncoder().encode(allLogs) {
                    UserDefaults.standard.set(encodedData, forKey: logKey)
                    self.debugLog("関連履歴を削除: \(originalCount - allLogs.count)件")
                }
            }
        }
        
        // 4. 選択中モデルが削除された場合は先頭モデルへフォールバック
        let currentSelectedModel = UserDefaults.standard.string(forKey: Constants.selectedModelKey)
        
        if currentSelectedModel == modelID {
            let fallbackID = self.safeDefaultModelID
            
            UserDefaults.standard.set(fallbackID, forKey: Constants.selectedModelKey)
            self.debugLog("削除されたモデルの代替として \(fallbackID) を選択")
            
            // 解析画面へモデル変更を通知
            NotificationCenter.default.post(name: Constants.settingsRequireReanalysisNotification, object: nil)
        }
    }
}
