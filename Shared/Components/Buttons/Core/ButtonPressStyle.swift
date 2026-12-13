//
//  ButtonPressStyle.swift
//  Scoop
//
//  Created by Art Ostin on 31/05/2026.
//

import SwiftUI

// MARK: - The effect

//A button's pressed look and the springs that take it there and back; rest is always scale 1, opacity 1, brightness 0
struct PressEffect {
    var scale: CGFloat
    var opacity: Double = 1
    var brightness: Double = 0
    var press: Animation? = .spring(duration: 0.14, bounce: 0) //Down fast with no overshoot; nil lands on the touch-down frame
    var release: Animation = .spring(duration: 0.35, bounce: 0.35) //Back with one soft overshoot
    var fade: Animation = .spring(duration: 0.3, bounce: 0) //The dim and brighten return without a bounce
    var releaseHold: Double = 0.12 //The shortest a press stays down, so a fast tap is still seen
    var instantRelease = false //Lets go with no animation, for a button whose fill flips as it is released

    static let maxTravel: CGFloat = 12 //The most a press moves a view's long side, in points

    //Shrinks and dims: the standard press
    static let shrink = PressEffect(scale: 0.9, opacity: 0.75)

    //The standard press at a fifth of the travel, for a wide row or card; no hold, so a touch that turns into a scroll does not dwell
    static let subtleShrink: PressEffect = {
        var effect = shrink.scaled(to: 0.2)
        effect.releaseHold = 0
        return effect
    }()

    //Grows and brightens: the pre-iOS 26 glass press, and the invite button's
    static let grow = PressEffect(scale: 1.22, brightness: 0.2, release: .spring(duration: 0.35, bounce: 0.4))

    //Shrinks without dimming and returns flat, for a button whose fill flips on tap: a dim or a bounce would smear the new colour
    static let select = PressEffect(scale: 0.9, release: .spring(duration: 0.25, bounce: 0), releaseHold: 0)

    //Dims in place on the touch-down frame and lets go at once: the chat's send button, whose draft field lifts beside it
    static let dim = PressEffect(scale: 1, opacity: 0.25, press: nil, releaseHold: 0, instantRelease: true)

    //The same press at a fraction of its travel: shrink, dim and brighten in proportion, springs unchanged
    func scaled(to fraction: Double) -> PressEffect {
        var effect = self
        effect.scale = 1 - (1 - scale) * CGFloat(fraction)
        effect.opacity = 1 - (1 - opacity) * fraction
        effect.brightness = brightness * fraction
        return effect
    }

    //Caps the long side's travel at `maxTravel`, so a wide button moves no further than a small icon
    func fitted(to longSide: CGFloat) -> PressEffect {
        let travel = abs(1 - scale) * longSide
        return travel > Self.maxTravel ? scaled(to: Double(Self.maxTravel / travel)) : self
    }
}

// MARK: - The pose, for flights

//A button's press as rendered this frame, so a flight lifting it off the screen takes off from the pose the finger left
struct PressPose: Equatable {
    var scale: CGFloat
    var brightness: Double
    var opacity: Double = 1 //The shrink also dims: a copy taking off at full opacity would brighten in one frame
    static let rest = PressPose(scale: 1, brightness: 0)
}

struct PressPoseKey: PreferenceKey {
    static let defaultValue = PressPose.rest
    static func reduce(value: inout PressPose, nextValue: () -> PressPose) {
        let next = nextValue()
        if next != .rest { value = next } //One pressed button under a listener at a time
    }
}

//Animates beside the real effects, so its body re-runs each frame and the preference carries what is drawn; renders nothing
private struct PressPoseReporter: ViewModifier, Animatable {
    var scale: CGFloat
    var brightness: Double
    var opacity: Double

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(scale, AnimatablePair(brightness, opacity)) }
        set { scale = newValue.first; brightness = newValue.second.first; opacity = newValue.second.second }
    }

    func body(content: Content) -> some View {
        content.preference(key: PressPoseKey.self, value: PressPose(scale: scale, brightness: brightness, opacity: opacity))
    }
}

// MARK: - The animation

//Animates the press whenever `isPressed` flips; PressButtonStyle and PressEffectModifier both feed it
private struct PressAnimation: ViewModifier {

    //Injected
    let isPressed: Bool
    let effect: PressEffect
    let elevation: Elevation?
    let tint: Color

    //Local view state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 1
    @State private var brightness: Double = 0
    @State private var shadowStrength: Double = 1
    @State private var longSide: CGFloat = 0
    @State private var pressStart: Date?
    @State private var pendingRelease: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { longSide = $0 }
            .scaleEffect(scale)
            .opacity(opacity)
            .brightness(brightness)
            .shadow(elevation, tint: tint, strength: shadowStrength)
            .modifier(PressPoseReporter(scale: scale, brightness: brightness, opacity: opacity))
            .onChange(of: isPressed) { _, pressed in
                if pressed { press() } else { lift() }
            }
    }

    //The look this press lands on: capped by the view's size, and under Reduce Motion a dim with no travel
    private var pressedLook: PressEffect {
        var look = effect.fitted(to: longSide)
        guard reduceMotion else { return look }
        if look.opacity == 1 && look.brightness == 0 { look.opacity = 0.8 }
        look.scale = 1
        return look
    }

    private func press() {
        pendingRelease?.cancel() //A second tap inside the hold must not be let go by the first
        pressStart = .now
        let look = pressedLook
        withAnimation(effect.press) {
            scale = look.scale; opacity = look.opacity; brightness = look.brightness
            shadowStrength = Elevation.pressedStrength
        }
    }

    //Keeps a fast tap down for `releaseHold` so the press is seen, then lets go
    private func lift() {
        let held = pressStart.map { Date.now.timeIntervalSince($0) } ?? effect.releaseHold
        let wait = effect.releaseHold - held
        guard wait > 0 else { return release() }
        pendingRelease = Task {
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { release() }
        }
    }

    private func release() {
        guard !effect.instantRelease else {
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) { scale = 1; shadowStrength = 1; opacity = 1; brightness = 0 }
            return
        }
        withAnimation(effect.release) { scale = 1; shadowStrength = 1 }
        withAnimation(effect.fade) { opacity = 1; brightness = 0 }
    }
}

// MARK: - On a Button

struct PressButtonStyle: ButtonStyle {
    var effect: PressEffect
    var elevation: Elevation? //The shadow tightens with the press, so the style draws it
    var tint: Color = .accent
    var onPressChanged: ((Bool) -> Void)? = nil //The system's pressed flag, for a view that moves with the press (the chat's draft field)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(PressAnimation(isPressed: configuration.isPressed, effect: effect, elevation: elevation, tint: tint))
            .onChange(of: configuration.isPressed) { _, pressed in onPressChanged?(pressed) }
    }
}

// MARK: - On any view, by gesture

//The same press driven by a drag gesture, for a view that cannot be a Button: a field that is a button until it is focused
struct PressEffectModifier: ViewModifier {

    //Injected
    var effect: PressEffect
    var elevation: Elevation?
    var tint: Color = .accent
    var isEnabled = true //Off, the press stands down and the touches go on to its content
    var action: (() -> Void)?

    //Local view state
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPressed = false
    @State private var wasDrag = false //Latched once the touch passes the slop: a drag never fires the action, even if the finger circles back

    private static let tapSlop: CGFloat = 10 //Travel under this is still a tap; straight-line, so it nests inside the invite card's 12pt dismiss drag

    func body(content: Content) -> some View {
        content
            .modifier(PressAnimation(isPressed: isPressed, effect: effect, elevation: elevation, tint: tint))
            .contentShape(Rectangle())
            .gesture(tap, isEnabled: isEnabled)
            .onChange(of: scenePhase) { _, phase in if phase != .active { reset() } } //A cancelled touch (a call, an app switch) never delivers onEnded
            .onChange(of: isEnabled) { _, enabled in if !enabled { reset() } } //Switched off mid-touch, onEnded never comes either
            .onDisappear { reset() }
    }

    //Global space: a view riding its container's drag would cancel the finger's travel out of a local translation
    private var tap: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if travel(value) >= Self.tapSlop {
                    wasDrag = true
                    isPressed = false //Turned into a drag: let the press go
                } else if !wasDrag {
                    isPressed = true
                }
            }
            .onEnded { value in
                let tapped = !wasDrag && travel(value) < Self.tapSlop //Never after a drag, and only released where it started
                reset()
                if tapped { action?() }
            }
    }

    private func travel(_ value: DragGesture.Value) -> CGFloat {
        hypot(value.translation.width, value.translation.height)
    }

    private func reset() {
        isPressed = false
        wasDrag = false
    }
}

// MARK: - Modifiers

extension View {

    //Shrinks and dims: the standard press
    func shrinkPress(shadow: Elevation? = nil, tint: Color = .accent, action: @escaping () -> Void) -> some View {
        Button(action: action) { self }.pressButton(.shrink, shadow: shadow, tint: tint)
    }

    //The standard press at a fifth of the travel, for a wide row or card
    func subtleShrinkPress(shadow: Elevation? = nil, tint: Color = .accent, action: @escaping () -> Void) -> some View {
        Button(action: action) { self }.pressButton(.subtleShrink, shadow: shadow, tint: tint)
    }

    //Grows and brightens
    func growPress(shadow: Elevation? = .glass, tint: Color = .accent, action: @escaping () -> Void) -> some View {
        Button(action: action) { self }.pressButton(.grow, shadow: shadow, tint: tint)
    }

    
    
    //Styles a Button or NavigationLink that already exists (ScoopButton, the Meetup Preferences pencil) with any press - so no closure here
    func pressButton(_ effect: PressEffect, shadow: Elevation?, tint: Color, onPressChanged: ((Bool) -> Void)? = nil) -> some View {
        buttonStyle(PressButtonStyle(effect: effect, elevation: shadow, tint: tint, onPressChanged: onPressChanged))
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in }) //Allows long presses, fixes bug
    }

    //The gesture-driven press: applied to the view itself, without wrapping it in a Button
    func press(_ effect: PressEffect, shadow: Elevation?, tint: Color, isEnabled: Bool = true, action: (() -> Void)?) -> some View {
        modifier(PressEffectModifier(effect: effect, elevation: shadow, tint: tint, isEnabled: isEnabled, action: action))
    }
}
