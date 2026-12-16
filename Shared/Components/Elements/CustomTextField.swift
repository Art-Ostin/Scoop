//
//  CustomTextField.swift
//  Scoop
//
//  Created by Art Ostin on 21/07/2026.
//

import SwiftUI

struct UnderlinedTextField: View {

    //Injected
    @Binding var text: String
    let placeholder: String
    var arrivesWithKeyboard = false //On a pushed screen: the keyboard slides in with it. Its row wears `keyboardPushRow(text:)`
    var takesFocus = true //With `arrivesWithKeyboard`: false for a screen's other fields. Moving it moves the keyboard
    var onReturn: (() -> Void)? = nil //With `arrivesWithKeyboard`: what Return, then a ✓, does in place of closing the keyboard

    //Local view state
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 26 //Geometry: the field's own height at full size; scaled, as its font follows Dynamic Type

    var body: some View {
        VStack {
            field
                .frame(maxWidth: .infinity)
                .frame(height: fieldHeight) //Held: the field gets shorter once its text starts to shrink, and the rule below rode up with it

            Capsule()
                .frame(maxWidth: .infinity)
                .frame(height: 1) //Geometry: hairline rule under the text column
                .foregroundStyle(Color.textPlaceholder)
        }
    }

    @ViewBuilder
    private var field: some View {
        if arrivesWithKeyboard {
            KeyboardPushField(placeholder, text: $text, font: .body(24, .medium), takesFocus: takesFocus, onReturn: onReturn)
        } else {
            TextField(placeholder, text: $text)
                .font(.body(24, .medium))
                .autocorrectionDisabled(true)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

struct MessageComposerField: View {

    @Binding var text: String?
    @Binding var isFocused: Bool

    let placeHolder: String
    var isEventMessage: Bool = true

    private var textLimit: Int {
        130 + (isEventMessage ? 5 : 0) //Extra 10 if is EventMessage
    }

    var body: some View {
        InstantKeyboardField(
            text: $text,
            textLimit: textLimit,
            allowsNewlines: false, //A note is one paragraph: Return reads Done
            placeholder: placeHolder,
            scrollEnabledAfterLineCount: 4,
            isFocused: $isFocused
        )
            .padding(.horizontal)
            .frame(maxWidth: .infinity)
            .frame(height: 148)
            .customScrollFade(height: Spacing.lg, color: .appCanvas, edge: .top)
            .customScrollFade(height: Spacing.lg, color: .appCanvas, edge: .bottom)
            .clipShape(.rect(cornerRadius: CornerRadius.xl))
            .stroke(CornerRadius.xl, color: Color.border)
            .overlay(alignment: .bottomTrailing) {countRemainingText}
    }

    @ViewBuilder
    private var countRemainingText: some View {
        let warningThreshold = 25
        let remaining = max(0, textLimit - (text ?? "").count)
        if remaining <= warningThreshold {
            Text("\(remaining)")
                .font(.body(14))
                .foregroundStyle(Color.warningYellow)
                .padding(.trailing, Spacing.sm)
                .padding(.bottom, Spacing.sm)
        }
    }
}

//A stored `String?` read as a field's `String`. Labelled `unwrapping:` on purpose: SwiftUI already
//ships an unlabelled `Binding.init?(_:)` for optionals, which FAILS to nil rather than substituting,
//and an unlabelled twin here would be ambiguous with it at every call site.
extension Binding where Value == String {
    /// - Parameter empty: what a nil reads as, and the value that writes back as nil. A field the user
    ///   never filled in and one they cleared then both persist as nil, never as "".
    init(unwrapping source: Binding<String?>, empty: String = "") {
        self.init(get: { source.wrappedValue ?? empty },
                  set: { source.wrappedValue = $0 == empty ? nil : $0 })
    }
}

//Text kept to one paragraph (a note, a prompt answer): where a line break would have split it, one space
extension String {
    var withoutLineBreaks: String {
        split(whereSeparator: \.isNewline).joined(separator: " ") //A run of breaks is one gap; those at either end go
    }
}
