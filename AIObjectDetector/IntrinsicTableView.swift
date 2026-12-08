//
//  IntrinsicTableView.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

class IntrinsicTableView: UITableView {

    // contentSize変化時にintrinsicContentSizeを再計算
    override var contentSize: CGSize {
        didSet {
            self.invalidateIntrinsicContentSize()
        }
    }

    // レイアウト変化時にサイズを再通知
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != intrinsicContentSize {
            self.invalidateIntrinsicContentSize()
        }
    }

    // コンテンツ全体の高さをintrinsicContentSizeとして返す
    override var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: contentSize.height)
    }
    
}
