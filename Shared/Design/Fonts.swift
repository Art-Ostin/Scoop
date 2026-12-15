//
//  Fonts.swift
//  Scoop
//
//  Created by Art Ostin on 14/06/2026.
//

import SwiftUI

extension Font {
    
    enum bodyFontWeight: String {
        case regular = "ModernEra-Regular"
        case medium = "ModernEra-Medium"
        case bold = "ModernEra-Bold"
        case italic = "ModernEra-MediumItalic"
        case regularItalic = "Figtree-Italic" //Figtree, not ModernEra — a true 400 italic where .italic is Medium
        case mediumItalic = "Figtree-MediumItalic" //Figtree's own 500, so a Figtree run can change weight without changing family
    }
    
    enum titleFontWeight: String {
        case bold = "SFProRounded-Bold"
        case semibold = "SFProRounded-Semibold"
        case medium = "SFProRounded-Medium"
    }
    
    //Keep duplicate of body and title. Allows complete freedom when filling out
    static func body(_ size: CGFloat = 16, _ weight: bodyFontWeight = .medium) -> Font {
        .custom(weight.rawValue, size: size)
    }
    
    static func body(_ weight: bodyFontWeight) -> Font {
        .body(16, weight)
    }
    
    static func title(_ size: CGFloat = 32, _ weight: titleFontWeight = .bold) -> Font {
        .custom(weight.rawValue, size: size)
    }
    
    static func title(_ weight: titleFontWeight) -> Font {
        .title(32, weight)
    }

    // SF Symbols size off the system font's point size + weight; a custom text
    // token (ModernEra/SFProRounded) would mis-render them, so symbol sizing keeps
    // its system font here — the one sanctioned home for it, never called in features.
    static func icon(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight)
    }

    // SF numerals that must match a UIKit system control (the .wheel picker draws its own rows in SF);
    // ModernEra beside them would read as two instruments. The day grid and the wheel share this,
    // and so do DigitKeyboard's keys: they stand in for the system number pad, whose figures are SF.
    static func numeral(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    // ModernEra for TYPED text: a note field that must set its own size — to shrink into a line limit — sets
    // it through this, beside its `UIFont.field` twin that measures the shrink. Fixed-size: the call site
    // scales by its own @ScaledMetric, and `.custom(_:size:)` would follow Dynamic Type a second time.
    static func field(_ size: CGFloat = 17) -> Font {
        .custom(bodyFontWeight.regular.rawValue, fixedSize: size)
    }
}

//How far a shrink-to-fit line may scale down before truncating instead. One constant, so
//oneLineLimitAndShrink's default and the manual uniform shrink in ExpiredEventCard can't drift apart.
enum TextShrink {
    static let floor: CGFloat = 0.7
}

extension UIFont {
    //Needed to measure text height in message bubble etc
    static func body(_ size: CGFloat = 16, _ weight: Font.bodyFontWeight = .medium) -> UIFont {
        UIFont(name: weight.rawValue, size: size) ?? .systemFont(ofSize: size)
    }

    //Needed for changing navigation title
    static func title(_ size: CGFloat = 32, _ weight: Font.titleFontWeight = .bold) -> UIFont {
        UIFont(name: weight.rawValue, size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }

    //The measuring twin of `Font.field`: a shrink-to-fit field lays its note out in this to pick the size
    static func field(_ size: CGFloat = 17) -> UIFont {
        .body(size, .regular)
    }

    //The measuring twin of `Font.numeral`: DigitKeyboard reads its figures' height off this to centre their ink
    static func numeral(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        .systemFont(ofSize: size, weight: weight)
    }
}
