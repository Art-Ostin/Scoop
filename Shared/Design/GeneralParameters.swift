//
//  GeneralParameters.swift
//  Scoop
//
//  Created by Art Ostin on 02/07/2026.
//

//All cornerRadius, spacing, shadows, aspectRatios (and later when added animations) standardised here
import SwiftUI

// MARK: Corner Radius

enum CornerRadius {
    // Standardised scale
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24

    //Specific uses
    static let smallImage = sm
    static let image = lg
    static let alert: CGFloat = 36
    static let customMenu: CGFloat = 31 //Pixel-measured vs the native menu platter (corner sweep 47.3pt / 1.528)
    static let customMenuRowHighlight: CGFloat = 14

    //To construct concentric corners
    static func concentric(in parent: CGFloat, inset: CGFloat) -> CGFloat {
        if parent - inset > 0 {
            return parent - inset
        } else {
            return 0
        }
    }

    //Every corner alike — the even starting point a cell varies one corner from
    static func uniform(_ radius: CGFloat) -> RectangleCornerRadii {
        RectangleCornerRadii(topLeading: radius, bottomLeading: radius,
                             bottomTrailing: radius, topTrailing: radius)
    }
}

// MARK: Shadow
enum Elevation {
    case card, tile, image, button, softFloating, floating
    case zoomCard //A measured stand-in, not a rung of the ramp: the zoom library's resting card shadow

    //liquid glass shadow for fallback components & onPress shadowreduce
    static let glass: Elevation = .card
    static let pressedStrength: Double = 0.4

    struct Layer {
        let opacity: Double
        let radius: CGFloat
        let y: CGFloat

        var halved: Layer { Layer(opacity: opacity / 2, radius: radius, y: y) }
    }
    
    //Two layered shadows -> modern method
    var layers: (contact: Layer, ambient: Layer) {
        switch self {
        case .card:         (Layer(opacity: 0.03, radius: 8,  y: 3), Layer(opacity: 0.01, radius: 24, y: 9))
        //ZoomStyle.cardShadows — drawn under every `.zoomTransition` card — with each of its
        //doubled pairs collapsed into one layer (1 − (1 − α)²), so the event zoom's cover lifts
        //off wearing the card's own pixels. The library also insets the flanks 8pt; this cannot.
        case .zoomCard:     (Layer(opacity: 0.0975, radius: 4, y: 3), Layer(opacity: 0.1536, radius: 16, y: 10))
        case .tile:         (Layer(opacity: 0.08, radius: 1.5, y: 1), Layer(opacity: 0.12, radius: 6,  y: 4))
        case .image:        (Layer(opacity: 0.1, radius: 3,  y: 3), Layer(opacity: 0.12, radius: 12, y: 8))
        case .button:       (Layer(opacity: 0.12, radius: 4,  y: 2), Layer(opacity: 0.08, radius: 16, y: 8))
        case .softFloating: (Elevation.floating.layers.contact.halved, Elevation.floating.layers.ambient.halved)
        case .floating:     (Layer(opacity: 0.06, radius: 10, y: 2), Layer(opacity: 0.14, radius: 24, y: 14))
        }
    }
}

extension View {
    func imageShadow(hide: Bool) -> some View {
        self
            .shadow(color: .black.opacity(hide ? 0 : 0.25), radius: 2, x: 0, y: 0)
            .shadow(color: .black.opacity(hide ? 0 : 0.15), radius: 10, x: 0, y: 0)
    }
    
    //`strength` fades the whole spec in and out (0 = none, 1 = full) — the pending flight's
    //landing shadow rides it home so the lens' shadow never steps in at the commit
    func lightShadow(strength: CGFloat = 1) -> some View {
        self
            .shadow(color: .black.opacity(0.15 * strength), radius: 2, x: 0, y: 1)
            .shadow(color: .black.opacity(0.1 * strength), radius: 10, x: 0, y: 0)
    }
}




// MARK: Spacing
enum Spacing {
    // Standardised scale — 4pt grid up to 16, then a 12pt rhythm (×1.5 steps)
    static let xxs: CGFloat = 4   //tightest pair: a glyph and its caption/count
    static let xs: CGFloat  = 8   //icon ↔ label, chip content
    static let sm: CGFloat  = 12  //related rows/controls inside one block
    static let md: CGFloat  = 16  //default gap between blocks; standard inner padding
    static let lg: CGFloat  = 24  //component ↔ component
    static let xl: CGFloat  = 36  //section ↔ section within a screen //36 - 8
    static let xxl: CGFloat = 48  //major section break
    static let xxxl: CGFloat = 72 //hero break: between full-screen-scale blocks

    //Specific uses
    static let hairline: CGFloat = 2   //optical nudge between touching glyphs
    static let labelGap: CGFloat = 6   //a label and the value it names. ModernEra carries no leading, so
                                       //the number here is the white you see: xs already reads as a line of air
    static let titlePadding = xl        //Bettween navigation title and start of content
    static let gutter = md             //full-bleed surface (card, notification) ↔ screen edge
    static let margin = lg             //text/content column ↔ screen edge
    static let titleGap = xxxl         //screen title → its first content block
    static let clearance: CGFloat = 96 //content ↔ the screen edge or floating chrome it must clear
}

// MARK:  Aspect Ratio
enum AspectRatio {
    case square, card, `default`, inviteCard, invitedImage, confirmInviteImage, eventLocationMap, pendingEvent

    var ratio: CGFloat {
        switch self {
        case .square:             1 / 1
        case .card:               1 / 1.05
        case .default:            1 / 1.12
        case .inviteCard:         1 / 1.5
        case .invitedImage:       1 / 0.95
        case .confirmInviteImage: 1 / 0.8
        case .eventLocationMap:   1 / 1.02
        case .pendingEvent:       1 / 0.8
        }
    }
}

extension Animation {

    /// Discrete state flips — selection fills, chips, validity, checkmarks, small on/off toggles. Crisp, faintly sprung.
    static let toggle = Animation.snappy(duration: 0.2)

    /// Content swaps & crossfades — opacity, `.blurReplace`, `.id` content, text/number swaps. Even, never bounces.
    static let transition = Animation.smooth(duration: 0.25)

    /// A `.transition` taken slowly, when the replacement itself is the event — a draft's values
    /// reverting to their placeholders. Long enough that the blur reads as a dissolve, not a swap.
    static let dissolve = Animation.smooth(duration: 0.6)

    /// Disclosure & grow-in-place — info rows, height reveals, content reflow inside a container.
    static let expand = Animation.snappy(duration: 0.3)

    /// An `.expand` taken slowly, for a reveal tall enough that the standard step reads as a snap —
    /// a section unfolding a whole list of cards, not a row showing one more line.
    static let unfold = Animation.snappy(duration: 0.5)

    /// Overlays, sheets, menus and cards appearing. Gentle settle on arrival.
    static let present = Animation.spring(duration: 0.42, bounce: 0.12)

    /// …and their dismissal. Quicker than `.present`, flat, never bounces — gets out of the way.
    static let dismiss = Animation.smooth(duration: 0.22)

    /// Chrome springing out of the control that owns it — the Invites chips fanning out of their toggle. The one role
    /// that overshoots on purpose: the farthest chip runs a few points past its slot (~2.8% of its travel) and settles.
    /// Drive ONE progress with it and pose every piece from that value, so a re-tap turns everything round together.
    static let sprout = Animation.spring(duration: 0.45, bounce: 0.25)

    /// …and tucked back in. Quicker than `.sprout` and sprung harder, so the chips reach the control still travelling;
    /// their ~4.6% undershoot happens under it, out of sight, and the control's glyph wears it as the landing's swell.
    static let tuck = Animation.spring(duration: 0.36, bounce: 0.3)

    /// Position & offset settles — drag-release, programmatic scroll, layout shifts, list insert/remove. Physical, lightly sprung.
    static let move = Animation.spring(duration: 0.4, bounce: 0.08)

    /// A whole page sliding off for the next one, or back (onboarding's steps). Eased at both ends, not sprung: it starts
    /// slowly, so a tapped option pill is seen before it leaves.
    static let pageSlide = Animation.easeInOut(duration: 0.3)

    /// Something held, breathing — the lifted photo swelling a few percent and back for as long as it is in the hand.
    /// The one role that repeats, and so the one that eases rather than springs: half a breath per run, reversed,
    /// a full in-and-out every 1.2s. End it by writing the value home under another role (the drop's `.move`).
    static let breathe = Animation.easeInOut(duration: 0.6).repeatForever(autoreverses: true)

    /// Content riding the system keyboard in or out — the card a focused field raises, anything that must read as one
    /// motion with the keyboard. The keyboard's own spring: read out of UIKit on iOS 26 (a CASpringAnimation of mass 1,
    /// stiffness 555.03, damping 47.12 — critically damped, response 0.2667s; the 0.3833s in its notification is Core
    /// Animation's cut-off, not the response) and fitted to a device recording within 1.3pt. Earlier systems use the
    /// classic mass 3 / stiffness 1000 / damping 500, which both frameworks clamp to critical: response 0.344s. Never
    /// bounces — what a ride's contents do once it stops is `.followThroughRise`/`.followThroughSettle`.
    static let keyboard: Animation = {
        if #available(iOS 26, *) { .smooth(duration: 0.2667) } else { .smooth(duration: 0.344) }
    }()

    /// Cargo carrying on after what carries it has stopped — a `.keyboard` ride's contents landing a few points past
    /// their place and easing back. A pair: drive ONE 0 → 1 → 0 value with them and pose the lift from it — the rise in
    /// the ride's own commit, the settle from the rise's completion (the rise ends flat, so the settle leaves from rest at
    /// the peak and the two read as one motion). The rise is brake-shaped and starts while the ride still has speed, so
    /// the summed speed never climbs; the return is lightly under-damped, so it finishes decisively instead of crawling
    /// its last point (the event zoom's landing breath, scaled to the keyboard's clock: start 0.30, rise 0.70, return 1.3
    /// of the ride's response).
    static let followThroughRise = Animation.timingCurve(0.25, 0, 0.9, 1, duration: 0.19).delay(0.08)
    static let followThroughSettle = Animation.spring(duration: 0.35, bounce: 0.18)

    /// Micro-feedback below the `.toggle` threshold — near-instant dims and per-tick updates.
    static let quick = Animation.easeOut(duration: 0.12)

    /// A control leaving with the tap that ended its job — the focused note's Done. About 20ms: a frame or two of fade,
    /// so it still reads as a fade and never as a cut, and gone before anything it rode with has visibly moved. Linear:
    /// at this length a curve's shape can't be seen, only how evenly its frames share the fade
    static let vanish = Animation.linear(duration: 0.02)

    /// A flown copy dissolving over the identical view it has just landed on — gone before the eye can compare
    /// the two (the chat's sent bubble). Flat, and short: there is nothing to see change.
    static let handOff = Animation.smooth(duration: 0.12)

    /// The system's selection dot — measured frame-by-frame from iOS 26 Calendar's week strip.
    /// A flat 0.2s cubic (never bounces) that scales the dot 0.30↔1 about its centre as it fades 0↔1.
    static let selectionDot = Animation.timingCurve(0.32, 0.52, 0.30, 0.97, duration: 0.2)
}



// MARK: - View Conveniences
extension View {
    
    //To call the shadow with my in built parameters
    func shadow(_ elevation: Elevation?, tint: Color = .black, strength: Double = 1) -> some View {
        let (contact, ambient) = (elevation ?? .card).layers
        let s = (elevation == nil) ? 0 : strength.clamped(to: 0...1) //optional shadow possible (i.e. strength 0)
        return self
            .shadow(color: .black.opacity(contact.opacity * s), radius: contact.radius, x: 0, y: contact.y)
            .shadow(color: tint.opacity(ambient.opacity * s), radius: ambient.radius, x: 0, y: ambient.y)
    }
    
    @ViewBuilder
    func cardShadow(type: AppImageType) -> some View {
        if type == .invite {
            self
                .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
                .shadow(color: .black.opacity(0.05), radius: 20, x: 0, y: 4)
                .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
                .shadow(color: .black.opacity(0.05), radius: 20, x: 0, y: 4)
        } else {
            self
//                .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
//                .shadow(color: .black.opacity(0.07), radius: 20, x: 0, y: 4)
//                .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
//                .shadow(color: .black.opacity(0.07), radius: 20, x: 0, y: 4)
        }
    }
}
