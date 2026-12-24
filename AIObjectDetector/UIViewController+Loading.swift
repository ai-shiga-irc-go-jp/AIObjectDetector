//
//  UIViewController+Loading.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers

// MARK: - 利用可能カメラ探索ヘルパー（内蔵・USB-C外部・Mac互換対応）
struct SelectableCamera {
    let title: String
    let device: AVCaptureDevice
}

enum CameraDiscoveryHelper {
    /// USB-C 外部カメラ（UVC）が1台以上接続されているか
    static func hasExternalCamera() -> Bool {
        if #available(iOS 17.0, *) {
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.external],
                mediaType: .video,
                position: .unspecified
            )
            return !discovery.devices.isEmpty
        }
        return false
    }

    /// 選択可能なカメラ一覧を返す（Mac互換の重複エントリ除外・実名表示に対応）
    /// - Parameter includeFrontCamera: iPhone/iPad で前面カメラも選択肢に含めるか（解析画面内のカメラ切替ボタンでは true）
    static func selectableCameras(includeFrontCamera: Bool) -> [SelectableCamera] {
        let isMac = ProcessInfo.processInfo.isiOSAppOnMac
        var result: [SelectableCamera] = []
        var seenIDs = Set<String>()

        if isMac {
            var seenMacHardwareKeys = Set<String>()
            var deviceTypes: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
            if #available(iOS 17.0, *) {
                deviceTypes.append(.external)
            }
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: deviceTypes,
                mediaType: .video,
                position: .unspecified
            )
            for dev in discovery.devices {
                guard !seenIDs.contains(dev.uniqueID) else { continue }
                let hwKey = "\(dev.modelID)|\(dev.localizedName)"
                guard !seenMacHardwareKeys.contains(hwKey) else { continue }
                seenIDs.insert(dev.uniqueID)
                seenMacHardwareKeys.insert(hwKey)
                result.append(SelectableCamera(title: dev.localizedName, device: dev))
            }
            return result
        }

        // iPhone / iPad：背面カメラ
        if let backBuiltIn = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
            seenIDs.insert(backBuiltIn.uniqueID)
            result.append(SelectableCamera(
                title: NSLocalizedString("camera_picker.builtin_back", comment: ""),
                device: backBuiltIn
            ))
        }

        // 前面カメラ（解析画面内の切替ボタン、または背面カメラ非搭載機種）
        if let frontBuiltIn = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
           !seenIDs.contains(frontBuiltIn.uniqueID),
           (includeFrontCamera || result.isEmpty) {
            seenIDs.insert(frontBuiltIn.uniqueID)
            result.append(SelectableCamera(
                title: NSLocalizedString("camera_picker.builtin_front", comment: ""),
                device: frontBuiltIn
            ))
        }

        // USB-C 外部カメラ（iPadOS 17+ / iOS 17+）
        if #available(iOS 17.0, *) {
            let extDiscovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.external],
                mediaType: .video,
                position: .unspecified
            )
            for ext in extDiscovery.devices where !seenIDs.contains(ext.uniqueID) {
                seenIDs.insert(ext.uniqueID)
                let title = String(format: NSLocalizedString("camera_picker.external_format", comment: ""), ext.localizedName)
                result.append(SelectableCamera(title: title, device: ext))
            }
        }

        // フォールバック：上記で何も取れない場合のデフォルトビデオデバイス
        if result.isEmpty, let fallback = AVCaptureDevice.default(for: .video) {
            result.append(SelectableCamera(title: fallback.localizedName, device: fallback))
        }

        return result
    }
}

// MARK: - 前回セッション（カメラ・動画・静止画・カウント状態）の永続記憶ストア
struct SavedCameraInfo: Codable {
    let uniqueID: String
    let modelID: String
    let localizedName: String
}

struct SavedVideoState: Codable {
    let fileName: String
    var currentTime: Double
    var userRotationSteps: Int
    var countingDisplayModeRaw: String
    var objectCounter: [String: Int]
    var objectLabels: [String]
    var modelID: String
    var hasCompletedVideo: Bool
    var analysisEndDate: Date?
}

struct SavedStillImageState: Codable {
    let storedFileName: String
    let originalFileName: String
    var userRotationSteps: Int
}

enum LastSessionStore {
    private static var baseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        var dir = appSupport.appendingPathComponent("LastSelectedMedia", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? dir.setResourceValues(resourceValues)
        }
        return dir
    }

    private static var videoDirectory: URL {
        let dir = baseDirectory.appendingPathComponent("video", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static var stillDirectory: URL {
        let dir = baseDirectory.appendingPathComponent("still", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// 指定 URL が永続保存領域（LastSelectedMedia）配下かどうかを返す
    static func isPersistentMediaURL(_ url: URL) -> Bool {
        return url.standardizedFileURL.path.hasPrefix(baseDirectory.standardizedFileURL.path)
    }

    // MARK: カメラ記憶
    static func saveLastCamera(device: AVCaptureDevice) {
        let info = SavedCameraInfo(
            uniqueID: device.uniqueID,
            modelID: device.modelID,
            localizedName: device.localizedName
        )
        if let data = try? JSONEncoder().encode(info) {
            UserDefaults.standard.set(data, forKey: Constants.lastCameraInfoKey)
        }
    }

    /// 前回使用したカメラが現在も利用可能であれば返す（切断・不在なら nil）
    static func resolveLastAvailableCamera() -> AVCaptureDevice? {
        guard let data = UserDefaults.standard.data(forKey: Constants.lastCameraInfoKey),
              let saved = try? JSONDecoder().decode(SavedCameraInfo.self, from: data) else {
            return nil
        }
        let available = CameraDiscoveryHelper.selectableCameras(includeFrontCamera: true)
        if let exact = available.first(where: { $0.device.uniqueID == saved.uniqueID }) {
            return exact.device
        }
        if let hwMatch = available.first(where: {
            $0.device.modelID == saved.modelID && $0.device.localizedName == saved.localizedName
        }) {
            return hwMatch.device
        }
        return nil
    }

    // MARK: 動画記憶
    /// 選択された動画ファイルを永続領域へ保存し、その永続 URL を返す（旧ファイルは入れ替え削除）
    static func persistPickedVideo(from sourceURL: URL) -> URL? {
        let fm = FileManager.default
        let dir = videoDirectory
        let fileName = sourceURL.lastPathComponent.isEmpty ? "last_video.mov" : sourceURL.lastPathComponent
        let destURL = dir.appendingPathComponent(fileName)

        // すでに同じ永続ファイルであればそのまま返す
        if sourceURL.standardizedFileURL == destURL.standardizedFileURL, fm.fileExists(atPath: destURL.path) {
            return destURL
        }

        // 旧ファイルを一掃
        if let existing = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in existing {
                try? fm.removeItem(at: item)
            }
        }

        do {
            try fm.copyItem(at: sourceURL, to: destURL)
            // 一時ディレクトリのコピー元なら片付け
            if sourceURL.standardizedFileURL.path.hasPrefix(fm.temporaryDirectory.standardizedFileURL.path) {
                try? fm.removeItem(at: sourceURL)
            }
            return destURL
        } catch {
            return nil
        }
    }

    static func saveVideoState(_ state: SavedVideoState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Constants.lastVideoStateKey)
        }
    }

    static func loadVideoState() -> SavedVideoState? {
        guard let data = UserDefaults.standard.data(forKey: Constants.lastVideoStateKey),
              let state = try? JSONDecoder().decode(SavedVideoState.self, from: data) else {
            return nil
        }
        return state
    }

    /// 記憶している動画ファイルが実在する場合のみ (URL, SavedVideoState) を返す
    static func loadSavedVideo() -> (url: URL, state: SavedVideoState)? {
        guard let state = loadVideoState() else { return nil }
        let fileURL = videoDirectory.appendingPathComponent(state.fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        return (fileURL, state)
    }

    // MARK: 静止画記憶
    /// 選択された静止画を正立JPEGとして永続保存し、状態メタデータを記録する
    static func persistPickedStillImage(image: UIImage, originalFileName: String) {
        let fm = FileManager.default
        let dir = stillDirectory
        let storedFileName = "last_still_image.jpg"
        let destURL = dir.appendingPathComponent(storedFileName)

        if let existing = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in existing {
                try? fm.removeItem(at: item)
            }
        }

        // imageOrientation をピクセルデータへ焼き込んだ正立画像として保存（向きズレ防止）
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let pixelSize = CGSize(
            width: max(1, image.size.width * image.scale),
            height: max(1, image.size.height * image.scale)
        )
        let rendered = UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: pixelSize))
        }

        guard let data = rendered.jpegData(compressionQuality: 0.95) ?? image.jpegData(compressionQuality: 0.95) else {
            return
        }
        do {
            try data.write(to: destURL, options: .atomic)
            let state = SavedStillImageState(
                storedFileName: storedFileName,
                originalFileName: originalFileName,
                userRotationSteps: 0
            )
            if let encoded = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(encoded, forKey: Constants.lastStillImageStateKey)
            }
        } catch {
            // 保存失敗時は記憶なし扱い
        }
    }

    static func updateStillImageRotation(_ steps: Int) {
        guard let data = UserDefaults.standard.data(forKey: Constants.lastStillImageStateKey),
              var state = try? JSONDecoder().decode(SavedStillImageState.self, from: data) else {
            return
        }
        state.userRotationSteps = ((steps % 4) + 4) % 4
        if let encoded = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(encoded, forKey: Constants.lastStillImageStateKey)
        }
    }

    /// 記憶している静止画ファイルが実在する場合のみ (UIImage, SavedStillImageState) を返す
    static func loadSavedStillImage() -> (image: UIImage, state: SavedStillImageState)? {
        guard let data = UserDefaults.standard.data(forKey: Constants.lastStillImageStateKey),
              let state = try? JSONDecoder().decode(SavedStillImageState.self, from: data) else {
            return nil
        }
        let fileURL = stillDirectory.appendingPathComponent(state.storedFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let image = UIImage(contentsOfFile: fileURL.path) else {
            return nil
        }
        return (image, state)
    }
}

// MARK: - 機能アイコン付き共通選択ダイアログ（iOS / iPadOS / Mac 共通）
struct IconSelectionOption {
    let title: String
    let isSelected: Bool
    let isDestructive: Bool
    let handler: () -> Void

    init(title: String, isSelected: Bool = false, isDestructive: Bool = false, handler: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.handler = handler
    }
}

final class IconSelectionSheetViewController: UIViewController {
    private let sheetTitle: String
    private let sheetMessage: String?
    private let symbolName: String
    private let options: [IconSelectionOption]

    private let dimView = UIView()
    private let cardView = UIView()

    init(title: String, message: String? = nil, symbolName: String, options: [IconSelectionOption]) {
        self.sheetTitle = title
        self.sheetMessage = message
        self.symbolName = symbolName
        self.options = options
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dimView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dimView)
        let tapBg = UITapGestureRecognizer(target: self, action: #selector(handleCancel))
        dimView.addGestureRecognizer(tapBg)

        cardView.backgroundColor = .secondarySystemGroupedBackground
        cardView.layer.cornerRadius = 18
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOpacity = 0.22
        cardView.layer.shadowRadius = 18
        cardView.layer.shadowOffset = CGSize(width: 0, height: 8)
        cardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cardView)

        // 上部アイコンバッジ（メインボタンと同じ SF Symbol）
        let iconBadge = UIView()
        iconBadge.backgroundColor = .systemBlue
        iconBadge.layer.cornerRadius = 14
        iconBadge.translatesAutoresizingMaskIntoConstraints = false

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
        let iconImageView = UIImageView(image: UIImage(systemName: symbolName, withConfiguration: symbolConfig))
        iconImageView.tintColor = .white
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconBadge.addSubview(iconImageView)

        let titleLabel = UILabel()
        titleLabel.text = sheetTitle
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        let useFilledButtonStyle = (sheetMessage != nil) || options.contains { $0.isDestructive }

        let optionsStack = UIStackView()
        optionsStack.axis = .vertical
        optionsStack.spacing = useFilledButtonStyle ? 10 : 0

        for (index, option) in options.enumerated() {
            if index > 0 && !useFilledButtonStyle {
                let separator = UIView()
                separator.backgroundColor = .separator
                separator.translatesAutoresizingMaskIntoConstraints = false
                separator.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                optionsStack.addArrangedSubview(separator)
            }

            let button = UIButton(type: .system)
            var config = useFilledButtonStyle ? UIButton.Configuration.gray() : UIButton.Configuration.plain()
            config.title = option.title
            if useFilledButtonStyle {
                config.cornerStyle = .medium
            }
            if option.isDestructive {
                config.baseForegroundColor = .systemRed
            } else if useFilledButtonStyle {
                config.baseForegroundColor = .systemBlue
            } else {
                config.baseForegroundColor = option.isSelected ? .systemBlue : .label
            }
            config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
            if option.isSelected {
                config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))
                config.imagePlacement = .trailing
                config.imagePadding = 8
            }
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                let isBold = option.isSelected || option.isDestructive || useFilledButtonStyle
                outgoing.font = UIFont.systemFont(ofSize: 16, weight: isBold ? .semibold : .regular)
                return outgoing
            }
            button.configuration = config
            button.titleLabel?.numberOfLines = 2
            button.titleLabel?.textAlignment = .center
            button.tag = index
            button.addTarget(self, action: #selector(handleOptionTap(_:)), for: .touchUpInside)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: useFilledButtonStyle ? 42 : 46).isActive = true
            optionsStack.addArrangedSubview(button)
        }

        let cancelButton = UIButton(type: .system)
        var cancelConfig = UIButton.Configuration.gray()
        cancelConfig.title = NSLocalizedString("common.cancel", comment: "")
        cancelConfig.baseForegroundColor = .label
        cancelConfig.cornerStyle = .medium
        cancelConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            return outgoing
        }
        cancelButton.configuration = cancelConfig
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.heightAnchor.constraint(equalToConstant: 42).isActive = true

        var headerViews: [UIView] = [iconBadge, titleLabel]
        if let message = sheetMessage, !message.isEmpty {
            let messageLabel = UILabel()
            messageLabel.text = message
            messageLabel.font = .systemFont(ofSize: 14, weight: .regular)
            messageLabel.textColor = .secondaryLabel
            messageLabel.textAlignment = .center
            messageLabel.numberOfLines = 0
            headerViews.append(messageLabel)
        }
        let headerStack = UIStackView(arrangedSubviews: headerViews)
        headerStack.axis = .vertical
        headerStack.alignment = .center
        headerStack.spacing = 8
        headerStack.setCustomSpacing(12, after: iconBadge)

        let mainStack = UIStackView(arrangedSubviews: [headerStack, optionsStack, cancelButton])
        mainStack.axis = .vertical
        mainStack.spacing = useFilledButtonStyle ? 10 : 14
        mainStack.setCustomSpacing(useFilledButtonStyle ? 14 : 10, after: headerStack)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(mainStack)

        let preferredWidth = cardView.widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            dimView.topAnchor.constraint(equalTo: view.topAnchor),
            dimView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dimView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            cardView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cardView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            preferredWidth,
            cardView.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32),

            iconBadge.widthAnchor.constraint(equalToConstant: 56),
            iconBadge.heightAnchor.constraint(equalToConstant: 56),
            iconImageView.centerXAnchor.constraint(equalTo: iconBadge.centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),

            mainStack.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 22),
            mainStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -18),
            mainStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 18),
            mainStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -18)
        ])

        cardView.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        cardView.alpha = 0
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut]) {
            self.cardView.transform = .identity
            self.cardView.alpha = 1
        }
    }

    @objc private func handleOptionTap(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < options.count else { return }
        let selectedOption = options[sender.tag]
        dismiss(animated: true) {
            selectedOption.handler()
        }
    }

    @objc private func handleCancel() {
        dismiss(animated: true)
    }
}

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
                
                let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let tempURL = tempDir.appendingPathComponent(url.lastPathComponent)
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

    /// 機能アイコン付きの共通選択ダイアログを表示
    func presentIconSelectionSheet(
        title: String,
        message: String? = nil,
        symbolName: String,
        options: [IconSelectionOption]
    ) {
        let sheet = IconSelectionSheetViewController(
            title: title,
            message: message,
            symbolName: symbolName,
            options: options
        )
        present(sheet, animated: true)
    }

    /// 動画・静止画の選択シート（「写真ライブラリ」／「ファイル」）を表示
    func presentMediaSourceActionSheet(
        isMovie: Bool,
        sourceView: UIView? = nil,
        barButtonItem: UIBarButtonItem? = nil,
        onPhotoLibrary: @escaping () -> Void,
        onFiles: @escaping () -> Void
    ) {
        let titleKey = isMovie ? "media_picker.sheet.video_title" : "media_picker.sheet.image_title"
        let symbolName = isMovie ? "film.fill" : "photo.fill"
        presentIconSelectionSheet(
            title: NSLocalizedString(titleKey, comment: ""),
            symbolName: symbolName,
            options: [
                IconSelectionOption(
                    title: NSLocalizedString("media_picker.sheet.photo_library", comment: ""),
                    handler: onPhotoLibrary
                ),
                IconSelectionOption(
                    title: NSLocalizedString("media_picker.sheet.files", comment: ""),
                    handler: onFiles
                )
            ]
        )
    }

    /// UIDocumentPickerViewController（ファイル・iCloud Drive・Google Drive等）から選択された動画・静止画を読み込む
    func processPickedDocument(
        url: URL,
        isMovie: Bool,
        onVideoLoaded: @escaping (URL) -> Void,
        onImageLoaded: @escaping (UIImage, String) -> Void
    ) {
        let loadingKey = isMovie ? "loading.preparing_video" : "loading.loading_image"
        DispatchQueue.main.async {
            self.showLoadingOverlay(message: NSLocalizedString(loadingKey, comment: ""), showProgress: false)
        }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let needsStop = url.startAccessingSecurityScopedResource()
            defer {
                if needsStop { url.stopAccessingSecurityScopedResource() }
            }
            
            let exactFileName = url.lastPathComponent
            
            if isMovie {
                let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                let tempURL = tempDir.appendingPathComponent(exactFileName)
                do {
                    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: tempURL.path) {
                        try FileManager.default.removeItem(at: tempURL)
                    }
                    try FileManager.default.copyItem(at: url, to: tempURL)
                    DispatchQueue.main.async {
                        self?.hideLoadingOverlay()
                        onVideoLoaded(tempURL)
                    }
                } catch {
                    DispatchQueue.main.async {
                        self?.hideLoadingOverlay()
                        self?.showMediaLoadErrorAlert()
                    }
                }
            } else {
                if let data = try? Data(contentsOf: url), let uiImage = UIImage(data: data) {
                    DispatchQueue.main.async {
                        self?.hideLoadingOverlay()
                        onImageLoaded(uiImage, exactFileName)
                    }
                } else {
                    DispatchQueue.main.async {
                        self?.hideLoadingOverlay()
                        self?.showMediaLoadErrorAlert()
                    }
                }
            }
        }
    }

    private func showMediaLoadErrorAlert() {
        let alert = UIAlertController(
            title: NSLocalizedString("common.error", comment: ""),
            message: NSLocalizedString("media_picker.error.load_failed", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("common.ok", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
