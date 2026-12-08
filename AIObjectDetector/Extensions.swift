//
//  Extensions.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import UIKit
import CoreML

// UIViewの枠線・角丸設定用IBInspectable拡張
extension UIView {
    
    @IBInspectable var cornerRadius: CGFloat {
        get { return layer.cornerRadius }
        set {
            layer.cornerRadius = newValue
            clipsToBounds = (newValue > 0) // 角丸設定時にclipsToBoundsを有効化
        }
    }
    
    @IBInspectable var borderWidth: CGFloat {
        get { return layer.borderWidth }
        set { layer.borderWidth = newValue }
    }
    
    @IBInspectable var borderColor: UIColor? {
        get {
            if let cgColor = layer.borderColor {
                return UIColor(cgColor: cgColor)
            }
            return nil
        }
        set {
            layer.borderColor = newValue?.cgColor
        }
    }
}

protocol DebugLoggable {}

extension DebugLoggable {
    func debugLog(_ message: @autoclosure () -> String, function: String = #function) {
        #if DEBUG
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let timeString = formatter.string(from: Date())
        let className = String(describing: type(of: self))
        
        print(">> [\(timeString)] \(className).\(function)")
        print("   \(message())")
        #endif
    }
}

// NSObject全体にDebugLoggableを準拠
extension NSObject: DebugLoggable {}

class PassThroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        if hitView == self { return nil }
        return hitView
    }
}

class PassThroughStackView: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hitView = super.hitTest(point, with: event)
        if hitView == self { return nil }
        return hitView
    }
}

extension MLModel {
    // CoreMLモデルメタデータからクラスラベル配列を抽出
    func extractClasses() -> [String] {
        // 1. YOLO形式（userDefined["names"]）から抽出
        if let userDefined = self.modelDescription.metadata[MLModelMetadataKey.creatorDefinedKey] as? [String: String] {
            let classStr = userDefined["names"] ?? userDefined["classes"] ?? ""
            if !classStr.isEmpty {
                var extractedLabels: [Int: String] = [:]
                var maxIndex = -1
                
                let cleaned = classStr.replacingOccurrences(of: "[{}\\[\\]]", with: "", options: .regularExpression)
                let items = cleaned.components(separatedBy: ",")
                
                for (index, item) in items.enumerated() {
                    let parts = item.components(separatedBy: ":")
                    let valStr = parts.last ?? item
                    let name = valStr.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    
                    if !name.isEmpty {
                        if parts.count > 1 {
                            let keyStr = parts.first!.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                            if let keyInt = Int(keyStr) {
                                extractedLabels[keyInt] = name
                                maxIndex = max(maxIndex, keyInt)
                                continue
                            }
                        }
                        extractedLabels[index] = name
                        maxIndex = max(maxIndex, index)
                    }
                }
                
                if maxIndex >= 0 {
                    var tempLabels = [String](repeating: "Unknown", count: maxIndex + 1)
                    for (k, v) in extractedLabels { tempLabels[k] = v }
                    return tempLabels
                }
            }
        }
        
        // 2. 標準CoreMLメタデータ（classLabels）から抽出
        if let aLabels = self.modelDescription.classLabels {
            var labels: [String] = []
            for aLebal in aLabels {
                labels.append(aLebal as! String)
            }
            return labels
        }
        
        // 3. 取得できない場合は空配列を返す
        return []
    }
}

extension UIColor {
    
    // UIColorとHex文字列の相互変換
    func toHexString() -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        self.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
    
    convenience init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: hexSanitized).scanHexInt64(&rgb)
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgb & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
    
    // 24色のデフォルト枠色パレット
    static let systemPalette: [UIColor] = [
        // 基本色（システムカラー系）
        UIColor(hex: "#FF3B30")!, // 0: Red
        UIColor(hex: "#007AFF")!, // 1: Blue
        UIColor(hex: "#34C759")!, // 2: Green
        UIColor(hex: "#FF9500")!, // 3: Orange
        UIColor(hex: "#AF52DE")!, // 4: Purple
        UIColor(hex: "#5AC8FA")!, // 5: Light Blue
        UIColor(hex: "#FF2D55")!, // 6: Pink
        UIColor(hex: "#FFCC00")!, // 7: Yellow
        UIColor(hex: "#5856D6")!, // 8: Indigo
        UIColor(hex: "#00C7BE")!, // 9: Teal
        UIColor(hex: "#32ADE6")!, // 10: Cyan
        UIColor(hex: "#A2845E")!, // 11: Brown
        
        // 拡張色（Material Design系）
        UIColor(hex: "#FF6B22")!, // 12: Coral
        UIColor(hex: "#4CD964")!, // 13: Light Green
        UIColor(hex: "#E91E63")!, // 14: Magenta
        UIColor(hex: "#00BCD4")!, // 15: Turquoise
        UIColor(hex: "#9C27B0")!, // 16: Deep Purple
        UIColor(hex: "#FFC107")!, // 17: Amber
        UIColor(hex: "#8BC34A")!, // 18: Lime
        UIColor(hex: "#3F51B5")!, // 19: Navy Blue
        UIColor(hex: "#009688")!, // 20: Blue Green
        UIColor(hex: "#FF5722")!, // 21: Deep Orange
        UIColor(hex: "#795548")!, // 22: Coffee
        UIColor(hex: "#607D8B")!  // 23: Blue Grey
    ]
    
    // 1. ユーザー設定色を取得（未設定時はnil）
    static func savedColorForLabel(_ label: String, modelID: String) -> UIColor? {
        let colorKey = "CustomColor_\(modelID)_\(label)"
        if let hexString = UserDefaults.standard.string(forKey: colorKey),
           let savedColor = UIColor(hex: hexString) {
            return savedColor
        }
        return nil
    }
    
    // 2. 描画用枠色を取得（設定色優先、未設定時は24色パレットから決定）
    static func colorForLabel(_ label: String, modelID: String) -> UIColor {
        // ユーザー設定色を優先
        if let customColor = savedColorForLabel(label, modelID: modelID) {
            return customColor
        }
        
        // 未指定時はラベル文字列のハッシュ値からパレットのインデックスを算出
        var hash = 0
        for char in label.unicodeScalars {
            hash = Int(char.value) &+ (hash << 5) &- hash
        }
        
        let index = abs(hash) % systemPalette.count
        
        return systemPalette[index]
    }
}

extension CIImage {
    func toPixelBuffer() -> CVPixelBuffer? {
        let attrs = [kCVPixelBufferCGImageCompatibilityKey: kCFBooleanTrue, kCVPixelBufferCGBitmapContextCompatibilityKey: kCFBooleanTrue] as CFDictionary
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, Int(extent.width), Int(extent.height), kCVPixelFormatType_32BGRA, attrs, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }
        
        let context = CIContext()
        context.render(self, to: buffer)
        return buffer
    }
}

extension UIImage.Orientation {
    // UIImage.Orientation を CGImagePropertyOrientation へ変換
    var cgOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: return .up
        case .upMirrored: return .upMirrored
        case .down: return .down
        case .downMirrored: return .downMirrored
        case .left: return .left
        case .leftMirrored: return .leftMirrored
        case .right: return .right
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
