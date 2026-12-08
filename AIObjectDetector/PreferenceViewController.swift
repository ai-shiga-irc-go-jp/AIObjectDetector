//
//  PreferenceViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

class PreferenceViewController: UIViewController {

    @IBAction func tapResetButton(_ sender: Any) {
        // 1. リセット確認アラートを表示
        let alert = UIAlertController(
            title: NSLocalizedString("settings.reset.title", comment: ""),
            message: NSLocalizedString("settings.reset.message", comment: ""),
            preferredStyle: .alert
        )
        
        let resetAction = UIAlertAction(title: NSLocalizedString("common.reset", comment: ""), style: .destructive) { [weak self] _ in
            self?.executeReset()
        }
        let cancelAction = UIAlertAction(title: NSLocalizedString("common.cancel", comment: ""), style: .cancel, handler: nil)
        
        alert.addAction(resetAction)
        alert.addAction(cancelAction)
        
        present(alert, animated: true)
    }
    
    // 実際のリセット実行処理
    private func executeReset() {
        // 2. Container View 内の子VC（PreferenceTableViewController）を取得
        if let tableVC = self.children.first(where: { $0 is PreferenceTableViewController }) as? PreferenceTableViewController {
            
            // 3. 子VCのリセット処理を実行
            tableVC.resetToDefaultValue()
            self.debugLog("設定リセット完了")
            
        } else {
            self.debugLog("PreferenceTableViewControllerが見つかりません")
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
    }
}
