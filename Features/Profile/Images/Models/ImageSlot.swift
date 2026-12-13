//
//  ImageSlot.swift
//  Scoop
//
//  Created by Art Ostin on 18/01/2026.
//

import SwiftUI


struct ImageSlot: Identifiable, Equatable {
    let index: Int
    var image: UIImage
    var source: PhotoSource //The uncropped photo and its crop
    var id: Int { index }

    init(index: Int, image: UIImage, source: PhotoSource? = nil) {
        self.index = index
        self.image = image
        self.source = source ?? PhotoSource(original: image)
    }
}

struct PhotoSource: Equatable {
    var original: UIImage
    var crop: CGRect? = nil //In 0...1 of `original`
}

