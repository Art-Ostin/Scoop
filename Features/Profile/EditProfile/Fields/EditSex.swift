//
//  EditSex.swift
//  Scoop
//
//  Created by Art Ostin on 21/11/2025.
//

import SwiftUI

struct OnboardingSex: View {
    @Bindable var vm: OnboardingViewModel
    @State private var text: String = ""
    var body: some View {
        GenericSex(isOnboarding: true, selectedOption: $text) {_ in
            vm.saveAndNextStep(kp: \.sex, to: text)
        }
    }
}

struct EditSex: View {
    @Bindable var vm: EditProfileViewModel
    
    var selection: Binding<String> {
        Binding { vm.draft.sex} set: { vm.set(.sex, \.sex, to: $0)}
    }
    
    var body: some View {
        GenericSex(isOnboarding: false, selectedOption: selection) {selection.wrappedValue = $0}
    }
}

struct GenericSex: View {
    
    //Injected
    let isOnboarding: Bool
    @Binding var selectedOption: String
    let onTap: (String) -> Void

    //Local view state
    @State private var showTypeSexField : Bool = false
    @State private var keyPressToken = 0
    @State private var hasEditedThisSession = false
    @State private var showSaved: Bool = false
    @State private var lastCustomSex = "" //The custom pill's word, kept once the sex is no longer custom: the pill wears it while it fades back into "Type my Sex"
    @State private var keptCustomSex = "" //The custom sex to put back when "Type my Sex" is tapped again: kept through Male and Female, dropped by the bin. For this visit only
    private let options = ["Male", "Female", "Type my Sex"]

    var customisedSex: Bool { isCustom(selectedOption) }

    private func isCustom(_ sex: String) -> Bool {
        !sex.isEmpty && !options.contains(sex)
    }

    private var customPillText: String { customisedSex ? selectedOption : lastCustomSex }

    var body: some View {
        
        VStack(alignment: .leading, spacing: Spacing.titleGap) {
            SignUpTitle(text: "Sex")
            
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                HStack {
                    OptionPill(title: options[0], isSelected: selectedOption == options[0]) {
                        selectedOption = options[0]
                        onTap(options[0])
                    }
                    Spacer()
                    OptionPill(title: options[1], isSelected: selectedOption == options[1]) {
                        selectedOption = options[1]
                        onTap(options[1])
                    }
                }
                
                HStack(spacing: 0) {
                    //Both pills stay mounted on the one footprint, so going between them is a dissolve in place: a morph, not a swap
                    ZStack {
                        OptionPill(title: options[2], isSelected: selectedOption == options[2]) {
                            selectedOption = keptCustomSex //Back with the word it had, when Male or Female only stood in for it. Empty the first time, and after the bin
                            showSaved = false
                            showTypeSexField = true
                        }
                        .blurPop(visible: !customisedSex, scale: 1, show: .transition, hide: .transition)
                        .accessibilityHidden(customisedSex)

                        SexOptionPill(gender: customPillText, editText: $showTypeSexField)
                            .blurPop(visible: customisedSex, scale: 1, show: .transition, hide: .transition)
                            .accessibilityHidden(!customisedSex)
                    }

                    rubbishBin
                        .shrinkPress {
                            withAnimation(.transition) {
                                selectedOption = ""
                            }
                        }
                        .blurPop(visible: customisedSex) //Mounted throughout, so it pops out whichever way the custom sex goes: the bin itself, or Male or Female
                        .accessibilityHidden(!customisedSex)
                        .frame(height: 44) //Geometry: the pills' height. The bin's own padding stands taller, and the row must not change height as it comes and goes

                    if isOnboarding {
                        NextButton(isValid: true) {
                            onTap(selectedOption)
                        }
                        .blurPop(visible: customisedSex) //Leaves with the bin, not a beat before it
                        .accessibilityHidden(!customisedSex)
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.margin)
        .padding(.bottom, Spacing.lg)
        .onChange(of: selectedOption, initial: true) { old, new in
            if isCustom(new) {
                lastCustomSex = new
                keptCustomSex = new
            } else {
                if isCustom(old) { lastCustomSex = old }
                if new.isEmpty { keptCustomSex = "" } //Male and Female leave it be; the bin, or the field cleared by hand, drops it
            }
        }
        .sheet(isPresented: $showTypeSexField) {
            TextFieldGeneric(text: $selectedOption, field: "Your Gender", keyboardWithSheet: true, onDone: { showTypeSexField = false }) //Done lowers the keyboard and closes the sheet: there is nothing else on it
                .presentationBackground(Color.appCanvas)
                .padding(.top, Spacing.xxl)
                .overlay(alignment: .topTrailing) {
                    if showSaved {
                        SavedIcon(topPadding: 72, horizontalPadding: 36, isSettings: false)
                    }
                }
                .onAppear {
                    hasEditedThisSession = false
                    showSaved = false
                }
                .onChange(of: selectedOption) {
                    hasEditedThisSession = true
                    keyPressToken &+= 1
                }
            
                .task(id: selectedOption) {
                    withAnimation(.toggle) { showSaved = false }
                    guard hasEditedThisSession else { return }
                    if keyPressToken != 0 {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        withAnimation(.toggle) { showSaved = true }
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background (Color.appCanvas)
    }
}
extension GenericSex {
    
    private var rubbishBin: some View {
        Image(systemName: "trash")
            .foregroundStyle(Color.textPrimary)
            .font(.system(size: 16))
            .frame(width: 45)
            .padding(Spacing.xxs)
            .background(
                Circle()
                    .fill(Color.clear)
                    .capsuleStroke(lineWidth: 0.5, color: .black))
            .padding(Spacing.sm)
            .contentShape(Circle())
    }
}


