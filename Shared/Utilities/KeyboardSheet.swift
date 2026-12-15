//
//  KeyboardSheet.swift
//  Scoop
//
//  Created by Art Ostin on 15/12/2026.
//

import SwiftUI
import UIKit

//What a keyboard and the sheet it is on do to each other: the keyboard closing with its sheet, dropping as the sheet is pulled
//down, and rising with it. The field itself is `InstantKeyboardField`, in InstantKeyboard.swift

// MARK: - InstantKeyboard.dismiss(isFocused:isDismissing:): closing the keyboard with its sheet

extension InstantKeyboard {
    /// Prevents an overlap observer from restoring focus while its sheet closes,
    /// then dismisses the current first responder immediately.
    static func dismiss(
        isFocused: Binding<Bool>,
        isDismissing: Binding<Bool>
    ) {
        isDismissing.wrappedValue = true
        isFocused.wrappedValue = false
        dismiss()
    }
}

// MARK: - .sheetKeyboardOverlap: the keyboard against a dragged sheet

private struct SheetKeyboardOverlapAnchors {
    var target: Anchor<CGRect>?
    var bottomBar: Anchor<CGRect>?
}

private struct SheetKeyboardOverlapAnchorsKey: PreferenceKey {
    static var defaultValue = SheetKeyboardOverlapAnchors()

    static func reduce(
        value: inout SheetKeyboardOverlapAnchors,
        nextValue: () -> SheetKeyboardOverlapAnchors
    ) {
        let nextValue = nextValue()
        value.target = nextValue.target ?? value.target
        value.bottomBar = nextValue.bottomBar ?? value.bottomBar
    }
}

extension View {
    /// Marks the field whose bottom edge must stay above the sheet's bottom bar.
    func sheetKeyboardOverlapTarget() -> some View {
        anchorPreference(
            key: SheetKeyboardOverlapAnchorsKey.self,
            value: .bounds
        ) { anchor in
            SheetKeyboardOverlapAnchors(target: anchor)
        }
    }

    /// Dismisses the keyboard if an interactive sheet drag would move the
    /// bottom bar over the marked target, then restores it if the drag reverses.
    /// Mark one descendant with `sheetKeyboardOverlapTarget()` first. The top
    /// edge of `bottomBar` is the collision boundary.
    ///
    /// `isFocused` must be the same `Binding<Bool>` passed to the actual input.
    /// Reset `isDismissing` to `false` when presenting, and call
    /// `InstantKeyboard.dismiss(isFocused:isDismissing:)` before closing.
    func sheetKeyboardOverlap<BottomBar: View>(
        isFocused: Binding<Bool>,
        isDismissing: Binding<Bool>,
        @ViewBuilder bottomBar: () -> BottomBar
    ) -> some View {
        safeAreaInset(edge: .bottom) {
            bottomBar()
                .anchorPreference(
                    key: SheetKeyboardOverlapAnchorsKey.self,
                    value: .bounds
                ) { anchor in
                    SheetKeyboardOverlapAnchors(bottomBar: anchor)
                }
        }
        .overlayPreferenceValue(SheetKeyboardOverlapAnchorsKey.self) { anchors in
            GeometryReader { geometry in
                if let target = anchors.target,
                   let bottomBar = anchors.bottomBar {
                    SheetKeyboardOverlapObserver(
                        textFieldBottom: geometry[target].maxY,
                        buttonTop: geometry[bottomBar].minY,
                        isFocused: isFocused,
                        isDismissing: isDismissing
                    )
                    .frame(width: 1, height: 1)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct SheetKeyboardOverlapObserver: UIViewRepresentable {

    let textFieldBottom: CGFloat
    let buttonTop: CGFloat
    @Binding var isFocused: Bool
    @Binding var isDismissing: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(
            textFieldBottom: textFieldBottom,
            buttonTop: buttonTop,
            isFocused: $isFocused,
            isDismissing: $isDismissing
        )
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.onMoveToWindow = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(to: view)
        }
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        context.coordinator.update(
            textFieldBottom: textFieldBottom,
            buttonTop: buttonTop,
            isFocused: $isFocused,
            isDismissing: $isDismissing
        )
        context.coordinator.attach(to: view)
    }

    static func dismantleUIView(_ view: ProbeView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    final class ProbeView: UIView {
        var onMoveToWindow: ((ProbeView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onMoveToWindow?(self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        private struct Reference {
            let contactOffset: CGFloat
            let anchorY: CGFloat
        }

        private static let dismissalHysteresis: CGFloat = 2

        private var textFieldBottom: CGFloat
        private var buttonTop: CGFloat
        private var isFocused: Binding<Bool>
        private var isDismissing: Binding<Bool>
        private weak var probe: ProbeView?
        private var observingPan: UIPanGestureRecognizer?
        private var displayLink: CADisplayLink?
        private var reference: Reference?
        private var lastAnchorY: CGFloat?
        private var stableFrames = 0
        private var restoreConfirmationFrames = 0
        private var panIsActive = false
        private var hiddenByDrag = false
        private var isTornDown = false

        init(
            textFieldBottom: CGFloat,
            buttonTop: CGFloat,
            isFocused: Binding<Bool>,
            isDismissing: Binding<Bool>
        ) {
            self.textFieldBottom = textFieldBottom
            self.buttonTop = buttonTop
            self.isFocused = isFocused
            self.isDismissing = isDismissing
            super.init()
        }

        deinit {
            displayLink?.invalidate()
        }

        func update(
            textFieldBottom: CGFloat,
            buttonTop: CGFloat,
            isFocused: Binding<Bool>,
            isDismissing: Binding<Bool>
        ) {
            self.textFieldBottom = textFieldBottom
            self.buttonTop = buttonTop
            self.isFocused = isFocused
            self.isDismissing = isDismissing

            if displayLink == nil,
               isFocused.wrappedValue,
               !hiddenByDrag,
               let reference {
                let restingAnchorY = currentAnchorY() ?? reference.anchorY
                if let updatedReference = makeReference(anchorY: restingAnchorY) {
                    self.reference = updatedReference
                }
            }

            if isDismissing.wrappedValue {
                hiddenByDrag = false
                restoreConfirmationFrames = 0
                stopDisplayLink()
            } else if reference == nil {
                startDisplayLink()
            }
        }

        func attach(to probe: ProbeView) {
            self.probe = probe
            guard !isTornDown, let window = probe.window else { return }

            installPanIfNeeded(on: window)
            if reference == nil {
                startDisplayLink()
            }
        }

        func tearDown() {
            isTornDown = true
            restoreConfirmationFrames = 0
            stopDisplayLink()
            if let observingPan {
                observingPan.view?.removeGestureRecognizer(observingPan)
            }
            observingPan = nil
            probe?.onMoveToWindow = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func windowPanned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began:
                panIsActive = true
                restoreConfirmationFrames = 0
                prepareReferenceForNewDrag()
                startDisplayLink()
            case .changed:
                panIsActive = true
                startDisplayLink()
            case .ended, .cancelled, .failed:
                panIsActive = false
                startDisplayLink()
            default:
                break
            }
        }

        @objc private func updateForSheetPosition() {
            guard !isDismissing.wrappedValue else {
                hiddenByDrag = false
                restoreConfirmationFrames = 0
                stopDisplayLink()
                return
            }
            guard let anchorY = currentAnchorY() else {
                stopDisplayLink()
                return
            }

            if reference == nil {
                captureReferenceIfStable(at: anchorY)
                return
            }
            guard let reference else { return }

            let sheetOffset = anchorY - reference.anchorY

            if isFocused.wrappedValue,
               sheetOffset > reference.contactOffset + Self.dismissalHysteresis {
                hiddenByDrag = true
                restoreConfirmationFrames = 0
                isFocused.wrappedValue = false
                probe?.window?.endEditing(true)
            } else if hiddenByDrag, sheetOffset <= reference.contactOffset {
                restoreConfirmationFrames += 1
                if (panIsActive || restoreConfirmationFrames >= 3),
                   !isTornDown,
                   !isDismissing.wrappedValue,
                   probe?.window != nil {
                    restoreConfirmationFrames = 0
                    hiddenByDrag = false
                    isFocused.wrappedValue = true
                }
            } else if hiddenByDrag {
                restoreConfirmationFrames = 0
            }

            if !panIsActive, abs(sheetOffset) < 0.25, !hiddenByDrag {
                if let updatedReference = makeReference(anchorY: anchorY) {
                    self.reference = updatedReference
                }
                stopDisplayLink()
            }
        }

        private func captureReferenceIfStable(at anchorY: CGFloat) {
            guard !panIsActive,
                  isFocused.wrappedValue,
                  let newReference = makeReference(anchorY: anchorY) else { return }

            if let lastAnchorY, abs(anchorY - lastAnchorY) < 0.1 {
                stableFrames += 1
            } else {
                stableFrames = 0
            }
            lastAnchorY = anchorY
            guard stableFrames >= 3 else { return }

            reference = newReference
            stableFrames = 0
            stopDisplayLink()
        }

        private func prepareReferenceForNewDrag() {
            guard isFocused.wrappedValue,
                  !hiddenByDrag else { return }
            let restingAnchorY = reference?.anchorY ?? currentAnchorY()
            guard let restingAnchorY,
                  let newReference = makeReference(anchorY: restingAnchorY) else { return }

            reference = newReference
        }

        private var currentContactOffset: CGFloat? {
            guard textFieldBottom > 0, buttonTop > 0 else { return nil }
            return max(buttonTop - textFieldBottom, 0)
        }

        private func makeReference(anchorY: CGFloat) -> Reference? {
            guard let contactOffset = currentContactOffset else { return nil }
            return Reference(
                contactOffset: contactOffset,
                anchorY: anchorY
            )
        }

        private func currentAnchorY() -> CGFloat? {
            guard let probe, let window = probe.window else { return nil }

            if let source = probe.layer.presentation(),
               let destination = window.layer.presentation() {
                return source.convert(source.bounds, to: destination).minY
            }
            return probe.layer.convert(probe.layer.bounds, to: window.layer).minY
        }

        private func installPanIfNeeded(on window: UIWindow) {
            guard observingPan?.view !== window else { return }
            if let observingPan {
                observingPan.view?.removeGestureRecognizer(observingPan)
            }

            let pan = UIPanGestureRecognizer(target: self, action: #selector(windowPanned))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            window.addGestureRecognizer(pan)
            observingPan = pan
        }

        private func startDisplayLink() {
            guard !isTornDown, displayLink == nil else { return }
            let displayLink = CADisplayLink(
                target: self,
                selector: #selector(updateForSheetPosition)
            )
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60) //The confirmation and stability counts are 60Hz frames
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
            updateForSheetPosition()
        }

        private func stopDisplayLink() {
            displayLink?.invalidate()
            displayLink = nil
        }
    }
}

// MARK: - .keyboardWithSheet(): a TextField's keyboard rising with its sheet

extension View {
    /// The keyboard comes up WITH the sheet. Put this on a SwiftUI text field shown on a sheet:
    ///
    ///     TextField("Name", text: $name)
    ///         .keyboardWithSheet()
    ///
    /// A `TextField` focused through `@FocusState` from `onAppear` only gets its keyboard once the sheet has landed,
    /// and asking that field itself any earlier changed nothing on device (11 Dec 2026). A UIKit field of the app's
    /// own does get it as the sheet starts: `InstantKeyboardField`, on the McGill Email sheet. So a stand-in of that
    /// kind, unseen and of no size, takes the keyboard as the sheet enters the window and hands it to the real field
    /// once the sheet has landed, or the moment SwiftUI focuses the field itself. It is one keyboard throughout: the
    /// stand-in copies the field's keyboard settings, and whatever is typed before the hand-over is passed on. It
    /// offers no suggestions of its own, so none flash in and go on a field that has autocorrection off.
    ///
    /// `text` is what the field holds as the sheet opens. The stand-in holds the same, so the keyboard rises as it will
    /// stand for the field: lowercase keys after a word already there, not capitals that drop once the field takes over.
    ///
    /// The field keeps its own focus request (`@FocusState` from `onAppear`).
    @ViewBuilder
    func keyboardWithSheet(_ isOn: Bool = true, text: String = "") -> some View {
        if isOn {
            background(KeyboardWithSheet(text: text).frame(width: 0, height: 0)) //No size: nothing of the stand-in is seen or touched
        } else {
            self //No stand-in at all
        }
    }
}

//Sits behind the field it is declared on. Takes the keyboard as their sheet enters the window, and gives it to the field
private struct KeyboardWithSheet: UIViewRepresentable {

    //Injected
    let text: String //The field's text as the sheet opens. Read once, as the stand-in is made: what is typed after that is the field's own

    func makeUIView(context: Context) -> StandInField {
        let field = StandInField()
        field.text = text
        field.seed = text
        field.textColor = .clear
        field.tintColor = .clear
        field.isAccessibilityElement = false
        field.autocorrectionType = .no //Its bar stays empty while it holds the keyboard: see `mirror`
        field.inlinePredictionType = .no
        return field
    }

    func updateUIView(_ field: StandInField, context: Context) {}

    final class StandInField: UITextField {
        private static let turns = 8 //Runloop turns the real field is looked for: it is mounted with this one, or a pass after
        private static let takes = 10 //Tries at the keyboard, 50ms apart, as `InstantTextView.attemptFocus`
        private static let handOvers = 20 //Tries at giving it to the real field, 50ms apart
        private static let landing: TimeInterval = 0.6 //A sheet's rise, when no transition is there to say it has ended

        var seed = "" //The real field's own text, which this one was given to hold: the keyboard reads its capitals off what is before the caret
        private var hasBegun = false
        private var visit = 0 //Advances when the hand-over is done or the sheet leaves: whatever is still pending finds nothing to do
        private var observers: [NSObjectProtocol] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !hasBegun else { return }
            hasBegun = true
            let ticket = visit
            DispatchQueue.main.async { [weak self] in //A turn on, as InstantTextView asks
                self?.summon(ticket: ticket, search: 0)
            }
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil {
                finish()
                if isFirstResponder { resignFirstResponder() }
            }
            super.willMove(toWindow: newWindow)
        }

        //The real field is given a few turns to be there, so that the keyboard asked for is its keyboard
        private func summon(ticket: Int, search: Int) {
            guard ticket == visit, window != nil else { return }
            let field = realField()
            guard field?.isFirstResponder != true else { return } //It has the keyboard already
            if field == nil, search < Self.turns {
                DispatchQueue.main.async { [weak self] in self?.summon(ticket: ticket, search: search + 1) }
                return
            }
            if let field = field as? UITextField { mirror(field) }
            take(ticket: ticket, triesLeft: Self.takes)
        }

        private func take(ticket: Int, triesLeft: Int) {
            guard ticket == visit, window != nil, realField()?.isFirstResponder != true else { return }
            var isComing = false
            UIView.performWithoutAnimation { isComing = becomeFirstResponder() }
            guard isComing else {
                guard triesLeft > 0 else { return } //Nothing is lost: SwiftUI focuses the field when it always did
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.take(ticket: ticket, triesLeft: triesLeft - 1) }
                return
            }
            observers = [
                NotificationCenter.default.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: nil) { [weak self] note in
                    let began = note.object as? UIView
                    MainActor.assumeIsolated { self?.passOn(to: began) } //SwiftUI focused the field itself
                }
            ]
            handOverOnceLanded(ticket: ticket)
        }

        //The field is given the keyboard when the sheet has stopped: no earlier, as a field asked mid-rise did not keep it
        private func handOverOnceLanded(ticket: Int) {
            if let coordinator = (screen?.next as? UIViewController)?.transitionCoordinator, coordinator.isAnimated {
                let isFollowing = coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                    DispatchQueue.main.async { self?.handOver(ticket: ticket, attempt: 0) } //A turn after the rise has ended
                }
                if isFollowing { return }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.landing) { [weak self] in
                self?.handOver(ticket: ticket, attempt: 0)
            }
        }

        private func handOver(ticket: Int, attempt: Int) {
            guard ticket == visit, isFirstResponder else { return } //SwiftUI focused the field first, or the sheet has gone
            if let field = realField(), field.becomeFirstResponder() {
                return passOn(to: field)
            }
            guard attempt < Self.handOvers else { //The field never took it: no keyboard is better than one that types into nothing
                finish()
                resignFirstResponder()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.handOver(ticket: ticket, attempt: attempt + 1) }
        }

        //The real field has the keyboard: what was typed into the stand-in meanwhile goes into it, and the stand-in is done.
        //Both began with the same text and a caret at its end, so what goes over is only the difference: the letters deleted
        //off that end here, then the letters added
        private func passOn(to field: UIView?) {
            guard let field, field !== self else { return }
            if let input = field as? UIKeyInput {
                let held = text ?? ""
                let kept = held.commonPrefix(with: seed)
                for _ in 0..<max(seed.count - kept.count, 0) { input.deleteBackward() }
                let typed = String(held.dropFirst(kept.count))
                if !typed.isEmpty { input.insertText(typed) }
            }
            text = nil
            seed = "" //A second call, from the notification or the hand-over, finds nothing to pass
            finish()
        }

        private func finish() {
            visit &+= 1
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        //The same keyboard as the field's, so nothing about it changes when the field takes it over. All but its suggestions:
        //with autocorrection copied here the stand-in still offered "I / The / I'm" for the half second it held the keyboard,
        //and they faded as the field (autocorrection off) took over (device, 11 Dec 2026). So the stand-in never offers any.
        //A bar that fills in at the hand-over reads as the keyboard settling; one that empties reads as a fault
        private func mirror(_ field: UITextField) {
            keyboardType = field.keyboardType
            keyboardAppearance = field.keyboardAppearance
            returnKeyType = field.returnKeyType
            enablesReturnKeyAutomatically = field.enablesReturnKeyAutomatically
            autocapitalizationType = field.autocapitalizationType
            spellCheckingType = field.spellCheckingType
            smartQuotesType = field.smartQuotesType
            smartDashesType = field.smartDashesType
            smartInsertDeleteType = field.smartInsertDeleteType
            textContentType = field.textContentType
            isSecureTextEntry = field.isSecureTextEntry
        }

        //The sheet's own view: the first one up from here that a view controller owns
        private var screen: UIView? {
            sequence(first: self as UIView, next: \.superview).first(where: { $0.next is UIViewController })
        }

        //The field this stand-in is declared on: the sheet's only other text input, or of several the nearest
        private func realField() -> UIView? {
            guard let screen else { return nil }
            var inputs: [UIView] = []
            func collect(from view: UIView) {
                if view !== self, (view is UITextField || (view as? UITextView)?.isEditable == true) { inputs.append(view) }
                for subview in view.subviews { collect(from: subview) }
            }
            collect(from: screen)
            guard inputs.count > 1 else { return inputs.first }
            let own = convert(bounds, to: screen)
            func gap(to view: UIView) -> CGFloat {
                let frame = view.convert(view.bounds, to: screen)
                return hypot(frame.midX - own.midX, frame.midY - own.midY)
            }
            return inputs.min { gap(to: $0) < gap(to: $1) }
        }
    }
}
