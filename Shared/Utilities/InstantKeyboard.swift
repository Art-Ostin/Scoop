//
//  InstantKeyboard.swift
//  Scoop
//
//  Created by Art Ostin on 20/07/2026.
//

import SwiftUI
import UIKit



// MARK: - InstantKeyboard.dismiss: closing the keyboard

enum InstantKeyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

// MARK: - InstantKeyboardField: a field that summons its own keyboard

/// A multi-line text view that summons the keyboard by itself — declare and
/// lay it out exactly like TextEditor:
///
///     InstantKeyboardField(text: $query)
///         .frame(height: 200)
///         .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.black) }
///
/// Like TextEditor it fills whatever frame you give it, wraps text from the
/// top-leading corner, and scrolls when the text outgrows the frame.
struct InstantKeyboardField: UIViewRepresentable {
    @Binding var text: String
    var textLimit: Int = 130
    var allowsNewlines: Bool = true //false: Return reads Done and closes the keyboard, and pasted line breaks read as spaces
    var placeholder: String? = nil
    var placeholderLineSpacing: CGFloat = 6
    var placeholderFont: UIFont = .body(18, .regular)
    var placeholderColor: UIColor = .placeholderText
    /// UIKit font applied to the underlying text view.
    var font: UIFont = .preferredFont(forTextStyle: .body)
    var lineSpacing: CGFloat = 7
    var kerning: CGFloat = 0.4
    var scrollEnabledAfterLineCount: Int? = nil
    var textContainerInset: UIEdgeInsets? = nil
    var isFocused: Binding<Bool>? = nil
    var autocapitalization: UITextAutocapitalizationType = .sentences //A text view's own default. SwiftUI's `.textInputAutocapitalization` does not reach a UIKit field
    var autocorrection: UITextAutocorrectionType = .default //`.no` for a name or an address: a correction capitalises what was typed. `.disableAutocorrection` does not reach it either
    var onReturn: (() -> Void)? = nil //With `allowsNewlines` false: Return runs this in place of closing the keyboard

    final class InstantTextView: UITextView {
        var hasAutoFocused = false
        var wantsFocus = true
        private var focusRequest = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !hasAutoFocused, wantsFocus else { return }
            hasAutoFocused = true

            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.wantsFocus else { return }
                UIView.performWithoutAnimation {
                    self.becomeFirstResponder()
                }
            }
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil {
                cancelFocus()
            }
            super.willMove(toWindow: newWindow)
        }

        func cancelFocus() {
            focusRequest &+= 1
            wantsFocus = false
            if isFirstResponder {
                resignFirstResponder()
            }
        }

        func applyControlledFocus() {
            focusRequest &+= 1
            let request = focusRequest

            if wantsFocus {
                attemptFocus(request: request, remainingAttempts: 10)
            } else if isFirstResponder {
                resignFirstResponder()
            }
        }

        private func attemptFocus(request: Int, remainingAttempts: Int) {
            guard request == focusRequest,
                  wantsFocus,
                  window != nil,
                  !isFirstResponder else { return }

            guard !becomeFirstResponder(), remainingAttempts > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.attemptFocus(
                    request: request,
                    remainingAttempts: remainingAttempts - 1
                )
            }
        }
    }

    func makeUIView(context: Context) -> InstantTextView {
        let view = InstantTextView()
        view.wantsFocus = isFocused?.wrappedValue ?? true
        view.text = text
        view.font = font
        applyTextStyle(to: view)
        applyTextContainerInset(to: view)
        applyKeyboardTraits(to: view)
        view.adjustsFontForContentSizeCategory = true
        view.alwaysBounceVertical = false
        // Keep UITextView scrolling enabled for stable intrinsic sizing and wrapping.
        // Gate only its pan gesture when a line threshold is configured.
        view.isScrollEnabled = true
        view.panGestureRecognizer.isEnabled = scrollEnabledAfterLineCount == nil
        // Transparent like TextEditor, so external .background(...) shows.
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        context.coordinator.configurePlaceholder(
            in: view,
            text: placeholder,
            lineSpacing: placeholderLineSpacing,
            font: placeholderFont,
            color: placeholderColor
        )
        context.coordinator.updatePlaceholderVisibility(in: view)
        scheduleScrollUpdate(for: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: InstantTextView, context: Context) {
        // Only push the binding value in when it actually changed elsewhere —
        // reassigning while the user types would jump the cursor to the end.
        if view.text != text {
            view.text = text
        }
        if view.font != font {
            view.font = font
        }
        applyTextStyle(to: view)
        applyTextContainerInset(to: view)
        applyKeyboardTraits(to: view)
        context.coordinator.textLimit = textLimit
        context.coordinator.allowsNewlines = allowsNewlines
        context.coordinator.isFocused = isFocused
        context.coordinator.onReturn = onReturn
        context.coordinator.scrollEnabledAfterLineCount = scrollEnabledAfterLineCount
        context.coordinator.configurePlaceholder(
            in: view,
            text: placeholder,
            lineSpacing: placeholderLineSpacing,
            font: placeholderFont,
            color: placeholderColor
        )
        context.coordinator.updatePlaceholderVisibility(in: view)
        scheduleScrollUpdate(for: view, coordinator: context.coordinator)
        updateFocus(of: view)
    }

    static func dismantleUIView(_ view: InstantTextView, coordinator: Coordinator) {
        view.cancelFocus()
        view.delegate = nil
    }

    private func scheduleScrollUpdate(for view: InstantTextView, coordinator: Coordinator) {
        DispatchQueue.main.async { [weak view] in
            guard let view else { return }
            coordinator.updateScrollGesture(in: view)
        }
    }

    private func updateFocus(of view: InstantTextView) {
        guard let shouldFocus = isFocused?.wrappedValue else { return }
        view.wantsFocus = shouldFocus
        guard view.window != nil, view.isFirstResponder != shouldFocus else { return }

        DispatchQueue.main.async { [weak view] in
            guard let view, view.wantsFocus == shouldFocus else { return }
            view.applyControlledFocus()
        }
    }

    private func applyTextContainerInset(to view: InstantTextView) {
        if let textContainerInset {
            view.textContainerInset = textContainerInset
            view.textContainer.lineFragmentPadding = 0
        } else {
            var inset = view.textContainerInset
            inset.top = Spacing.lg - 2
            inset.bottom = Spacing.lg - 2
            view.textContainerInset = inset
        }
    }

    //Without line breaks Return has nothing to insert, so it reads Done. The keyboard reads the key, its capitals and
    //its corrections as it rises: a change while it is up needs a reload
    private func applyKeyboardTraits(to view: InstantTextView) {
        let returnKey: UIReturnKeyType = allowsNewlines ? .default : .done
        guard view.returnKeyType != returnKey || view.autocapitalizationType != autocapitalization
                || view.autocorrectionType != autocorrection else { return }
        view.returnKeyType = returnKey
        view.autocapitalizationType = autocapitalization
        view.autocorrectionType = autocorrection
        if view.isFirstResponder { view.reloadInputViews() }
    }

    private func applyTextStyle(to view: InstantTextView) {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .kern: kerning
        ]

        var typingAttributes = view.typingAttributes
        typingAttributes.merge(attributes) { _, new in new }
        view.typingAttributes = typingAttributes

        guard view.textStorage.length > 0 else { return }
        view.textStorage.addAttributes(
            attributes,
            range: NSRange(location: 0, length: view.textStorage.length)
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            textLimit: textLimit,
            allowsNewlines: allowsNewlines,
            scrollEnabledAfterLineCount: scrollEnabledAfterLineCount,
            isFocused: isFocused
        )
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let text: Binding<String>
        var textLimit: Int
        var allowsNewlines: Bool
        var scrollEnabledAfterLineCount: Int?
        var isFocused: Binding<Bool>?
        var onReturn: (() -> Void)?
        private var placeholderLabel: UILabel?

        init(
            text: Binding<String>,
            textLimit: Int,
            allowsNewlines: Bool,
            scrollEnabledAfterLineCount: Int?,
            isFocused: Binding<Bool>?
        ) {
            self.text = text
            self.textLimit = textLimit
            self.allowsNewlines = allowsNewlines
            self.scrollEnabledAfterLineCount = scrollEnabledAfterLineCount
            self.isFocused = isFocused
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText replacement: String
        ) -> Bool {
            if !allowsNewlines, replacement == "\n" { //Return, reading Done: runs the field's own action, or closes the keyboard
                if let onReturn { onReturn(); return false }
                isFocused?.wrappedValue = false //The binding first: `updateFocus` raises the keyboard again while it still wants focus
                textView.resignFirstResponder()
                return false
            }
            let currentText = textView.text ?? ""
            guard let stringRange = Range(range, in: currentText) else { return false }
            var updatedText = currentText.replacingCharacters(
                in: stringRange,
                with: replacement
            )
            let limit = max(0, textLimit)
            let hasLineBreaks = !allowsNewlines && updatedText.contains(where: \.isNewline) //Pasted or dictated
            if hasLineBreaks { updatedText = updatedText.withoutLineBreaks }

            guard hasLineBreaks || updatedText.count > limit else { return true }

            let limitedText = String(updatedText.prefix(limit))
            textView.text = limitedText
            text.wrappedValue = limitedText
            updatePlaceholderVisibility(in: textView)
            updateScrollGesture(in: textView)
            return false
        }

        func textViewDidChange(_ textView: UITextView) {
            let newText: String = allowsNewlines ? textView.text : textView.text.withoutLineBreaks //Any break that got past the check above
            let limitedText = String(newText.prefix(max(0, textLimit)))
            if textView.text != limitedText {
                textView.text = limitedText
            }
            text.wrappedValue = limitedText
            updatePlaceholderVisibility(in: textView)
            updateScrollGesture(in: textView)
        }

        //A tap back in after Return closed the keyboard: the binding follows, or `updateFocus` would close it again
        func textViewDidBeginEditing(_ textView: UITextView) {
            if isFocused?.wrappedValue == false { isFocused?.wrappedValue = true }
        }

        func updateScrollGesture(in textView: UITextView) {
            guard let scrollEnabledAfterLineCount else {
                textView.panGestureRecognizer.isEnabled = true
                return
            }

            let shouldScroll = renderedLineCount(in: textView) > max(0, scrollEnabledAfterLineCount)
            let wasScrollEnabled = textView.panGestureRecognizer.isEnabled
            textView.panGestureRecognizer.isEnabled = shouldScroll

            if shouldScroll, !wasScrollEnabled {
                textView.scrollRangeToVisible(textView.selectedRange)
            } else if !shouldScroll {
                textView.setContentOffset(.zero, animated: false)
            }
        }

        private func renderedLineCount(in textView: UITextView) -> Int {
            let layoutManager = textView.layoutManager
            let glyphRange = layoutManager.glyphRange(for: textView.textContainer)
            guard glyphRange.length > 0 else { return 0 }

            var lineCount = 0
            layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { _, _, _, _, _ in
                lineCount += 1
            }

            // A trailing newline creates an empty line that has no glyph fragment.
            if textView.text.hasSuffix("\n") { lineCount += 1 }
            return lineCount
        }

        func configurePlaceholder(
            in textView: UITextView,
            text: String?,
            lineSpacing: CGFloat,
            font: UIFont,
            color: UIColor
        ) {
            guard let text, !text.isEmpty else {
                placeholderLabel?.removeFromSuperview()
                placeholderLabel = nil
                return
            }

            let label = placeholderLabel ?? UILabel()
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineSpacing = lineSpacing
            label.attributedText = NSAttributedString(
                string: text,
                attributes: [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: paragraphStyle
                ]
            )
            label.numberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.isUserInteractionEnabled = false

            guard placeholderLabel == nil else { return }

            label.translatesAutoresizingMaskIntoConstraints = false
            textView.addSubview(label)

            let horizontalInset = textView.textContainerInset.left
                + textView.textContainerInset.right
                + textView.textContainer.lineFragmentPadding * 2

            NSLayoutConstraint.activate([
                label.topAnchor.constraint(
                    equalTo: textView.topAnchor,
                    constant: textView.textContainerInset.top
                ),
                label.leadingAnchor.constraint(
                    equalTo: textView.leadingAnchor,
                    constant: textView.textContainerInset.left
                        + textView.textContainer.lineFragmentPadding
                ),
                label.widthAnchor.constraint(
                    equalTo: textView.widthAnchor,
                    constant: -horizontalInset
                )
            ])
            placeholderLabel = label
        }

        func updatePlaceholderVisibility(in textView: UITextView) {
            placeholderLabel?.isHidden = !textView.text.isEmpty
        }
    }
}

extension InstantKeyboardField {
    init(
        text: Binding<String?>,
        textLimit: Int = 130,
        allowsNewlines: Bool = true,
        placeholder: String? = nil,
        placeholderLineSpacing: CGFloat = 6,
        placeholderFont: UIFont = .body(18, .regular),
        placeholderColor: UIColor = .placeholderText,
        font: UIFont = .preferredFont(forTextStyle: .body),
        lineSpacing: CGFloat? = nil,
        kerning: CGFloat? = nil,
        scrollEnabledAfterLineCount: Int? = nil,
        textContainerInset: UIEdgeInsets? = nil,
        isFocused: Binding<Bool>? = nil
    ) {
        self.init(
            text: Binding<String>( //Typed: left to infer, it can read as `String?` and this init calls itself forever
                get: { text.wrappedValue ?? "" },
                set: { text.wrappedValue = $0 }
            ),
            textLimit: textLimit,
            allowsNewlines: allowsNewlines,
            placeholder: placeholder,
            placeholderLineSpacing: placeholderLineSpacing,
            placeholderFont: placeholderFont,
            placeholderColor: placeholderColor,
            font: font,
            textContainerInset: textContainerInset,
            isFocused: isFocused
        )
        if let lineSpacing { self.lineSpacing = lineSpacing }
        if let kerning { self.kerning = kerning }
        self.scrollEnabledAfterLineCount = scrollEnabledAfterLineCount
    }

    func font(_ font: UIFont) -> Self {
        var field = self
        field.font = font
        return field
    }
}

// MARK: - .keyboardPrewarmed(): the session's first keyboard, built ahead

extension View {
    /// Builds the system keyboard invisibly the first time this view is on
    /// screen, so the session's first real keyboard appears instantly and
    /// fully styled. Worn once, at the app's root.
    func keyboardPrewarmed() -> some View {
        background(KeyboardPrewarmer().frame(width: 0, height: 0))
    }
}

/// The system keyboard is built lazily on the session's first
/// becomeFirstResponder, which makes that first presentation slow and
/// briefly unstyled. Becoming and immediately resigning first responder —
/// without animation — pays that one-time cost invisibly up front.
private struct KeyboardPrewarmer: UIViewRepresentable {
    final class PrewarmField: UITextField {
        var hasPrewarmed = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !hasPrewarmed else { return }
            hasPrewarmed = true
            UIView.performWithoutAnimation {
                becomeFirstResponder()
                resignFirstResponder()
            }
        }
    }

    func makeUIView(context: Context) -> PrewarmField { PrewarmField() }
    func updateUIView(_ uiView: PrewarmField, context: Context) {}
}

// MARK: - KeyboardSettleGate: waiting out a keyboard's arrival

/// Runs an action once the main thread is drawing again after a keyboard's arrival — two consecutive
/// display-link intervals under `smoothGap` — or `cap` after arming, whichever comes first.
///
/// An animation started in the commit that summons the keyboard keeps its clock running through the
/// keyboard's build: the session's first focus after a cold launch stalls the main thread for a few
/// hundred milliseconds (simulator, prewarm on: a 172ms frame, then a 184ms one), and a 0.25s swap
/// spent inside that lands as a hard cut. The owner cancels whenever something supersedes the action,
/// and the action still re-reads live state when it runs.
///
///     @State private var gate = KeyboardSettleGate()
///     gate.arm { withAnimation(.transition) { … } }
///     .onDisappear { gate.cancel() }
///
/// `smoothTicks: 0` fires on the first tick the link delivers instead: the first frame the app can draw
/// after the focus commit, however long that commit blocked. For a MOTION that has to leave with the
/// keyboard (the respond card's ride), where waiting out two more frames would read as the card
/// following the keyboard rather than rising with it; a blur swap wants the full settle.
final class KeyboardSettleGate {

    private static let smoothGap: CFTimeInterval = 0.05 //Three 60Hz frames: anything slower is still the keyboard's build
    private static let cap: CFTimeInterval = 0.8 //Past the worst first-focus frame measured (367ms, a freshly booted simulator)

    private let smoothTicksNeeded: Int //Consecutive on-time intervals before the action runs; none runs it on the first tick
    private var link: CADisplayLink?
    private var action: (() -> Void)?
    private var armedAt: CFTimeInterval = 0
    private var lastTick: CFTimeInterval = 0
    private var smoothTicks = 0

    init(smoothTicks: Int = 2) {
        smoothTicksNeeded = smoothTicks
    }

    func arm(_ action: @escaping () -> Void) {
        cancel()
        self.action = action
        armedAt = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60) //The settle is counted in 60Hz frames: a ProMotion link would halve it
        l.add(to: .main, forMode: .common) //A finger tracking a scroll must not park it
        link = l
    }

    /// Drops a pending action. Fire, cap and cancel all invalidate the link, which is what breaks its
    /// hold on the gate.
    func cancel() {
        link?.invalidate()
        link = nil
        action = nil
        lastTick = 0
        smoothTicks = 0
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime() //When the callback actually ran: what a stall delays
        let previous = lastTick
        lastTick = now
        if smoothTicksNeeded > 0 {
            guard previous > 0 else { return } //The first tick only starts the clock
            smoothTicks = now - previous < Self.smoothGap ? smoothTicks + 1 : 0
        }
        guard smoothTicks >= smoothTicksNeeded || now - armedAt > Self.cap else { return }
        let action = action
        cancel() //Before the call: an action that re-arms finds a clean gate
        action?()
    }
}
