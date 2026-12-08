//
//  ResultsViewController.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

class ResultsViewController: UIViewController {
    
    @IBOutlet weak var mainStackView: UIStackView!
    @IBOutlet weak var resultsStackView: UIStackView!
    @IBOutlet weak var leftTableView: UITableView!
    @IBOutlet weak var rightTableView: UITableView!
    @IBOutlet weak var totalTableView: UITableView!
    
    var objectLabels: [String] = []
    private var currentObjectCounter: [String: Int] = [:]
    var totalValue: [String: Int] = [:]
    private var showTotal : Bool = true
    private var portrait : Bool = true
    private var previousLabelCount: Int = -1
    
    // 高さ変更通知コールバック
    var onHeightCalculated: ((CGFloat) -> Void)?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // XIBファイルを読み込む
        let nib = UINib(nibName: "ResultsTableViewCell", bundle: nil)
        // TableViewの設定
        [leftTableView, rightTableView, totalTableView].forEach { tv in
            tv?.register(nib, forCellReuseIdentifier: "ResultsTableViewCell")
            tv?.dataSource = self
            tv?.delegate = self
            tv?.isScrollEnabled = true           // 常にスクロールを許可
            tv?.alwaysBounceVertical = false     // 中身が少ない時は跳ねないようにする
            tv?.showsVerticalScrollIndicator = false // インジケーターが邪魔なら隠す
        }
    }
    
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        
        self.checkAspectRatio()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

    }
    
    func checkAspectRatio() {
        let width = self.view.bounds.width
        let height = self.view.bounds.height
        let isNowPortrait = width < height
        
        if self.portrait != isNowPortrait {
            self.portrait = isNowPortrait
            setupResultsView()
            
            // 1. まずはデータをリロードして行数を確定させる
            [leftTableView, rightTableView, totalTableView].forEach { $0?.reloadData() }
            
            // 横画面（2列表示）への切替時にスクロール位置を同期
            if !self.portrait {
                // reloadData直後のレイアウト確定を待って位置を反映
                DispatchQueue.main.async {
                    self.rightTableView.contentOffset = self.leftTableView.contentOffset
                }
            }
            
            DispatchQueue.main.async {
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            }
        }
    }
    
    func setShowTotal(_ showTotal: Bool) {
        self.showTotal = showTotal
        setupResultsView()
    }

    func setupResultsView() {
        totalTableView.isHidden = !self.showTotal
        rightTableView.isHidden = self.portrait || self.objectLabels.count <= 1
    }
    
    func updateResultsView(objectCounter: [String: Int]) {
        self.currentObjectCounter = objectCounter
        _ = self.view
        
        // 1. ラベル数が変化した場合のみテーブル全体を再構築
        if previousLabelCount != objectLabels.count {
            [leftTableView, rightTableView, totalTableView].forEach { $0?.reloadData() }
            previousLabelCount = objectLabels.count
            
            // 行数変更時のみレイアウトを再計算
            DispatchQueue.main.async {
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            }
        } else {
            // 2. ラベル数に変化がなければ表示中セルの数値のみ更新
            updateVisibleCells(in: leftTableView)
            updateVisibleCells(in: rightTableView)
            updateVisibleCells(in: totalTableView)
        }
        self.rightTableView.isHidden = self.portrait || self.objectLabels.count <= 1
        
        // メインスレッドで高さを再計算
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // 1. TableViewのcontentSizeを確定
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
            
            // StackViewの自動レイアウト計算から必要高さを算出
            let targetSize = self.mainStackView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            let finalHeight = targetSize.height
            self.onHeightCalculated?(finalHeight)
        }
    }
    
    // 表示中セルのカウント値のみ更新
    private func updateVisibleCells(in tableView: UITableView?) {
        guard let tableView = tableView else { return }
        
        for cell in tableView.visibleCells {
            guard let resultCell = cell as? ResultsTableViewCell,
                  let indexPath = tableView.indexPath(for: cell) else { continue }
            
            let count: Int
            if tableView == self.totalTableView {
                count = totalValue.values.first ?? 0
            } else {
                // tableView(_:cellForRowAt:) と同じインデックスオフセット計算
                var indexNum = indexPath.row
                if !self.portrait && tableView == self.rightTableView {
                    indexNum = indexPath.row + (self.objectLabels.count + 1) / 2
                }
                
                if indexNum < objectLabels.count {
                    let theLabel = objectLabels[indexNum]
                    count = currentObjectCounter[theLabel, default: 0]
                } else {
                    count = 0
                }
            }
            
            // カウント値ラベルのみ更新
            resultCell.setObjectCount(count: count)
        }
    }
}
    
extension ResultsViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if tableView == self.totalTableView {
            return 1
        } else if tableView == self.leftTableView {
            // 縦画面なら「全部」、横画面なら「半分」
            return self.portrait ? self.objectLabels.count : (self.objectLabels.count + 1) / 2
        } else if tableView == self.rightTableView {
            // 縦画面なら「0」、横画面なら「左テーブルと全く同じ数（ダミーセル込み）」
            return self.portrait ? 0 : (self.objectLabels.count + 1) / 2
        }
        return 0
    }
    

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "ResultsTableViewCell", for: indexPath) as? ResultsTableViewCell else {
            return UITableViewCell()
        }
        
        var indexNum = indexPath.row
        if !self.portrait && tableView == self.rightTableView {
            indexNum = indexPath.row + (self.objectLabels.count + 1) / 2
        }
        
        var theLabel = ""
        if tableView == self.totalTableView {
            theLabel = totalValue.keys.first ?? Constants.totalLabelString
            cell.isHidden = false // 念のため再表示
        } else {
            // 右列の末尾ダミーセル（データ奇数時）を非表示化
            if indexNum >= objectLabels.count {
                cell.isHidden = true
                return cell
            }
            
            // セル再利用時のため表示状態に戻す
            cell.isHidden = false
            theLabel = objectLabels[indexNum]
        }
        
        let displayLabel = (tableView == self.totalTableView) ? Constants.localizedTotalLabel : theLabel
        cell.setLabelString(labelString: displayLabel)
        
        let currentModelID = UserDefaults.standard.string(forKey: Constants.selectedModelKey) ?? ModelManager.shared.safeDefaultModelID
        let iconImage = IconProvider.getIcon(for: theLabel, modelID: currentModelID)
        cell.setImage(image: iconImage)
        
        let count: Int
        if tableView == self.totalTableView {
            count = totalValue.values.first ?? 0
        } else {
            count = currentObjectCounter[theLabel, default: 0]
        }
        cell.setObjectCount(count: count)
        
        return cell
    }
}

extension ResultsViewController: UITableViewDelegate {
    
    // 左右テーブルのスクロール位置を同期
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !self.portrait else { return }
        
        // ユーザー操作中（isTracking / isDecelerating）のテーブルを基準に同期
        if scrollView == leftTableView && (leftTableView.isTracking || leftTableView.isDecelerating) {
            rightTableView.contentOffset = leftTableView.contentOffset
        }
        else if scrollView == rightTableView && (rightTableView.isTracking || rightTableView.isDecelerating) {
            leftTableView.contentOffset = rightTableView.contentOffset
        }
    }
}
