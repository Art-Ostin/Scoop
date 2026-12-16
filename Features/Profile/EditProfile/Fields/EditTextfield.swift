//
//  EditTextfield.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.
//

import SwiftUI

struct OnboardingTextField: View  {
    //Injected
    @Bindable var vm: OnboardingViewModel
    let field: TextFieldOptions

    //Local view state
    @State private var text = ""
    @State private var asksForAnswer = false //Next was tapped with the answer too short
    @State private var keyRefusals = 0 //…or the keyboard's › was: the arrow answers each as its own tap
    @State private var returnKey: HeldReturnKey? //Retained here: a field's delegate is weak

    private var isValid: Bool { text.count > 2 }
    private var warning: String? { asksForAnswer ? "Please write your \(field.title.lowercased())" : nil }

    var body: some View {
        TextFieldGeneric(text: $text, field: field.title, warning: warning)
            .submitLabel(.next) //A gray ›: Done's blue ✓ would compete with the arrow
            .onSubmit(next) //Only heard if `holdKeyboard` ever fails to take: the same step, with a dip in the keyboard
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { holdKeyboard(on: $0.object) }
            .nextButton(isValid: isValid, padding: Spacing.lg, isRefusing: $asksForAnswer, keyRefusals: keyRefusals, onTap: next)
            .onChange(of: text) { asksForAnswer = false } //Typing answers it, without waiting out its time
            .onAppear {
                if let draft = vm.draftProfile {
                    if field == .degree {
                        if !draft.degree.isEmpty {
                            text = draft.degree
                        }
                    }
                    if field == .hometown {
                        if !draft.hometown.isEmpty {
                            text = draft.hometown
                        }
                    }
                }
            }
    }

    //The arrow's action and the keyboard's ›. Only the key gets here with the answer too short: the arrow refuses that itself
    private func next() {
        guard isValid else { return keyRefusals += 1 }
        vm.saveAndNextStep(kp: field.draftKeyPath, to: text)
    }

    //A one-line field closes the keyboard on Return, so it would dip between steps and drop on an answer too short. Only the
    //first field to begin is this step's own: the next step's begins while this one is still sliding off
    private func holdKeyboard(on object: Any?) {
        guard returnKey == nil, let field = object as? UITextField else { return }
        returnKey = HeldReturnKey(field: field, onReturn: next)
    }
}

//Answers Return in place of SwiftUI's own delegate, with the one answer UIKit doesn't close the keyboard on: false.
//Everything else the field asks is passed on to SwiftUI's
private final class HeldReturnKey: NSObject, UITextFieldDelegate {
    private weak var original: UITextFieldDelegate?
    private let onReturn: () -> Void

    init(field: UITextField, onReturn: @escaping () -> Void) {
        original = field.delegate
        self.onReturn = onReturn
        super.init()
        field.delegate = self
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onReturn()
        return false
    }

    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || original?.responds(to: selector) == true }
    override func forwardingTarget(for selector: Selector!) -> Any? { original }
}

struct EditTextfield : View {
    //Injected
    @Bindable var vm: EditProfileViewModel
    let field: TextFieldOptions
    let onDone: () -> Void //Back to the Edit Profile list: the container's own back tap, which asks `checkBeforePop` below

    //Local view state
    @State private var showEmptyAlert = false

    var selection: Binding<String> {
        Binding {vm.draft[keyPath: field.keyPath]} set: {vm.set(field.key, field.keyPath, to: $0)}
    }
    
    var body: some View {
        TextFieldGeneric(text: selection, field: field.title, arrivesWithKeyboard: true, onReturn: onDone)
            .checkBeforePop(invalid: field != .college && selection.wrappedValue.isEmpty, triggerAlert: $showEmptyAlert)
            .customAlertCard(
                isPresented: $showEmptyAlert,
                title: "Error",
                message: "You can't leave '\(field.title.lowercased())' empty",
                okTitle: "OK",
                offset: -84,
                onOK: {showEmptyAlert.toggle()}
            )
    }
}




struct TextFieldGeneric: View {
    
    @Binding var text: String
    @FocusState var isFocused: Bool
    let field: String
    var warning: String? = nil //Under the title, while there is one
    var arrivesWithKeyboard = false //Pushed with its keyboard already on it, which the field then sees to itself: see KeyboardPush.swift
    var onReturn: (() -> Void)? = nil //With `arrivesWithKeyboard`: what Return does in place of closing the keyboard
    var keyboardWithSheet = false //Shown on a sheet: the keyboard is asked for as the sheet starts up, so the two rise together: see `keyboardWithSheet()`
    var onDone: (() -> Void)? = nil //Set, the black Done stands over the keyboard while the field is focused, and runs this once it has resigned

    var body: some View {
        if let onDone {
            content.keyboardDoneButton(isFocused: $isFocused, hide: .dismiss, ridesKeyboard: keyboardWithSheet, onDone: onDone) //Here, not at the call site: Done only shows for the focus state the field itself is bound to. On a sheet it rides the keyboard up with it
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: Spacing.titleGap)  {
            SignUpTitle(text: field, warning: warning)
            UnderlinedTextField(text: $text, placeholder: "Type \(field) here", arrivesWithKeyboard: arrivesWithKeyboard, onReturn: onReturn)
                .focused($isFocused)
                .keyboardWithSheet(keyboardWithSheet, text: text)
        }
        .focusable()
        .padding(.horizontal)
        .onAppear { if !arrivesWithKeyboard { isFocused = true } }
        .frame(maxHeight: .infinity, alignment:.top)
        .padding(.top, Spacing.clearance)
        .padding(.horizontal)
        .background(Color.appCanvas)
        .ignoresSafeArea(.keyboard)
    }
}



enum TextFieldOptions: CaseIterable {
    
    case degree, hometown, name, college
    
    var title: String {
        switch self {
        case .degree: "Degree"
        case .hometown: "Hometown"
        case .name: "Name"
        case .college: "College"
        }
    }

    var key: UserProfile.Field {
        switch self {
        case .degree: .degree
        case .hometown: .hometown
        case .name: .name
        case .college: .college
        }
    }
    
    var keyPath: WritableKeyPath<UserProfile, String> {
        switch self {
        case .degree: \.degree
        case .hometown: \.hometown
        case .name: \.name
        case .college: \.college
        }
    }
    
    var draftKeyPath: WritableKeyPath<DraftProfile, String> {
        switch self {
        case .degree: \.degree
        case .hometown: \.hometown
        default: \.degree
        }
    }
}

