//
//  MultipleObjectTrackingCounter.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import Foundation
import CoreML
import Vision
import CoreImage
import UIKit
import CoreVideo
import AudioToolbox

protocol MultipleObjectTrackingCounterDelegate: AnyObject {
    func countChanged()
}

extension CGSize { var area: CGFloat { width * height } }

struct DetectedBox {
    let boundingBox: CGRect
    let confidence: Float
    let label: String
}

class MultipleObjectTrackingCounter: DebugLoggable {
    weak var delegate: MultipleObjectTrackingCounterDelegate?
    
    let syncLock = NSRecursiveLock()
    
    let ciContext = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull()
    ])
    var detectorModel: VNCoreMLModel?
    var detectorThreshold:Float = 0.0
    var overlapThreshold:Float = 0.5
    var countFeedback:Bool = true
    
    var isYOLOModel: Bool = false
    
    private var _objectLabels: [String] = []
    var objectLabels: [String] {
        get { syncLock.lock(); defer { syncLock.unlock() }; return _objectLabels }
        set { syncLock.lock(); _objectLabels = newValue; syncLock.unlock() }
    }
    
    private var _objectCounter: [String: Int] = [:]
    var objectCounter: [String: Int] {
        get { syncLock.lock(); defer { syncLock.unlock() }; return _objectCounter }
        set { syncLock.lock(); _objectCounter = newValue; syncLock.unlock() }
    }
    
    var totalCount: Int {
        syncLock.lock()
        defer { syncLock.unlock() }
        return _objectCounter.values.reduce(0, +)
    }
    
    private var _trackedObjects: [ObjectTracker] = []
    var trackedObjects: [ObjectTracker] {
        get { syncLock.lock(); defer { syncLock.unlock() }; return _trackedObjects }
        set { syncLock.lock(); _trackedObjects = newValue; syncLock.unlock() }
    }
    
    var newPixelBuffer: CVPixelBuffer?
    var oldPixelBuffer: CVPixelBuffer?
    var orientation: UIInterfaceOrientation? = UIInterfaceOrientation.landscapeRight;
    var cameraShift = CGPoint.zero
    private var shiftHistory: [CGPoint] = []
    private let shiftHistoryNum:Int = 4
    var movedEnough: Bool = false
    var activeVector: CGPoint = .zero
    var debugStaticObject = CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1)
    var imageOrientation: CGImagePropertyOrientation = .up
    
    // 手動カウントライン用プロパティ
    var lineMode: Int = 0 // 0: 自動(オプティカルフロー), 1: 手動(マニュアル)
    var manualP1: CGPoint = CGPoint(x: 0.1, y: 0.5) // 線の始点（画面に対する割合 0.0~1.0）
    var manualP2: CGPoint = CGPoint(x: 0.9, y: 0.5) // 線の終点

    // ライブカウント用の前回カウント・ブザークールダウン管理
    private var lastLiveCounts: [String: Int] = [:]
    private var lastLiveBuzzerTimes: [String: TimeInterval] = [:]
    
    class ObjectTracker {
        var id: UUID = UUID()
        var trackingCountThreshold:Int = 3
        var lastBounds: CGRect
        var lastColor: UIColor?
        var hitCount: Int = 1
        var lostCount: Int = 0
        var isConfirmed: Bool = false
        var isCounted: Bool = false
        var lastDotProduct: Float?
        var flashCount: Int = 0
        
        var labelConfidences: [String: Float] = [:]
        
        var dominantLabel: String {
            return labelConfidences.max { $0.value < $1.value }?.key ?? ""
        }
        
        var lastLabel: String {
            return dominantLabel
        }
        
        init(box: DetectedBox, color: UIColor?) {
            self.lastBounds = box.boundingBox
            self.lastColor = color
            if box.confidence > 0.01 {
                labelConfidences[box.label] = box.confidence
            }
        }
        
        func update(with box: DetectedBox, color: UIColor?) {
            self.lastBounds = box.boundingBox
            self.lastColor = color
            self.hitCount += 1
            self.lostCount = 0
            
            if self.flashCount > 0 {
                self.flashCount -= 1
            }
            
            let alpha: Float = Constants.labelConfidenceAlpha
            for key in labelConfidences.keys {
                labelConfidences[key]! *= (1.0 - alpha)
            }
            
            if box.confidence > 0.01 {
                labelConfidences[box.label, default: 0.0] += box.confidence * alpha
            }
            
            if hitCount >= trackingCountThreshold {
                isConfirmed = true
            }
        }
    }
    
    var flowImage: CIImage?
    
    private let logDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
    
    private var countStart: Bool = false
    private var countStop: Bool = false
    private var counting: Bool = false
    
    func updateSettings(accuracy: Float, overlap: Float, feedback: Bool, lineMode: Int) {
        syncLock.lock()
        defer { syncLock.unlock() }
        self.detectorThreshold = accuracy
        self.overlapThreshold = overlap
        self.countFeedback = feedback
        self.lineMode = lineMode
    }
    
    func setupModel(model: MLModel) {
        syncLock.lock()
        defer { syncLock.unlock() }
        
        self.debugLog("AIモデルロード開始")
        do {
            self.detectorModel = try VNCoreMLModel(for: model)
            
            let author = model.modelDescription.metadata[.author] as? String ?? ""
            let license = model.modelDescription.metadata[.license] as? String ?? ""
            let desc = model.modelDescription.metadata[.description] as? String ?? ""
            
            if author.lowercased().contains("ultralytics") || license.lowercased().contains("ultralytics") || desc.lowercased().contains("ultralytics") {
                self.isYOLOModel = true
                self.debugLog("Ultralytics YOLOモデルを検出")
            } else {
                self.isYOLOModel = false
                self.debugLog("標準CoreMLモデルを検出")
            }
            
            _objectLabels.removeAll()
            _objectCounter.removeAll()
            _trackedObjects.removeAll()
            self.delegate?.countChanged()
            
            let extractedLabels = model.extractClasses()
            
            if !extractedLabels.isEmpty {
                _objectLabels = extractedLabels
                self.debugLog("ラベルを抽出: \(_objectLabels.count)件")
            } else {
                self.debugLog("メタデータにラベルなし（推論時に番号ラベルを自動生成）")
            }
            
        } catch {
            self.debugLog("モデル初期化エラー: \(error)")
            return
        }
        self.debugLog("AIモデルロード完了")
    }
    
    func analyze(pixelBuffer: CVPixelBuffer, orientation: UIInterfaceOrientation?, isStaticAnalysis: Bool = false){
        
        if !isStaticAnalysis {
            if let newPixelBuffer = self.newPixelBuffer {
                self.oldPixelBuffer = copyPixelBuffer(newPixelBuffer)
            }
        }
        self.newPixelBuffer = pixelBuffer
        self.orientation = orientation
        
        self.detectObject(isStaticAnalysis: isStaticAnalysis)
    }
    
    func copyPixelBuffer(_ src: CVPixelBuffer) -> CVPixelBuffer? {
        CVPixelBufferLockBaseAddress(src, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly) }
        
        let ciImage = CIImage(cvPixelBuffer: src)
        let width = CVPixelBufferGetWidth(src)
        let height = CVPixelBufferGetHeight(src)
        
        var dst: CVPixelBuffer?
        
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, CVPixelBufferGetPixelFormatType(src), attributes, &dst)
        
        guard status == kCVReturnSuccess, let destination = dst else { return nil }
        self.ciContext.render(ciImage, to: destination)
        return destination
    }
    
    func detectObject(isStaticAnalysis: Bool = false){
        if let detectorModel:VNCoreMLModel = self.detectorModel {
            let request = VNCoreMLRequest(model: detectorModel) { [weak self] (request, error) in
                guard let self = self else { return }
                
                var finalBoxes: [DetectedBox] = []
                
                if let visionResults = request.results as? [VNRecognizedObjectObservation] {
                    for obs in visionResults {
                        let label = obs.labels.first?.identifier ?? "Unknown"
                        let conf = obs.labels.first?.confidence ?? obs.confidence
                        finalBoxes.append(DetectedBox(boundingBox: obs.boundingBox, confidence: conf, label: label))
                    }
                }
                else if let featureResults = request.results as? [VNCoreMLFeatureValueObservation] {
                    finalBoxes = self.decodeYOLO26RawOutput(featureResults: featureResults)
                }
                
                self.syncLock.lock()
                defer { self.syncLock.unlock() }
                
                if isStaticAnalysis {
                    self.updateStaticTrackers(with: finalBoxes)
                } else {
                    self.updateTrackers(with: finalBoxes)
                    self.updateObjectCounts()
                }
            }
            
            request.imageCropAndScaleOption = .scaleFill
            
            let handler = VNImageRequestHandler(cvPixelBuffer: newPixelBuffer!, orientation: self.imageOrientation)
            do {
                try handler.perform([request])
            } catch {
                self.debugLog("検出エラー")
                return
            }
        } else {
            self.debugLog("モデル未ロードのため検出スキップ")
            return
        }
    }
    
    private func decodeYOLO26RawOutput(featureResults: [VNCoreMLFeatureValueObservation]) -> [DetectedBox] {
        var boxes: [DetectedBox] = []
        
        guard let multiArray = featureResults.first?.featureValue.multiArrayValue else { return [] }
        let shape = multiArray.shape
        guard shape.count >= 3 else { return [] }
        
        let numBoxes = shape[1].intValue
        let numFeatures = shape[2].intValue
        
        let pointer = multiArray.dataPointer.bindMemory(to: Float32.self, capacity: multiArray.count)
        
        for i in 0..<numBoxes {
            let offset = i * numFeatures
            let confidence = pointer[offset + 4]
            
            if confidence >= self.detectorThreshold {
                let x1 = CGFloat(pointer[offset + 0])
                let y1 = CGFloat(pointer[offset + 1])
                let x2 = CGFloat(pointer[offset + 2])
                let y2 = CGFloat(pointer[offset + 3])
                let classID = Int(pointer[offset + 5])
                
                let isAbsolute = x2 > 1.0 || y2 > 1.0
                let scale: CGFloat = isAbsolute ? 640.0 : 1.0
                
                let normW = (x2 - x1) / scale
                let normH = (y2 - y1) / scale
                let normX = x1 / scale
                let normY = y1 / scale
                
                let visionY = 1.0 - normY - normH
                let boundingBox = CGRect(x: normX, y: visionY, width: normW, height: normH)
                
                let labelString = classID < self.objectLabels.count ? self.objectLabels[classID] : String(format: "%02d", classID)
                
                var currentLabels = self.objectLabels
                if !currentLabels.contains(labelString) {
                    currentLabels.append(labelString)
                    self.objectLabels = currentLabels
                    DispatchQueue.main.async { self.delegate?.countChanged() }
                }
                
                boxes.append(DetectedBox(boundingBox: boundingBox, confidence: confidence, label: labelString))
            }
        }
        return boxes
    }
    
    func updateStaticTrackers(with rawBoxes: [DetectedBox]) {
        self._trackedObjects.removeAll()
        
        var confBoxes: [DetectedBox] = []
        for box in rawBoxes {
            if box.confidence >= detectorThreshold {
                confBoxes.append(box)
            }
        }
        
        let boxes = applyNMS(to: confBoxes, iouThreshold: self.overlapThreshold)
        
        guard let pixelBuffer = self.newPixelBuffer else { return }
        let currentCIImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(self.imageOrientation)
        
        for box in boxes {
            let color = getAverageColor(from: currentCIImage, boundingBox: box.boundingBox)
            let staticTracker = ObjectTracker(box: box, color: color)
            staticTracker.isConfirmed = true
                        
            self._trackedObjects.append(staticTracker)
        }
    }
    
    func updateTrackers(with rawBoxes: [DetectedBox]) {
        let boxes = filterAndApplyNMS(rawBoxes)
        
        self.calculateCameraShift()
        self.updateDebugObject()
        
        guard let pixelBuffer = self.newPixelBuffer else { return }
        let currentCIImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(self.imageOrientation)
        
        for tracker in _trackedObjects {
            tracker.lastBounds = tracker.lastBounds.offsetBy(dx: cameraShift.x, dy: cameraShift.y)
        }
        
        let matchResult = matchObjects(boxes: boxes, currentCIImage: currentCIImage)
        
        manageSurvival(usedTrackerIndices: matchResult.usedTrackers)
        registerNewObjects(obsDataList: matchResult.obsDataList, usedObsIndices: matchResult.usedObs)
    }
    
    private func filterAndApplyNMS(_ rawBoxes: [DetectedBox]) -> [DetectedBox] {
        var confBoxes: [DetectedBox] = []
        for box in rawBoxes {
            if box.confidence >= detectorThreshold {
                confBoxes.append(box)
            }
        }
        return applyNMS(to: confBoxes, iouThreshold: self.overlapThreshold)
    }
    
    private func matchObjects(boxes: [DetectedBox], currentCIImage: CIImage) -> (usedObs: Set<Int>, usedTrackers: Set<Int>, obsDataList: [(box: DetectedBox, color: UIColor?)]) {
        
        let obsDataList = boxes.map { box -> (box: DetectedBox, color: UIColor?) in
            return (box, getAverageColor(from: currentCIImage, boundingBox: box.boundingBox))
        }
        
        struct MatchCandidate {
            let obsIndex: Int; let trackerIndex: Int; let score: Float
        }
        var candidates: [MatchCandidate] = []
        
        for (oIndex, obsData) in obsDataList.enumerated() {
            for (tIndex, tracker) in _trackedObjects.enumerated() {
                let score = calculateSimilarity(box: obsData.box, tracker: tracker, cameraShift: .zero, currentColor: obsData.color)
                if score > Constants.lowestScore {
                    candidates.append(MatchCandidate(obsIndex: oIndex, trackerIndex: tIndex, score: score))
                }
            }
        }
        
        candidates.sort { $0.score > $1.score }
        var usedTrackerIndices = Set<Int>()
        var usedObsIndices = Set<Int>()
        
        for candidate in candidates {
            if !usedObsIndices.contains(candidate.obsIndex) && !usedTrackerIndices.contains(candidate.trackerIndex) {
                let matchedObsData = obsDataList[candidate.obsIndex]
                let tracker = _trackedObjects[candidate.trackerIndex]
                
                tracker.update(with: matchedObsData.box, color: matchedObsData.color)
                
                usedObsIndices.insert(candidate.obsIndex)
                usedTrackerIndices.insert(candidate.trackerIndex)
            }
        }
        return (usedObsIndices, usedTrackerIndices, obsDataList)
    }
    
    private func manageSurvival(usedTrackerIndices: Set<Int>) {
        let shiftSpeed = sqrt(cameraShift.x * cameraShift.x + cameraShift.y * cameraShift.y)
        let dynamicMaxLost: Int = shiftSpeed > 0.05 ? 2 : (shiftSpeed > 0.01 ? 5 : 10)
        
        _trackedObjects = _trackedObjects.enumerated().compactMap { (i, tracker) -> ObjectTracker? in
            if !usedTrackerIndices.contains(i) {
                tracker.lostCount += 1
                if !tracker.isConfirmed && tracker.lostCount > 2 { return nil }
                let b = tracker.lastBounds
                if b.minX < 0.05 || b.maxX > 0.95 || b.minY < 0.05 || b.maxY > 0.95 { return nil }
            }
            if tracker.lostCount > dynamicMaxLost { return nil }
            return tracker
        }
    }
    
    private func registerNewObjects(obsDataList: [(box: DetectedBox, color: UIColor?)], usedObsIndices: Set<Int>) {
        for (oIndex, obsData) in obsDataList.enumerated() {
            if !usedObsIndices.contains(oIndex) {
                _trackedObjects.append(ObjectTracker(box: obsData.box, color: obsData.color))
            }
        }
    }
    
    func updateDebugObject() {
        debugStaticObject = debugStaticObject.offsetBy(dx: cameraShift.x, dy: cameraShift.y)
    }
    
    func applyNMS(to boxes: [DetectedBox], iouThreshold: Float) -> [DetectedBox] {
        let sortedBoxes = boxes.sorted { $0.confidence > $1.confidence }
        var keptBoxes: [DetectedBox] = []
        
        for box in sortedBoxes {
            let isOverlapped = keptBoxes.contains { kept in
                let intersection = box.boundingBox.intersection(kept.boundingBox)
                let union = box.boundingBox.union(kept.boundingBox)
                
                if intersection.isNull { return false }
                
                let intersectionArea = intersection.width * intersection.height
                let unionArea = union.width * union.height
                let iou = Float(intersectionArea / unionArea)
                
                return iou > iouThreshold
            }
            
            if !isOverlapped {
                keptBoxes.append(box)
            }
        }
        return keptBoxes
    }
    
    func calculateSimilarity(box: DetectedBox, tracker: ObjectTracker, cameraShift: CGPoint, currentColor: UIColor?) -> Float {
        let predictedCenter = CGPoint(
            x: tracker.lastBounds.midX + self.cameraShift.x,
            y: tracker.lastBounds.midY + self.cameraShift.y
        )
        let distance = hypot(box.boundingBox.midX - predictedCenter.x,
                             box.boundingBox.midY - predictedCenter.y)
        
        if distance > CGFloat(Constants.maxMatchingDistance) {
            return 0.0
        }
        
        let positionScore = max(0, 1.0 - (Float(distance) / Constants.maxMatchingDistance))
        
        var colorScore: Float = 0.5
        if let current = currentColor, let last = tracker.lastColor {
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0
            current.getRed(&r1, green: &g1, blue: &b1, alpha: nil)
            last.getRed(&r2, green: &g2, blue: &b2, alpha: nil)
            
            let diff = sqrt(pow(r1 - r2, 2) + pow(g1 - g2, 2) + pow(b1 - b2, 2))
            colorScore = max(0, 1.0 - Float(diff))
        }
        
        let newArea = box.boundingBox.width * box.boundingBox.height
        let oldArea = tracker.lastBounds.width * tracker.lastBounds.height
        let areaRatio = min(newArea, oldArea) / max(newArea, oldArea)
        let sizeScore = Float(areaRatio)
        
        var dotProduct: Float = 0.0
        var normObs: Float = 0.0
        var normTracker: Float = 0.0
        
        if box.confidence > 0.01 {
            let obsVal = box.confidence
            let trackerVal = tracker.labelConfidences[box.label] ?? 0.0
            
            dotProduct += obsVal * trackerVal
            normObs += obsVal * obsVal
        }
        
        for val in tracker.labelConfidences.values {
            normTracker += val * val
        }
        
        var labelScore: Float = 0.0
        if normObs > 0 && normTracker > 0 {
            labelScore = dotProduct / (sqrt(normObs) * sqrt(normTracker))
        }
        
        let finalScore = (positionScore * Constants.positionScoreWeight) + (colorScore * Constants.colorScoreWeight) + (sizeScore * Constants.sizeScoreWeight) + (labelScore * Constants.labelScoreWeight)
        
        return finalScore
    }
    
    func startCount(){
        syncLock.lock()
        defer { syncLock.unlock() }
        self.countStart = true
        self.activeVector = .zero
    }
    
    func resumeCount(){
        syncLock.lock()
        defer { syncLock.unlock() }
        self.counting = true
    }
    
    func stopCount(){
        syncLock.lock()
        defer { syncLock.unlock() }
        self.countStop = true
    }

    /// フレームカウントを行わずに累積カウントを即時停止（一時停止）する
    func pauseCount() {
        syncLock.lock()
        defer { syncLock.unlock() }
        self.countStart = false
        self.countStop = false
        self.counting = false
    }

    /// 動画カウントが末尾まで完了した時に、現在画面内の未カウント分を確定して累積カウントを終了する
    func finalizeCountImmediately() {
        syncLock.lock()
        defer { syncLock.unlock() }
        let wasActive = self.counting || self.countStart || self.countStop
        self.countStart = false
        self.countStop = false
        self.counting = false
        if wasActive {
            self.countFramingObjects(isConfirmed: true)
        }
    }

    /// 累積状態を解除し、ライブカウントモード用にカウント履歴と前回値をリセットする
    func resetToLiveCount() {
        syncLock.lock()
        defer { syncLock.unlock() }
        self.countStart = false
        self.countStop = false
        self.counting = false
        self._objectCounter.removeAll()
        self.lastLiveCounts.removeAll()
        self.lastLiveBuzzerTimes.removeAll()
        for tracker in _trackedObjects {
            tracker.isCounted = false
            tracker.flashCount = 0
        }
        self.delegate?.countChanged()
    }

    /// 前回セッションで保存したカウント結果を復元する
    func restoreSavedCounts(objectCounter: [String: Int], objectLabels: [String]) {
        syncLock.lock()
        defer { syncLock.unlock() }
        self.countStart = false
        self.countStop = false
        self.counting = false
        self._objectCounter = objectCounter
        self.lastLiveCounts = objectCounter
        self.lastLiveBuzzerTimes.removeAll()
        if self._objectLabels.isEmpty && !objectLabels.isEmpty {
            self._objectLabels = objectLabels
        }
        self.delegate?.countChanged()
    }

    /// ライブカウント用：現在フレームで検出中（lostCount == 0）のオブジェクト数で _objectCounter を更新する。
    /// triggerBuzzer == true のとき、カウント数が増加したラベルに設定されたブザー音を鳴らす（警告音優先・クールダウン付き）。
    func syncLiveCountsFromCurrentFrame(triggerBuzzer: Bool) {
        syncLock.lock()
        var newCounts: [String: Int] = [:]
        for tracker in _trackedObjects {
            if tracker.lostCount == 0 {
                newCounts[tracker.lastLabel, default: 0] += 1
                tracker.isCounted = true
            } else {
                tracker.isCounted = false
            }
        }
        
        var increasedLabels: [String] = []
        for (label, count) in newCounts {
            let prev = lastLiveCounts[label] ?? 0
            if count > prev {
                increasedLabels.append(label)
            }
        }
        
        self._objectCounter = newCounts
        self.lastLiveCounts = newCounts
        let shouldHaptic = self.countFeedback
        syncLock.unlock()
        
        if triggerBuzzer && !increasedLabels.isEmpty {
            let now = CACurrentMediaTime()
            var warningLabel: String?
            var correctLabel: String?
            
            for label in increasedLabels {
                let state = buzzerState(for: label)
                guard state == 1 || state == 2 else { continue }
                syncLock.lock()
                let lastTime = lastLiveBuzzerTimes[label] ?? 0
                syncLock.unlock()
                guard now - lastTime >= Constants.liveBuzzerCooldown else { continue }
                
                if state == 2 {
                    warningLabel = label
                    break
                } else if state == 1 && correctLabel == nil {
                    correctLabel = label
                }
            }
            
            if let target = warningLabel {
                syncLock.lock()
                lastLiveBuzzerTimes[target] = now
                syncLock.unlock()
                SoundManager.shared.playSound(name: Constants.incorrectSoundName)
                if shouldHaptic {
                    DispatchQueue.main.async {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
            } else if let target = correctLabel {
                syncLock.lock()
                lastLiveBuzzerTimes[target] = now
                syncLock.unlock()
                SoundManager.shared.playSound(name: Constants.correctSoundName)
                if shouldHaptic {
                    DispatchQueue.main.async {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
            }
        }
        
        self.delegate?.countChanged()
    }

    /// 現在フレーム内に「警告音（赤・ピンクスピーカー: state == 2）」設定のラベルが存在するか判定
    func hasWarningObjectInCurrentFrame() -> Bool {
        syncLock.lock()
        let activeLabels = Set(_trackedObjects.filter { $0.lostCount == 0 }.map { $0.lastLabel })
        syncLock.unlock()
        
        for label in activeLabels {
            if buzzerState(for: label) == 2 {
                return true
            }
        }
        return false
    }

    private func buzzerState(for label: String) -> Int {
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let safeLabel = label.replacingOccurrences(of: "/", with: "_")
        let buzzerKey = "BuzzerState_\(currentModelID)_\(safeLabel)"
        return UserDefaults.standard.integer(forKey: buzzerKey)
    }
    
    func resetCount(){
        syncLock.lock()
        defer { syncLock.unlock() }
        self._objectCounter.removeAll()
        self._trackedObjects.removeAll()
        self.delegate?.countChanged()
    }
    
    // 追跡対象を維持したままカウント状態のみリセット
    func clearCountDataOnly() {
        syncLock.lock()
        defer { syncLock.unlock() }
        
        // 1. カウント値をゼロに初期化
        self._objectCounter.removeAll()
        
        // 2. 追跡対象のカウント済みフラグのみクリア
        for tracker in _trackedObjects {
            tracker.isCounted = false
            tracker.flashCount = 0
        }
        
        self.delegate?.countChanged()
    }
    
    func updateObjectCounts() {
        if(self.countStart){
            self.countStart = false
            self.countFramingObjects(isConfirmed: false) // 開始時はすべてカウント対象
            self.counting = true
        }else if(self.countStop){
            self.countStop = false
            self.counting = false
            self.countFramingObjects(isConfirmed: true) // 終了時は誤検出ガードを適用
        }
        self.countMovingObjects()
    }
    
    // 終了時（isConfirmed == true）は短時間のノイズ検出を除外
    func countFramingObjects(isConfirmed: Bool = false) {
        var countnum = 0
        for object in _trackedObjects {
            if object.isCounted { continue }
            
            // 終了時に検出回数3回未満のノイズは除外
            if isConfirmed && !object.isConfirmed { continue }
            
            _objectCounter[object.lastLabel, default: 0] += 1
            object.isCounted = true
            object.flashCount = Constants.countingFlashCount
            countnum += 1
            
            feedback(for: object.lastLabel)
            
            self.delegate?.countChanged()
        }
    }
    
    func countMovingObjects() {
        // --- 1. ベクトルの計算（自動 or 手動） ---
        var currentActiveVector: CGPoint = .zero
        var lineCenter: CGPoint = CGPoint(x: 0.5, y: 0.5)
        
        if self.lineMode == 0 {
            // 【モード0：自動（オプティカルフロー）】
            self.shiftHistory.append(self.cameraShift)
            if self.shiftHistory.count > shiftHistoryNum { self.shiftHistory.removeFirst() }
            
            let sumVector = shiftHistory.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            let distance = sqrt(sumVector.x * sumVector.x + sumVector.y * sumVector.y)
            
            if distance > Constants.movingThreshold || self.activeVector == .zero {
                self.activeVector = sumVector
                movedEnough = true
            } else {
                movedEnough = false
                return
            }
            currentActiveVector = self.activeVector
            lineCenter = CGPoint(x: 0.5, y: 0.5) // 自動の場合は常に画面中央
            
        } else {
            // 【モード1：手動（マニュアルライン）】
            movedEnough = true
            
            let dx = manualP2.x - manualP1.x
            let dy = manualP2.y - manualP1.y
            let length = hypot(dx, dy)
            
            if length > 0 {
                // カウントラインに対する法線ベクトル（-dy, dx）を計算
                currentActiveVector = CGPoint(x: -dy / length, y: dx / length)
            }
            lineCenter = CGPoint(x: (manualP1.x + manualP2.x) / 2.0, y: (manualP1.y + manualP2.y) / 2.0)
        }
        
        // --- 2. カウント判定処理 ---
        if counting {
            for object in _trackedObjects {
                if !object.isConfirmed { continue }
                
                // ライン中心を基準に対象の相対位置を判定
                let relX = object.lastBounds.midX - lineCenter.x
                let relY = object.lastBounds.midY - lineCenter.y
                
                let dotProduct = Float((relX * currentActiveVector.x) + (relY * currentActiveVector.y))
                if object.isCounted {
                    object.lastDotProduct = dotProduct
                    continue
                }
                
                if let lastDot = object.lastDotProduct {
                    // 内積が負から0以上に反転したタイミングでライン通過と判定
                    if lastDot < 0 && dotProduct >= 0 {
                        _objectCounter[object.lastLabel, default: 0] += 1
                        object.isCounted = true
                        object.flashCount = Constants.countingFlashCount
                        
                        feedback(for: object.lastLabel)
                        self.delegate?.countChanged()
                    }
                }
                object.lastDotProduct = dotProduct
            }
        }
    }
    
    func advanceFlashTimer() -> Bool {
        syncLock.lock()
        defer { syncLock.unlock() }
        var needsRedraw = false
        
        for tracker in _trackedObjects {
            if tracker.flashCount > 0 {
                tracker.flashCount -= 1
                needsRedraw = true
            }
        }
        return needsRedraw
    }
    
    // ラベル固有のブザー音を再生（再生した場合はtrue）
    @discardableResult
    private func playLabelSound(for label: String) -> Bool {
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let safeLabel = label.replacingOccurrences(of: "/", with: "_")
        let buzzerKey = "BuzzerState_\(currentModelID)_\(safeLabel)"
        let buzzerState = UserDefaults.standard.integer(forKey: buzzerKey)
        
        if buzzerState == 1 {
            SoundManager.shared.playSound(name: Constants.correctSoundName)
            return true
        } else if buzzerState == 2 {
            SoundManager.shared.playSound(name: Constants.incorrectSoundName)
            return true
        }
        return false
    }
    
    // カウント時の触覚・音声フィードバックを実行
    private func feedback(for label: String) {
        // 1. 触覚フィードバック（設定がONの時のみ）
        if countFeedback {
            let generator = UISelectionFeedbackGenerator()
            generator.selectionChanged()
        }
        
        // 2. ラベル固有のブザー音を再生
        let playedCustomSound = self.playLabelSound(for: label)
        
        // 3. カスタム音なし＆フィードバックON時のみ標準システム音(1057)を再生
        if !playedCustomSound && countFeedback {
            AudioServicesPlaySystemSound(1057)
        }
    }
    
    func calculateCameraShift() {
        self.getOpticalFlowImage()
        guard let flow = self.flowImage else { return }
        
        let trimBounds = flow.extent.insetBy(dx: flow.extent.width * 0.2, dy: flow.extent.height * 0.2)
        
        if let rawVector = getAverageVector(area: trimBounds) {
            let flowWidth = flow.extent.width
            let flowHeight = flow.extent.height
            
            let vx = rawVector.x / flowWidth
            let vy = rawVector.y / flowHeight
            
            var uiX: CGFloat = 0
            var uiY: CGFloat = 0
            
            switch self.imageOrientation {
            case .up:
                uiX = vx
                uiY = -vy
            case .right:
                uiX = -vy
                uiY = vx
            case .down:
                uiX = -vx
                uiY = vy
            case .left:
                uiX = vy
                uiY = -vx
            default:
                uiX = vx
                uiY = -vy
            }
            
            let sensitivity: CGFloat = 5.0
            self.cameraShift = CGPoint(x: uiX * sensitivity, y: uiY * sensitivity)
        }
    }
    
    func getOpticalFlowImage() {
        guard let old = self.oldPixelBuffer, let current = self.newPixelBuffer else { return }
        do {
            let request = VNGenerateOpticalFlowRequest(targetedCVPixelBuffer: current, options: [:])
            
            let handler = VNImageRequestHandler(cvPixelBuffer: old, options: [:])
            try handler.perform([request])
            
            guard let pixelBufferObservation = request.results?.first as? VNPixelBufferObservation else { return }
            self.flowImage = CIImage(cvPixelBuffer: pixelBufferObservation.pixelBuffer)
        } catch {
            self.debugLog("オプティカルフローエラー: \(error)")
            return
        }
    }
    
    func getAverageVector(area box: CGRect) -> CIVector? {
        guard let flowImage = self.flowImage else { return nil }
        guard let filter = CIFilter(name: "CIAreaAverage") else { return nil }
        filter.setValue(flowImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: box), forKey: kCIInputExtentKey)
        guard let averageImage = filter.outputImage else { return nil }
        
        var rg = [Float](repeating: 0, count: 2)
        
        self.ciContext.render(
            averageImage,
            toBitmap: &rg,
            rowBytes: 2 * MemoryLayout<Float>.size,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGf,
            colorSpace: nil
        )
        
        if !(rg[0].isInfinite || rg[0].isNaN) && !(rg[1].isInfinite || rg[1].isNaN) {
            return CIVector(x: CGFloat(rg[0]), y: CGFloat(rg[1]))
        } else {
            return CIVector(x: 0.0, y: 0.0)
        }
    }
    
    func getAverageColor(from ciImage: CIImage, boundingBox: CGRect) -> UIColor? {
        let imageSize = ciImage.extent.size
        
        let insetWidth = boundingBox.width * Constants.colorCropInsetRatio
        let insetHeight = boundingBox.height * Constants.colorCropInsetRatio
        let searchRect = CGRect(
            x: (boundingBox.origin.x + insetWidth) * imageSize.width,
            y: (boundingBox.origin.y + insetHeight) * imageSize.height,
            width: (boundingBox.width - (insetWidth * 2)) * imageSize.width,
            height: (boundingBox.height - (insetHeight * 2)) * imageSize.height
        )
        
        guard let filter = CIFilter(name: "CIAreaAverage") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: searchRect), forKey: kCIInputExtentKey)
        
        guard let outputImage = filter.outputImage else { return nil }
        
        var bitmap = [UInt8](repeating: 0, count: 4)
        
        self.ciContext.render(outputImage,
                              toBitmap: &bitmap,
                              rowBytes: 4,
                              bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                              format: .RGBA8,
                              colorSpace: nil)
        
        return UIColor(
            red: CGFloat(bitmap[0]) / 255.0,
            green: CGFloat(bitmap[1]) / 255.0,
            blue: CGFloat(bitmap[2]) / 255.0,
            alpha: CGFloat(bitmap[3]) / 255.0
        )
    }
}
