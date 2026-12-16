//
//  RegisterEmailView.swift
//  Scoop
//
//  Created by Art Ostin on 28/05/2025.
//
import Foundation
import SwiftUI

struct EnterEmailView: View {
    //Injected
    @State var vm: VerifyEmailViewModel

    //Local view state
    @State private var showVerification: Bool = false
    @State private var isFocused = true
    @State private var isDismissing = false
    @State private var showUniSelectorView = false

    init(vm: VerifyEmailViewModel) { self._vm = State(initialValue: vm)}
    
    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.xxxl) {
                SignUpTitle(text: "University Email")
                enterEmailSection
            }
            .padding(.horizontal, 28)
            .frame(maxHeight: .infinity, alignment:.top)
            .padding(.top, Self.titleTop)
            .ignoresSafeArea(.container, edges: .top) //Measured from the sheet's top edge on both screens of this stack
            .background(Color.appCanvas.ignoresSafeArea()) //A bare color stops at the keyboard, and white shows round its corners
            .navigationDestination(isPresented: $showVerification) {
                VerifyEmailView(vm: vm)
                    .onDisappear { if !showVerification { activateKeyboard() } } //Back has landed: asked any earlier, the keyboard slides in sideways with the pop
            }
            .sheetKeyboardOverlap(isFocused: $isFocused, isDismissing: $isDismissing) {
                nextButton
            }
            .fullScreenCover(isPresented: $showUniSelectorView) {
                SelectUniView(selectedUni: $vm.universityName)
            }
        }
        .overlay(alignment: .topLeading) { backButton }
        .onDisappear { dismissKeyboard() }
        .interactiveDismissDisabled(vm.isVerifying)
    }
}

extension EnterEmailView {
    
    private var isValid: Bool { vm.username.count > 3 }

    //The code screen's back button, drawn over the stack and not in its bar: a sheet pins its bar 16pt under its top edge, and
    //this one sits 12 lower. It holds its place and pops in while the screens slide beneath, as the bar's own button did
    private var backButton: some View {
        DismissButton(type: .back, action: { showVerification = false }, wearsToolbarGlyph: true)
            .disabled(vm.isVerifying)
            .blurPop(visible: showVerification)
            .accessibilityHidden(!showVerification)
            .padding(.leading, Spacing.md)
            .padding(.top, Spacing.md + Spacing.sm) //The bar's own 16, and 12 lower
    }

    private var nextButton: some View {
        NextButton(isValid: isValid) {
            openVerification()
        }
        .padding(.horizontal, Spacing.margin)
        .padding(.bottom, Spacing.md)
    }

    //Two rules on one row: the name typed on the first, the chosen university's domain on the second
    private var enterEmailSection: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .bottom, spacing: Spacing.sm) {
                usernameField
                domainLabel
            }
            .kerning(0.5)
            .sheetKeyboardOverlapTarget()

            codeNote
        }
    }

    //Starts under the name's rule, a step quieter than `customCaption`
    private var codeNote: some View {
        Text("You'll receive a confirmation code")
            .font(.body(12, .italic))
            .foregroundStyle(Color.textPlaceholder)
    }

    private var usernameField: some View {
        let tapHeight: CGFloat = 44 //Geometry: min tap target
        let topInset = tapHeight - Self.fieldFont.lineHeight - Self.ruleGap //Geometry: sits the one text line on the rule
        return InstantKeyboardField(
            text: $vm.username,
            allowsNewlines: false, //One line: Return reads as a tick
            font: Self.fieldFont,
            textContainerInset: .init(top: topInset, left: 0, bottom: Self.ruleGap, right: 0),
            isFocused: $isFocused,
            autocapitalization: .none,
            autocorrection: .no, //A corrected name comes back capitalised
            onReturn: { if isValid { openVerification() } } //The keyboard's tick is the Next arrow: it waits for a full name too
        )
            .frame(maxWidth: .infinity)
            .frame(height: tapHeight)
            .overlay(alignment: .bottomLeading) { if vm.username.isEmpty { placeholder } }
            .overlay(alignment: .bottom) { rule }
            .padding(.top, -topInset) //Geometry: hit-area expansion — the row lays out as tall as its text and rule, the field keeps 44pt to tap
    }

    private var placeholder: some View {
        Text(vm.university.emailPlaceholder)
            .font(.body(17, .medium))
            .foregroundStyle(Color.textPlaceholder)
            .lineLimit(1)
            .padding(.bottom, Self.ruleGap)
            .allowsHitTesting(false)
    }

    private var domainLabel: some View {
        let baselineDrop = Self.fieldFont.descender - Self.domainFont.descender //Geometry: the smaller type lands on the name's baseline
        return Button {
            showUniSelectorView = true
        } label: {
            HStack(spacing: Spacing.xs) {
                Text("@\(vm.university.domain)")
                    .font(.body(17, .medium))
                    .foregroundStyle(Color.textPlaceholder)

                Image(systemName: "chevron.down")
                    .font(.body(12, .bold))
                    .foregroundStyle(Color.textPrimary)
            }
            .fixedSize()
            .padding(.bottom, Self.ruleGap - baselineDrop)
            .overlay(alignment: .bottom) { rule }
            .contentShape(.rect) //The gaps between the text, chevron and rule take the tap too
        }
        .buttonStyle(.plain)
    }

    private var rule: some View {
        Rectangle()
            .fill(Color.border)
            .frame(height: 1) //Geometry: one physical pixel, as the light divider
    }

    static let titleTop = Spacing.xxl + Spacing.clearance //Sheet top → title. The code screen pushed over this one reads the same value, so the title holds its place
    private static let fieldFont = UIFont.body(17, .medium)
    private static let domainFont = UIFont.body(17, .medium)
    private static let ruleGap = Spacing.xs //text ↔ the rule it sits on

    private func activateKeyboard() {
        isDismissing = false
        isFocused = true
    }

    private func dismissKeyboard() {
        InstantKeyboard.dismiss(
            isFocused: $isFocused,
            isDismissing: $isDismissing
        )
    }

    private func openVerification() {
        dismissKeyboard()
        showVerification = true
    }
}
