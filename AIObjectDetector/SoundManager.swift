//
//  SoundManager.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import AVFoundation

class SoundManager {
    static let shared = SoundManager()
    private var player: AVAudioPlayer?
    
    // 音声ファイルを再生（デフォルト拡張子: m4a）
    func playSound(name: String, ext: String = "m4a") {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            #if DEBUG
            print("音声ファイルが見つかりません: \(name).\(ext)")
            #endif
            return
        }
        try? player = AVAudioPlayer(contentsOf: url)
        player?.play()
    }
}
