//
//  IconProvider.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import UIKit

struct IconProvider {
    
    static func getIcon(for label: String, modelID: String) -> UIImage {
        
        let isTotal = (label == Constants.totalLabelString)
        
        // 保存ファイル用の文字列
        let fileString = isTotal ? Constants.totalImageFileString : label
        let safeLabel = fileString.replacingOccurrences(of: "/", with: "_")
        let baseFileName = "\(modelID)_\(safeLabel)"
        
        // 優先順位1: ユーザー選択のシステムアイコン（UserDefaults）
        let symbolKey = "CustomSymbol_\(baseFileName)"
        if let savedSymbolName = UserDefaults.standard.string(forKey: symbolKey),
           let symbolImage = UIImage(systemName: savedSymbolName) {
            return symbolImage
        }
        
        // 優先順位2: ユーザー登録画像（Documentsフォルダ）
        let documentDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let customIconURL = documentDir.appendingPathComponent("ModelIcons").appendingPathComponent("\(baseFileName).png")
        if FileManager.default.fileExists(atPath: customIconURL.path),
           let customImage = UIImage(contentsOfFile: customIconURL.path) {
            return customImage
        }
        
        // 優先順位3: 組み込みアイコン（Assets）
        if let builtInImage = UIImage(named: baseFileName) {
            return builtInImage
        }
        
        // 優先順位4: ラベル名からSF Symbolsを自動検索
        if !isTotal {
            // 小文字化・空白除去（例: "Apple Logo" -> "applelogo"）
            let searchName = label.lowercased().replacingOccurrences(of: " ", with: "")
            
            // 塗りつぶし版（.fill）を優先検索
            if let fillImage = UIImage(systemName: "\(searchName).fill") {
                return fillImage
            }
            
            // 標準シンボルを検索
            if let normalImage = UIImage(systemName: searchName) {
                return normalImage
            }
        }
        
        // 優先順位5: デフォルトアイコン
        if isTotal {
            return UIImage(systemName: Constants.modelIconName) ?? UIImage()
        } else {
            return UIImage(systemName: Constants.labelIconName) ?? UIImage()
        }
    }
}
