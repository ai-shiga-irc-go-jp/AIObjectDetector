//
//  LogDetailViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

class LogDetailViewController: UIViewController {
    
    var log: ResultsLog! // 前の画面から渡されるデータ
    
    @IBOutlet weak var iconImageView: UIImageView!
    @IBOutlet weak var dateLabel: UILabel!
    @IBOutlet weak var titleTextField: UITextField!
    
    let logKey = Constants.logKey
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        setupUI()
        setupChildViewController()
        
        // TextFieldのデリゲートを設定（完了ボタン検知用）
        titleTextField.delegate = self
        // 編集が終わった（外をタップした等）ときにも保存
        titleTextField.addTarget(self, action: #selector(titleEditingDidEnd), for: .editingDidEnd)
    }
    
    // --- UIの初期設定 ---
    private func setupUI() {
        // タイトル設定
        titleTextField?.text = log.title
        
        // 日時設定
        let formatter = DateFormatter()
        formatter.dateFormat = "YYYY/MM/dd HH:mm:ss"
        dateLabel?.text = formatter.string(from: log.date)
        
        // アイコン設定
        iconImageView?.image = UIImage(systemName: log.iconName)
        
        // ナビゲーションバーの「大きなタイトル」を防いで段差を解消
        self.navigationItem.largeTitleDisplayMode = .never
    }
    
    // --- 子（ResultsViewController）へのデータ受け渡し ---
    private func setupChildViewController() {
        if let resultsVC = children.first(where: { $0 is ResultsViewController }) as? ResultsViewController {
            
            // 最新の設定（UserDefaults）を読み込み
            let defaults = UserDefaults.standard
            let showAllLabels = defaults.bool(forKey: Constants.showAllLabelsKey)
            let showTotal = defaults.bool(forKey: Constants.showTotalKey)
            
            // 1. 合計表示の設定を反映
            resultsVC.setShowTotal(showTotal)
            
            // 2. ラベル表示のフィルタリング
            if showAllLabels {
                // 全表示設定なら、保存されている全ラベルをそのまま渡す
                resultsVC.objectLabels = log.objectLabels
            } else {
                // 「検出あり（1個以上）」のラベルだけを抜き出して渡す
                let detectedLabels = log.objectLabels.filter { labelName in
                    let count = log.result[labelName] ?? 0
                    return count > 0
                }
                resultsVC.objectLabels = detectedLabels
            }
            
            // 3. データを流し込んで更新
            resultsVC.totalValue = [Constants.totalLabelString: log.totalCount]
            resultsVC.updateResultsView(objectCounter: log.result)
            
            // 4. 透明度設定を反映
            let alpha = defaults.float(forKey: Constants.transparencyKey)
            resultsVC.mainStackView.alpha = CGFloat(alpha)
        }
    }
    
    @IBAction func tapTrashButton(_ sender: Any) {
        // 1. 本当に削除するか確認するアラートを作成
        let alert = UIAlertController(
            title: NSLocalizedString("main.history.delete.title", comment: ""),
            message: NSLocalizedString("log_detail.delete.message", comment: ""),
            preferredStyle: .alert
        )
        
        // キャンセルボタン
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel, handler: nil)
        
        // 削除ボタン（文字が赤くなる .destructive を指定）
        let deleteAction = UIAlertAction(title: NSLocalizedString("common.delete", comment: ""), style: .destructive) { [weak self] _ in
            // 「削除」が押されたら実行する処理
            self?.executeDelete()
        }
                
                alert.addAction(cancelAction)
                alert.addAction(deleteAction)
                
                // アラートを表示
                present(alert, animated: true)
    }
    
    // --- 削除処理 ---
    private func executeDelete() {
        let userDefaults = UserDefaults.standard
        
        // 1. UserDefaultsからデータを読み込む
        guard let data = userDefaults.data(forKey: logKey),
              var logs = try? JSONDecoder().decode([ResultsLog].self, from: data) else { return }
        
        // 2. 該当UUIDのログを削除
        logs.removeAll(where: { $0.id == self.log.id })
        
        // 3. 更新された配列を再エンコードして保存
        if let encoded = try? JSONEncoder().encode(logs) {
            userDefaults.set(encoded, forKey: logKey)
            self.debugLog("ログを削除: \(self.log.id)")
            
            // 4. 自動的に前の一覧画面に戻る
            self.navigationController?.popViewController(animated: true)
        }
    }
    
    // MARK: - CSV Export & Share (LogDetailViewController / 単独対応)
    @IBAction func tapShareButton(_ sender: UIBarButtonItem) {
        
        // 詳細画面が持っている1件のログ
        guard let currentLog = self.log else { return }
        
        // 1. 対象ログからCSVファイルを生成
        guard let csvURL = CSVExporter.generateCSV(from: [currentLog]) else { return }
        
        // 2. 共有シートの準備
        let activityVC = UIActivityViewController(activityItems: [csvURL], applicationActivities: nil)
        
        // iPad向けポップオーバー基準位置を設定
        activityVC.popoverPresentationController?.barButtonItem = sender
        
        // 3. 共有シートを表示
        self.present(activityVC, animated: true, completion: nil)
    }
    
    // --- 保存ロジック（UUID利用） ---
    @objc private func titleEditingDidEnd() {
        if let newTitle = titleTextField.text {
            saveUpdatedTitle(newTitle)
        }
    }
    
    func saveUpdatedTitle(_ newTitle: String) {
        let userDefaults = UserDefaults.standard
        
        // 1. データの読み出し
        guard let data = userDefaults.data(forKey: logKey) else {
            self.debugLog("保存データが存在しません")
            return
        }
        
        do {
            // 2. 配列としてデコード
            var logs = try JSONDecoder().decode([ResultsLog].self, from: data)
            
            // 3. UUIDで対象ログを検索
            if let index = logs.firstIndex(where: { $0.id == self.log.id }) {
                
                // 配列内の該当データを直接更新
                logs[index].title = newTitle
                
                // 4. 再エンコードして保存
                let encoded = try JSONEncoder().encode(logs)
                userDefaults.set(encoded, forKey: logKey)
                
                // 5. 手元のインスタンスも同期
                self.log.title = newTitle
                
                self.debugLog("タイトルを更新: \(self.log.id) -> '\(newTitle)'")
            } else {
                // 保存済み配列内に該当IDが存在しない場合
                self.debugLog("対象ログが見つかりません: \(self.log.id)")
                self.debugLog("現在の保存数: \(logs.count)件")
            }
            
        } catch {
            self.debugLog("ログのデコード/エンコード失敗: \(error)")
        }
    }
}

// --- TextFieldのデリゲート（キーボードを閉じた時の挙動） ---
extension LogDetailViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder() // キーボードを閉じる（editingDidEndも発火）
        return true
    }
}
