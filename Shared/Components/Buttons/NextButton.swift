//
//  NextButton.swift
//  Scoop
//
//  Created by Art Ostin on 05/07/2025.
//

import SwiftUI

struct NextButton: View {
    //Injected
    let isValid: Bool
    var isRefusing: Binding<Bool>? = nil //Given one, a tap while invalid shakes the button and holds this on while the screen says why. Without one, the button is simply disabled
    var keyRefusals = 0 //Counted up by a keyboard's › pressed while invalid: each plays as a tap here
    let onTap: () -> Void

    //Local view state
    @State private var shake = false //Toggled to play one shake

    var shadow: Elevation? { isValid ? .button : nil }
    var color: Color { isValid ? .accent : .fillGray}

    var body: some View {
        ScoopButton(style: .tinted(color, shadow: shadow), shape: Capsule()) {
            if isValid { onTap() } else { refuse() }
        } label: {
            Image("ForwardArrow")
                .frame(width: 69, height: 44, alignment: .center) //Geometry: arrow-glyph frame (44 = min tap target)
        }
        .showShakeAnimation(bool: shake)
        .sensoryFeedback(.warning, trigger: shake)
        .task(id: shake) { await endRefusal() }
        .onChange(of: keyRefusals) { refuse() }
        .frame(maxWidth: .infinity, alignment: .trailing) //Positioning on screen
        .disabled(!isValid && isRefusing == nil)
        .animation(.toggle, value: isValid)
    }

    private func refuse() {
        shake.toggle()
        isRefusing?.wrappedValue = true
    }

    private func endRefusal() async {
        guard let isRefusing, isRefusing.wrappedValue else { return }
        do { try await Task.sleep(for: .seconds(2)) } catch { return } //A newer tap owns the message
        isRefusing.wrappedValue = false
    }
}

//Convenience so can just do .nextButton and it adds it to the screen in default position.
//Geometry: default 144 clears the details drawer the button floats above.
extension View {
    func nextButton(isValid: Bool, padding: CGFloat = 144, isRefusing: Binding<Bool>? = nil, keyRefusals: Int = 0, onTap: @escaping () -> Void) -> some View {
        overlay(alignment: .bottomTrailing) {
            NextButton(isValid: isValid, isRefusing: isRefusing, keyRefusals: keyRefusals, onTap: onTap)
                .padding(.horizontal)
                .padding(.bottom, padding)
        }
    }
}
