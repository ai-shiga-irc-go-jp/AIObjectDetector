//
//  ResultsLog.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation

struct ResultsLog: Codable {
    
    var id: UUID = UUID()
    
    enum SourceType: String, Codable {
        case camera
        case movieFile
        case stillImage
    }
    
    var iconName: String {
        switch type {
            case .camera: return "video.fill"
            case .movieFile: return "film.fill"
            case .stillImage: return "photo.fill"
        }
    }
    
    
    var title: String = "title"
    var date: Date = Date()
    var type: SourceType = .camera
    var modelID: String? = nil
    var result: [String: Int] = [:]
    
    // その時のラベルの並び順と、合計数を保存する
    var objectLabels: [String] = []
    var totalCount: Int = 0
}

struct CSVExporter {
    
    static func generateCSV(from logs: [ResultsLog]) -> URL? {
        guard !logs.isEmpty else { return nil }
        
        // 1. 動的列の作成
        var orderedKeys: [String] = []
        for log in logs {
            for label in log.objectLabels {
                if !orderedKeys.contains(label) {
                    orderedKeys.append(label)
                }
            }
        }
        
        // 2. ヘッダー行の作成（CSVエスケープ対応）
        let dateHeader = NSLocalizedString("csv.header.date", comment: "")
        let titleHeader = NSLocalizedString("csv.header.title", comment: "")
        let totalHeader = NSLocalizedString("csv.header.total", comment: "")
        var csvText = "\"\(dateHeader)\",\"\(titleHeader)\""
        for key in orderedKeys {
            csvText += ",\"\u{200B}\(key)\""
        }
        csvText += ",\"\(totalHeader)\"\n"
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
        
        // 3. データ行の作成
        for log in logs {
            let dateStr = "\"\(formatter.string(from: log.date))\""
            let titleStr = "\"\(log.title)\""
            
            var row = "\(dateStr),\(titleStr)"
            
            for key in orderedKeys {
                let count = log.result[key] ?? 0
                row += ",\(count)"
            }
            
            let totalStr = "\(log.totalCount)"
            row += ",\(totalStr)\n"
            
            csvText.append(row)
        }
        
        // 4. 出力ファイル名の決定
        let firstTitle = logs.first?.title ?? NSLocalizedString("csv.filename.fallback", comment: "")
        
        // ファイル名に使用できない記号をアンダースコアへ置換
        let safeTitle = firstTitle
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        
        // 1件なら「タイトル.csv」、複数なら複数用フォーマットを適用
        let fileName = logs.count == 1 ? "\(safeTitle).csv" : String(format: NSLocalizedString("csv.filename.multiple_format", comment: ""), safeTitle)
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        
        // 5. UTF-8 BOM をつけて保存し、URLを返す
        do {
            var exportData = Data([0xEF, 0xBB, 0xBF])
            if let csvData = csvText.data(using: .utf8) {
                exportData.append(csvData)
            }
            try exportData.write(to: tempURL, options: .atomic)
            return tempURL
        } catch {
            #if DEBUG
            print("CSV出力エラー: \(error)")
            #endif
            return nil
        }
    }
}
