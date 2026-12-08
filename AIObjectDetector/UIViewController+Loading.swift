//
//  UIViewController+Loading.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import PhotosUI
import UniformTypeIdentifiers

// 共通ローディング表示（進捗バー・キャンセル対応）
extension UIViewController {
    
    private static let overlayTag = 9999
    private static let progressViewTag = 8888 // プログレスバー用タグ
    
    // ローディングオーバーレイを表示
    func showLoadingOverlay(message: String? = nil, showProgress: Bool = false, onCancel: (() -> Void)? = nil) {
        
        guard let targetView = self.navigationController?.view ?? self.view else { return }
        if targetView.viewWithTag(UIViewController.overlayTag) != nil { return }
        
        let overlayView = UIView(frame: targetView.bounds)
        overlayView.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        overlayView.tag = UIViewController.overlayTag
        overlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.spacing = 20
        stackView.translatesAutoresizingMaskIntoConstraints = false
        
        // インジケータ
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.startAnimating()
        stackView.addArrangedSubview(indicator)
        
        // メッセージ
        if let message = message {
            let label = UILabel()
            label.text = message
            label.textColor = .white
            label.font = UIFont.boldSystemFont(ofSize: 16)
            label.textAlignment = .center
            label.numberOfLines = 0
            stackView.addArrangedSubview(label)
        }
        
        // showProgressがtrueの場合のみプログレスバーを追加
        if showProgress {
            let progressView = UIProgressView(progressViewStyle: .default)
            progressView.progress = 0.0
            progressView.progressTintColor = .systemBlue
            progressView.trackTintColor = .darkGray
            progressView.tag = UIViewController.progressViewTag
            
            progressView.widthAnchor.constraint(equalToConstant: 200).isActive = true
            stackView.addArrangedSubview(progressView)
        }
        
        // キャンセルボタン
        if let onCancel = onCancel {
            var config = UIButton.Configuration.filled()
            config.title = NSLocalizedString("common.cancel", comment: "")
            config.image = UIImage(systemName: "xmark.circle.fill")
            config.imagePadding = 2
            config.baseBackgroundColor = .systemBlue
            config.baseForegroundColor = .white
            config.cornerStyle = .capsule
            config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10 )
            
            let cancelButton = UIButton(configuration: config)
            
            let action = UIAction { _ in onCancel() }
            cancelButton.addAction(action, for: .touchUpInside)
            stackView.addArrangedSubview(cancelButton)
        }
        
        overlayView.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
            stackView.leadingAnchor.constraint(greaterThanOrEqualTo: overlayView.leadingAnchor, constant: 20),
            stackView.trailingAnchor.constraint(lessThanOrEqualTo: overlayView.trailingAnchor, constant: -20)
        ])
        
        overlayView.alpha = 0
        targetView.addSubview(overlayView)
        UIView.animate(withDuration: 0.2) {
            overlayView.alpha = 1
        }
    }
    
    // プログレスバーの更新用
    func updateLoadingProgress(_ progress: Float) {
        DispatchQueue.main.async {
            guard let targetView = self.navigationController?.view ?? self.view,
                  let progressView = targetView.viewWithTag(UIViewController.progressViewTag) as? UIProgressView else {
                // プログレスバー未表示時は何もしない
                return
            }
            progressView.setProgress(progress, animated: true)
        }
    }
    
    // ローディングオーバーレイを非表示
    func hideLoadingOverlay() {
        guard let targetView = self.navigationController?.view ?? self.view else { return }
        if let overlayView = targetView.viewWithTag(UIViewController.overlayTag) {
            UIView.animate(withDuration: 0.2, animations: {
                overlayView.alpha = 0
            }) { _ in
                overlayView.removeFromSuperview()
            }
        }
    }
    
    // PHPickerResultから動画・静止画とファイル名を抽出
    func processPickedMedia(
        provider: NSItemProvider,
        onVideoLoaded: @escaping (URL) -> Void,
        onImageLoaded: @escaping (UIImage, String) -> Void
    ) {
        // キャンセル状態をクロージャ内で安全に共有するためのクラス
        class LoadingState { var isCancelled = false }
        let state = LoadingState()
                
        // 動画の場合
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            var localProgress: Progress?
            
            DispatchQueue.main.async {
                self.showLoadingOverlay(message: NSLocalizedString("loading.preparing_video", comment: ""), showProgress: true) {
                    state.isCancelled = true
                    localProgress?.cancel()
                    self.hideLoadingOverlay()
                }
            }
            
            localProgress = provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] url, error in
                if state.isCancelled || error != nil {
                    DispatchQueue.main.async { self?.hideLoadingOverlay() }
                    return
                }
                
                guard let url = url else {
                    DispatchQueue.main.async { self?.hideLoadingOverlay() }
                    return
                }
                
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: tempURL)
                try? FileManager.default.copyItem(at: url, to: tempURL)
                
                DispatchQueue.main.async {
                    if !state.isCancelled {
                        self?.hideLoadingOverlay()
                        onVideoLoaded(tempURL)
                    }
                }
            }
            
            // プログレスバーの更新タイマー
            if let progress = localProgress {
                Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
                    self?.updateLoadingProgress(Float(progress.fractionCompleted))
                    if progress.isFinished || progress.isCancelled || state.isCancelled {
                        timer.invalidate()
                    }
                }
            }
        }
        // 静止画の場合
        // 1. 画像のUTIを特定
        else if let typeIdentifier = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
            
            DispatchQueue.main.async {
                self.showLoadingOverlay(message: NSLocalizedString("loading.loading_image", comment: ""), showProgress: false)
            }
            
            // 2. ファイルURLとして読み込み
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, error in
                
                guard let url = url, error == nil else {
                    DispatchQueue.main.async { self?.hideLoadingOverlay() }
                    return
                }
                
                // 3. 元のファイル名（拡張子付き）を取得
                let exactFileName = url.lastPathComponent
                
                // 4. 一時ファイルが破棄される前にUIImageへ読み込み
                if let data = try? Data(contentsOf: url), let uiImage = UIImage(data: data) {
                    DispatchQueue.main.async {
                        self?.hideLoadingOverlay()
                        onImageLoaded(uiImage, exactFileName)
                    }
                } else {
                    DispatchQueue.main.async { self?.hideLoadingOverlay() }
                }
            }
        }
    }
}
