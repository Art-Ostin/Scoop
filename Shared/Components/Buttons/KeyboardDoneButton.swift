//
//  KeyboardDoneButton.swift
//  Scoop
//
//  Created by Art Ostin on 20/09/2026.
//

import SwiftUI

extension View {

    /// `ridesKeyboard`: Done stands on the keyboard's own safe area instead of popping in on a line of its own. It comes
    /// up from behind the keyboard as that rises and goes down with it, the way the Next arrow does on the McGill Email
    /// sheet. For a field that arrives with its keyboard, as on a sheet: there is no settled keyboard to pop in over.
    func keyboardDoneButton(_ title: String = "Done",
                            isFocused: FocusState<Bool>.Binding,
                            hide: Animation = .vanish,
                            ridesKeyboard: Bool = false,
                            onDone: (() -> Void)? = nil) -> some View {
        modifier(KeyboardDoneButton(title: title, isFocused: isFocused, hide: hide, ridesKeyboard: ridesKeyboard, onDone: onDone))
    }
}

// MARK: - The accessory

private struct KeyboardDoneButton: ViewModifier {

    //Injected
    let title: String
    var isFocused: FocusState<Bool>.Binding
    let hide: Animation
    let ridesKeyboard: Bool
    let onDone: (() -> Void)?

    //Local view state
    @State private var showsDone = false        //Done's own flag: in a beat after the focus, out with the resign
    //Where a PRESENTED keyboard's top last stood, global: Done's line. A keyboard on its way out never
    //moves it — the control pops away where it stands
    @State private var keyboardTop: CGFloat?
    //This screen's own foot and width, global, measured with the keyboard's inset already refused: what
    //the inset counts down from, and what tells a docked keyboard from a floating one
    @State private var screenBottom: CGFloat = .infinity
    @State private var screenWidth: CGFloat = 0

    //Held until the keyboard's spring is ~85% home (`.keyboard` is .smooth(0.2667) on iOS 26), so Done
    //does not pop in over a keyboard still sliding up beneath it. Out the instant focus resigns —
    //asymmetric on purpose
    private static let lag: Duration = .milliseconds(120)
    //The keyboard's top ↔ Done's foot, exactly
    private static let keyboardClearance: CGFloat = Spacing.sm

    func body(content: Content) -> some View {
        if ridesKeyboard {
            //The keyboard's safe area is left standing on this branch, and it is what carries Done: SwiftUI moves the inset with the keyboard
            content.safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { ridingButton }
        } else {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen in
                    screenWidth = screen.width
                    screenBottom = screen.maxY
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                    guard (note.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool) ?? true,
                          let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                    report(end)
                }
                .overlay(alignment: .bottomTrailing) { button }
                //AFTER the overlay, never before and never inside it (measured: before the overlay the card
                //still shifted its full 155.5pt, after it, nothing)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .onChange(of: isFocused.wrappedValue) { _, focused in
                    if !focused { showsDone = false } //Out with the resign itself
                }
                .task(id: isFocused.wrappedValue) {
                    guard isFocused.wrappedValue else { return }
                    try? await Task.sleep(for: Self.lag)
                    if !Task.isCancelled { showsDone = true }
                }
        }
    }
}

// MARK: - The line, and what stands on it

private extension KeyboardDoneButton {

    //Done's foot above this screen's own: the keyboard as it last stood, and the clearance over it. No
    //keyboard seen (a hardware one reports none on screen): the clearance alone, and Done takes the
    //screen's foot
    var inset: CGFloat {
        guard let keyboardTop, screenBottom.isFinite else { return Self.keyboardClearance }
        return max(screenBottom - keyboardTop, 0) + Self.keyboardClearance
    }

    //UIKit's keyboard frame, which arrives BEFORE the keyboard moves — so the line is known while Done is
    //still hidden and the inset is taken bare. Only a DOCKED keyboard on this screen is a line to stand
    //on: a floating or undocked one reports a narrow or off-screen frame. A keyboard on its way OUT never
    //moves the line
    func report(_ end: CGRect) {
        let docked = !end.isEmpty && end.maxY >= screenBottom - 1 && end.width >= screenWidth - 1
        guard docked, end.minY < screenBottom, keyboardTop != end.minY else { return }
        keyboardTop = end.minY //Bare: the curve is the `.animation` below's to pick
    }

    //Done itself: the one black capsule, whichever way it is stood on the keyboard
    var capsule: some View {
        ScoopButton(style: .tinted(.black, shadow: nil, glass: true), shape: Capsule()) { //Pure .black, NOT .blackFill: a design call (2026-09-18) — never "fix" it back to the token
            isFocused.wrappedValue = false
            onDone?()
        } label: {
            Text(title)
                .font(.body(14, .bold))
                .padding(Spacing.sm)
                .padding(.horizontal, Spacing.xxs)
        }
    }

    var button: some View {
        capsule
            .blurPop(visible: showsDone, hide: hide) //In on the pop's spring; out on the caller's exit — `.vanish` unless a screen wants it slower
            .padding(.trailing, Spacing.lg)
            .padding(.bottom, inset)
            //Nil while hidden is the important half: the first inset write lands during the lag, so Done takes
            //its line bare and never animates up from the screen's foot. `.keyboard` while visible covers a
            //keyboard that changes height mid-field (predictive bar, a language switch, emoji)
            .animation(showsDone ? .keyboard : nil, value: inset)
    }

    //Riding: always there, the same clearance over the keyboard. It is behind the keyboard until the inset has carried it
    //clear, so it needs no pop and no lag, and it goes down the way it came
    var ridingButton: some View {
        capsule
            .padding(.trailing, Spacing.lg)
            .padding(.bottom, Self.keyboardClearance)
    }
}
