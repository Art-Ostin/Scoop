//
//  PromptView.swift
//  Scoop
//
//  Created by Art Ostin on 11/07/2025.
//

import SwiftUI

struct PromptResponse: Codable, Equatable  {
    var prompt: String
    var response: String
}

//Sign-up asks for the first prompt only: the other two are added from Edit Profile
struct OnboardingPrompt: View {
    //Injected
    @Bindable var vm: OnboardingViewModel

    //Local view state
    @State private var prompt = PromptResponse(prompt: "", response: "")
    @State private var asksForAnswer = false //Next was tapped with the answer too short
    @State private var keyRefusals = 0 //…or the keyboard's › was: the arrow answers each as its own tap

    private var isValid: Bool { prompt.response.count > 3 }
    private var warning: String? { asksForAnswer ? "Please write your response" : nil }
    private var typed: String { prompt.response.filter { !$0.isNewline } } //The › is a line break, in the text for a moment: not typing

    var body: some View {
        PromptGeneric(prompt: $prompt, promptIndex: 0, title: "Your Take", warning: warning, onNext: next) //The only one asked here, so no number
            .nextButton(isValid: isValid, padding: 24, isRefusing: $asksForAnswer, keyRefusals: keyRefusals, onTap: next)
            .onChange(of: typed) { asksForAnswer = false } //Typing answers it, without waiting out its time
            .onAppear {
                if let draft = vm.draftProfile, !draft.prompt1.response.isEmpty { prompt = draft.prompt1 }
            }
    }

    //The arrow's action and the keyboard's ›. Only the key gets here with the answer too short: the arrow refuses that itself
    private func next() {
        guard isValid else { return keyRefusals += 1 }
        vm.saveAndNextStep(kp: \.prompt1, to: prompt)
    }
}

struct EditPrompt: View {
    //Injected
    @Bindable var vm: EditProfileViewModel
    let promptIndex: Int
    let onDone: () -> Void //Back to the Edit Profile list: the container's own back tap

    //Local view state
    @State private var showEmptyAlert: Bool = false

    private var key: UserProfile.Field {
        [.prompt1, .prompt2, .prompt3] [promptIndex]
    }
    private var keyPath: WritableKeyPath<UserProfile, PromptResponse> {
        [\UserProfile.prompt1, \UserProfile.prompt2, \UserProfile.prompt3] [promptIndex]
    }
    var prompt: Binding<PromptResponse> {
        Binding {vm.draft[keyPath: keyPath]} set: {
            vm.setPrompt(key, keyPath, to: $0)
        }
    }
    
    //Only Prompt 1 can't be left empty: it is the one sign-up asks for
    private var isInvalid: Bool {
        promptIndex == 0 && prompt.wrappedValue.response.isEmpty
    }

    //The keyboard's Done. Asked of the draft at the press, not of the back button's guard: that still holds the
    //answer from a keystroke earlier, when the Return itself was in the text and an empty prompt did not read as empty
    private func done() {
        if isInvalid { showEmptyAlert = true } else { onDone() }
    }

    var body: some View {
        PromptGeneric(prompt: prompt, promptIndex: promptIndex, arrivesWithKeyboard: true, onDone: done)
            .checkBeforePop(invalid: isInvalid, triggerAlert: $showEmptyAlert)
            .customAlertCard(
                isPresented: $showEmptyAlert,
                title: "Error",
                message: "You can't leave this prompt empty",
                okTitle: "OK",
                offset: -84,
                onOK: {showEmptyAlert.toggle()}
            )
    }
}

struct PromptGeneric: View {
    //Injected
    @Binding var prompt: PromptResponse
    let promptIndex: Int
    var title: String? = nil //In place of "Prompt 1", "Prompt 2"…
    var warning: String? = nil //Under the title, while there is one
    var arrivesWithKeyboard = false //Pushed with its keyboard already on it, which the field then sees to itself: see KeyboardPush.swift
    var onDone: (() -> Void)? = nil //What the keyboard's Done does in place of closing the keyboard
    var onNext: (() -> Void)? = nil //Set, as in onboarding, the key is a gray › that runs this, and no Done

    //Local view state
    @FocusState var isFocused: Bool
    @State private var showPrompts = false
    @State private var hasOpenedPicker = false //From then on a change of prompt is a pick, and blurs in: the first, random one cuts
    private let maxChars = 110
    private let promptTitle: [String] = ["Prompt 1", "Prompt 2", "Prompt 3"]

    private static let pickedSwap = Animation.smooth(duration: 0.15) //Small delay so I see the edit.

    private var prompts: [String] {
        let p = Prompts.instance
        return [p.prompts1, p.prompts2, p.prompts3] [promptIndex]
    }

    var body: some View {
        VStack(spacing: Spacing.titleGap) {
            SignUpTitle(text: title ?? promptTitle[promptIndex], warning: warning)
            VStack(spacing: Spacing.xl) {
                selector
                textEditor
            }
        }
        .onAppear {
            if !arrivesWithKeyboard { isFocused = true }
            if prompt.prompt.isEmpty {prompt.prompt = prompts.randomElement() ?? "My Ideal Date"}
        }
        .padding(.top, Spacing.lg)
        .padding(.horizontal, Spacing.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fullScreenCover(isPresented: $showPrompts) {
            SelectPrompt(isPresented: $showPrompts, prompts: prompts, userPrompt: $prompt)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.appCanvas.ignoresSafeArea()) //A bare color stops at the keyboard, and white shows round its corners
    }
}

extension PromptGeneric {

    //ZStack + .animation(value:) are the stable ancestor the .id swap transitions inside: the old prompt blurs out as
    //the new one blurs in, chevron and all. Only a pick animates: `hasOpenedPicker` is set as the picker opens, so the
    //one write before it (the first, random prompt) cuts
    private var selector: some View {
        ZStack(alignment: .leading) {
            Text("\(Text(prompt.prompt))\(chevronGap)\(chevron)")
                .font(.body(16))
                .lineSpacing(8)
                .modifier(ChevronSwivel(isUp: $showPrompts))
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(prompt.prompt)
                .transition(.blurReplace)
        }
        .animation(hasOpenedPicker ? Self.pickedSwap : nil, value: prompt.prompt)
        .contentShape(Rectangle())
        .shrinkPress {
            hasOpenedPicker = true
            showPrompts.toggle()
        }
    }

    private var chevron: Text {
        Text(Image(systemName: "chevron.down"))
            .font(.body(16, .bold))
            .foregroundStyle(.accent)
            //Geometry: a symbol on a line centres on SF's cap height, 1pt above the centre of ModernEra's line — which
            //is where the HStack centred it
            .baselineOffset(-1)
            .customAttribute(ChevronMark())
    }

    private var chevronGap: Text {
        Text(verbatim: "\u{00A0}").kerning(Spacing.lg - 4 - 4.5)
    }
    
    private var textEditor: some View {
        PromptInput(text: $prompt.response, isFocused: $isFocused, isPrompt: true, arrivesWithKeyboard: arrivesWithKeyboard, onDone: onDone, onNext: onNext)
    }
}

//Marks the chevron in the prompt's line, for `ChevronTurn` to find
private struct ChevronMark: TextAttribute {}

//Swivels the chevron up as the picker opens, quickly: the picker is over the row in about the same 0.2s. Down is a cut, made
//while the picker still covers it. It reads the binding itself, so the old prompt, blurring out after a pick, turns down too
private struct ChevronSwivel: ViewModifier {
    @Binding var isUp: Bool

    func body(content: Content) -> some View {
        content
            .textRenderer(ChevronTurn(degrees: isUp ? 180 : 0))
            .animation(isUp ? .toggle : nil, value: isUp)
    }
}

//Draws the line as it stands, with the chevron turned about its own centre. The chevron is part of the text, so it wraps
//with the last word, and a rotationEffect could only turn the whole line
private struct ChevronTurn: TextRenderer {
    var degrees: Double

    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for run in layout.flatMap({ $0 }) {
            guard run[ChevronMark.self] != nil else {
                context.draw(run)
                continue
            }
            let bounds = run.typographicBounds.rect
            var turned = context
            turned.translateBy(x: bounds.midX, y: bounds.midY)
            turned.rotate(by: .degrees(degrees))
            turned.translateBy(x: -bounds.midX, y: -bounds.midY)
            turned.draw(run)
        }
    }
}

struct PromptInput: View {
    
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    
    let isPrompt: Bool
    var isLookingFor: Bool = false
    var arrivesWithKeyboard = false //With `isPrompt`
    var onDone: (() -> Void)? = nil //What Return does in place of closing the keyboard
    var onNext: (() -> Void)? = nil //Set, Return is a gray › that runs this, and no Done

    //Local view state
    @State private var floorHeight: CGFloat = 0 //`floorLines` of this field's own type, measured — see `floorTwin`

    private var isIdealMeetup: Bool { !isPrompt && !isLookingFor }
    private var floorLines: Int { isLookingFor ? 2 : 5 }
    private var floorProbe: String { Array(repeating: "x", count: floorLines).joined(separator: "\n") }
    private static let probeWidth: CGFloat = 100 //Geometry: room for the probe's one-letter lines, no more

    private var textInset: (horizontal: CGFloat, vertical: CGFloat) {
        isLookingFor ? (horizontal: Spacing.md, vertical: 19.5) : (horizontal: 22, vertical: Spacing.lg)
    }

    var placeholderText: String { isPrompt ? "Type your response here" : isLookingFor ? "Describe the kind of thing you want" : "Explain in a bit more detail what sort of thing you would like to do..."}
    var cornerRadius: CGFloat { isPrompt ? CornerRadius.xl : CornerRadius.md }
    var maxChars: Int { isPrompt || isLookingFor ? 110 : 200 }
    //The prompts' fixed box. Nothing here sizes the growing field — that holds at `floorLines`
    private static let promptHeight: CGFloat = 120
    private static let promptLineLimit = 3
    
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            editor
                .background(isLookingFor ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: cornerRadius))
                .lineSpacing(8)
                .font(.body(17, .medium))
                .focused(isFocused)
                .submitLabel(onNext == nil ? .done : .next)
                .onChange(of: text) { oldValue, newValue in
                    if newValue.contains(where: \.isNewline) {
                        if newValue.filter({ !$0.isNewline }) == oldValue { //Return, reading Done: closes the keyboard, or does what the screen asked
                            text = oldValue
                            if let action = onNext ?? onDone { action() } else { isFocused.wrappedValue = false } //Leaving, the keyboard stays up: the pop slides it out with the screen
                        } else {
                            text = String(newValue.withoutLineBreaks.prefix(maxChars)) //Pasted or dictated
                            if isReturnAfterCorrection(oldValue, newValue) { onNext?() } //…or the key itself, which fixed the last word on its way
                        }
                    } else if newValue.count > maxChars {
                        text = String(newValue.prefix(maxChars))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    let remaining = max(0, maxChars - (text.count))
                    if remaining <= 25 {
                        Text("\(remaining)")
                            .font(.body(14))
                            .foregroundStyle(Color.warningYellow)
                            .padding(.trailing, Spacing.sm)
                            .padding(.bottom, Spacing.sm)
                    }
                }
            
            
            if text.isEmpty {
                Text(placeholderText)
                    .font(.body(17, isIdealMeetup ? .italic : .medium)) //Ideal Meetup's hint is a two-line sentence: italic sets it apart from typed text
                    .lineSpacing(isIdealMeetup ? 8 : 0) //…and it takes the typed text's own line spacing, so its lines sit where typed ones will
                    .foregroundStyle(Color.textPlaceholder)
                    .padding(.horizontal, textInset.horizontal) //Geometry: on the field's own text — see `textInset`
                    .padding(.vertical, textInset.vertical)
                    .allowsHitTesting(false)
            }
        }
        .stroke(cornerRadius, lineWidth: 0.5)
    }

    //The key that accepts a correction ("teh" → "the") writes the word and the break as one edit. It takes a word to correct:
    //a paste that ends in a break, into an empty field or after a space, is not the key
    private func isReturnAfterCorrection(_ old: String, _ new: String) -> Bool {
        guard let last = old.last, !last.isWhitespace else { return false }
        return new.last?.isNewline == true && new.filter(\.isNewline).count == 1
    }

    //The prompts keep the box they have: a fixed four-ish lines that scrolls. Ideal Meetup's and Looking
    //For's grow — they stand at `floorLines` (five, two) and take a line at a time as the text wraps past them
    @ViewBuilder
    private var editor: some View {
        if isPrompt {
            promptField
                .frame(maxWidth: .infinity)
                .frame(height: Self.promptHeight)
                .customScrollFade(height: Spacing.lg, color: .appCanvas, edge: .top, curve: .even)
                .customScrollFade(height: Spacing.lg, color: .appCanvas, edge: .bottom, curve: .even)
                .lineLimit(Self.promptLineLimit)
        } else {
            TextField("", text: $text, axis: .vertical)
                .textClipDisabled() //ModernEra's accents and descenders overhang its clip: see TextClipDisabler
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(minHeight: floorHeight, alignment: .top) //The floor sits on the TEXT, so the insets below are clear of it
                .padding(.horizontal, textInset.horizontal)
                .padding(.vertical, textInset.vertical)
                .background(alignment: .topLeading) { floorTwin }
                .contentShape(Rectangle())
                .onTapGesture { isFocused.wrappedValue = true }

        }
    }

    @ViewBuilder
    private var promptField: some View {
        if arrivesWithKeyboard {
            KeyboardPushField(placeholderText, text: $text, font: .body(17, .medium), paragraph: .init(lineSpacing: 8, inset: 16))
        } else {
            TextEditor(text: $text)
                .contentMargins(16)
                .scrollContentBackground(.hidden)
        }
    }

    //The same field at `floorLines`, hidden: the height the box holds at when the text is shorter. Its
    //lines never wrap, so a fixed narrow width gives the same answer as the real one — and is typeset
    //once instead of on every keystroke
    private var floorTwin: some View {
        TextField("", text: .constant(floorProbe), axis: .vertical)
            .font(.body(17, .medium))
            .lineSpacing(8)
            .frame(width: Self.probeWidth)
            .fixedSize(horizontal: false, vertical: true)
            .getHeight($floorHeight)
            .hidden()
    }
}

// MARK: - Unclipped text

private extension View {
    func textClipDisabled() -> some View {
        background(TextClipDisabler())
    }
}

//Finds the text view it sits exactly under and turns its clip off. Fails safe: a field SwiftUI stops hosting in a
//UITextView is left as it was
private struct TextClipDisabler: UIViewRepresentable {

    final class Marker: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            DispatchQueue.main.async { [weak self] in self?.disableClip() } //Once SwiftUI has placed the text view too
        }

        private func disableClip() {
            guard let window else { return }
            let frame = convert(bounds, to: window)

            func find(in view: UIView) -> UITextView? {
                if let textView = view as? UITextView {
                    let own = textView.convert(textView.bounds, to: window)
                    if abs(own.minX - frame.minX) < 1, abs(own.minY - frame.minY) < 1, abs(own.width - frame.width) < 1 { return textView }
                }
                //A plain loop: `lazy.compactMap(…).first` evaluates the match twice, doubling the search at every level down
                for subview in view.subviews { if let textView = find(in: subview) { return textView } }
                return nil
            }
            sequence(first: self as UIView, next: \.superview).lazy.compactMap(find(in:)).first?.clipsToBounds = false
        }
    }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        return marker
    }

    func updateUIView(_ uiView: Marker, context: Context) {}
}

