//
//  EditProfileShrinkPress.swift
//  Scoop
//
//  Created by Art Ostin on 04/10/2026.
//

import SwiftUI

extension View {

    //An Edit Profile card that pushes its editor as editorLink does, and shrinks under the finger to the profile cards' depth.
    //`wholeBox` shrinks the section's white box with everything in it, for a section whose only row has no card of its own inside
    func editProfileShrinkPress(_ route: EditProfileRoute, wholeBox: Bool = false) -> some View {
        background(RowShrinkPress(wholeBox: wholeBox))
            .instantPressDelivery() //The List highlights the row at touch-down, not ~150ms later
            .editorLink(route)
    }
}

//The List owns this row's tap: a Button writing the path drops the List 52pt as it pushes, and any SwiftUI gesture stops the row
//pushing at all. So nothing joins the touch path. The press is the row's own cell, which UIKit highlights at touch-down and lets go
//at lift, or the moment a scroll takes the touch, and Core Animation draws it on the cell: no SwiftUI state, so nothing
//re-renders, and the shrink keeps easing while the push holds the main thread
private struct RowShrinkPress: UIViewRepresentable {

    //Injected
    let wholeBox: Bool

    final class MarkerView: UIView {
        private static let response: TimeInterval = 0.3 //Down and back alike: two additive springs of different speeds overtake each other and swell the card past rest
        private static var springCount = 0
        var wholeBox = false {
            willSet { if newValue != wholeBox { press(false) } } //A press lets go of the layer it shrank, before the other mode takes over
        }
        private weak var cell: UICollectionViewCell?
        private var observation: NSKeyValueObservation?
        private var isPressed = false
        private var cardOffset = CGPoint.zero //The card's centre from the row's: a row's insets need not be even
        private var boxShrinkKey: String? //The whole box's shrink, left on the cell until its release has landed

        override func didMoveToWindow() {
            super.didMoveToWindow()
            press(false) //Taken away mid-press (the push re-homes the List under a second tap): the cell eases back, at rest for its next row
            observation = nil
            cell = nil
            guard window != nil else { return }
            var view: UIView? = superview
            while let current = view, !(current is UICollectionViewCell) { view = current.superview }
            guard let cell = view as? UICollectionViewCell else { return }
            self.cell = cell
            observation = cell.observe(\.isHighlighted) { [weak self] cell, _ in
                MainActor.assumeIsolated { self?.press(cell.isHighlighted) }
            }
        }

        private func press(_ pressed: Bool) {
            guard pressed != isPressed else { return }
            isPressed = pressed
            guard let cell else { return }
            if wholeBox { return pressBox(pressed, cell.layer) }
            let face: UIView = cell.contentView //The content alone is the card
            if pressed { //Read at every press: the card can have changed size since the last one
                let centre = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: face)
                cardOffset = CGPoint(x: centre.x - face.bounds.midX, y: centre.y - face.bounds.midY)
            }
            let scale = pressed ? ZoomStyle.pressScale : 1
            let old = face.layer.sublayerTransform
            var new = CATransform3DMakeScale(scale, scale, 1) //About the card's centre, not the row's
            new.m41 = (1 - scale) * cardOffset.x
            new.m42 = (1 - scale) * cardOffset.y

            //sublayerTransform, not the view's own transform: every view keeps its frame, so a layout pass mid-press finds nothing changed
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            face.layer.sublayerTransform = new
            CATransaction.commit()

            //The profile cards' press depth on a spring with no overshoot. Additive: the layer is already at its new size, and the spring
            //plays the difference out on top of whatever is still in flight, so a lift mid-shrink turns round without a step
            let spring = CASpringAnimation(perceptualDuration: Self.response, bounce: 0)
            spring.keyPath = #keyPath(CALayer.sublayerTransform)
            spring.isAdditive = true
            spring.fromValue = NSValue(caTransform3D: CATransform3DConcat(old, CATransform3DInvert(new)))
            spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            spring.duration = spring.settlingDuration
            spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) //A hint for ProMotion screens: draw the spring at the display's full rate
            Self.springCount &+= 1
            face.layer.add(spring, forKey: "editProfileShrinkPress.\(Self.springCount)") //Its own key: an unkeyed spring in flight is drawn twice once the push re-homes the List, a one-frame pop on quick taps
        }

        //The whole box. Its rounded corners are the cell layer's own clip, so only the cell's own transform shrinks them with the box, and
        //UIKit writes that transform back to identity whenever the List applies the row's layout again (a scroll, an invalidated layout).
        //So the model is never touched: the shrink is an additive
        //spring that stays on the layer, the release another that multiplies it back out, and both go once the release has landed
        private func pressBox(_ pressed: Bool, _ layer: CALayer) {
            let shrinkKey = boxShrinkKey
            if !pressed { guard let shrinkKey, layer.animation(forKey: shrinkKey) != nil else { return } } //No shrink left to undo: the box is at rest already
            let scale = pressed ? ZoomStyle.pressScale : 1 / ZoomStyle.pressScale
            let spring = CASpringAnimation(perceptualDuration: Self.response, bounce: 0)
            spring.keyPath = #keyPath(CALayer.transform)
            spring.isAdditive = true
            spring.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            spring.toValue = NSValue(caTransform3D: CATransform3DMakeScale(scale, scale, 1))
            spring.duration = spring.settlingDuration
            spring.fillMode = .forwards
            spring.isRemovedOnCompletion = false
            spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            Self.springCount &+= 1
            let key = "editProfileShrinkPress.\(Self.springCount)"
            boxShrinkKey = pressed ? key : nil
            CATransaction.begin()
            if !pressed, let shrinkKey {
                CATransaction.setCompletionBlock { [weak layer] in //Together the two are identity, so nothing moves as they go (a cell that has left the screen drops them early, unseen)
                    layer?.removeAnimation(forKey: shrinkKey)
                    layer?.removeAnimation(forKey: key)
                }
            }
            layer.add(spring, forKey: key)
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> MarkerView {
        let view = MarkerView()
        view.isUserInteractionEnabled = false
        view.wholeBox = wholeBox
        return view
    }

    func updateUIView(_ view: MarkerView, context: Context) {
        view.wholeBox = wholeBox
    }
}
