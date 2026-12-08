//
//  ResultsTableViewCell.swift
//  AIObjectDetector
//
//  Copyright (c) 2026 Southern Industrial Research Center of Shiga Prefecture
//

import UIKit

class ResultsTableViewCell: UITableViewCell {

    @IBOutlet weak var iconImageView: UIImageView!
    @IBOutlet weak var objectLabel: UILabel!
    @IBOutlet weak var countLabel: UILabel!
    
    override func awakeFromNib() {
        super.awakeFromNib()
        // Initialization code
    }
    
    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        
        // Configure the view for the selected state
    }
    
    func setImage(image: UIImage){
        iconImageView.image = image
    }
    
    func removeImage(){
        iconImageView.image = nil
    }
    
    func setLabelString(labelString: String){
        objectLabel.text = labelString
    }
    
    func setObjectCount(count: Int){
        countLabel.text = String(count)
    }

}
