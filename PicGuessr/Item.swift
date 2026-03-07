//
//  Item.swift
//  PicGuessr
//
//  Created by Arya Vaidya on 3/7/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
