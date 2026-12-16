//
//  KeyboardPush.swift
//  Scoop
//
//  Created by Art Ostin on 15/12/2026.
//

import SwiftUI
import UIKit

//A keyboard that is part of its screen: it slides in with a push and out on the way back as the title does, live and in its
//final colour all the way.
//
//UIKit won't do this by itself. It parks a keyboard asked for during a push off screen and slides a picture of it in instead:
//late, on a curve of its own, and dark, as a picture can't hold the keyboard's glass. The live one is swapped in after the
//landing. So the order is turned round here, and nothing about the keyboard changes while a push runs:
//  1. The row keeps the finger's lift from the List until the keyboard is up, parked one screen to the side
//  2. The List then pushes as it always does, and the field that raised the keyboard is moved onto the new screen. It is the
//     only field there is: a keyboard that changes hands during a push has UIKit start its picture again
//  3. What the keyboard's window shows is lent to the new screen until it has landed, as a subview. Moving the window along
//     instead never matched: the screen and a window are drawn on different clocks. Back is the same in reverse, from iOS 27.2
//
//    NavigationLink(value: route) { … }
//        .keyboardPushRow(text: name) //The List row
//
//    KeyboardPushField("Type your name", text: $name, font: .body(24)) //The pushed screen's field, in place of a TextField
//
//    Editor()
//        .keyboardPushPage() //On the whole pushed screen: the keyboard slides in over all of it
//
//Before iOS 26, or where the keyboard can't be reached, the screen slides in alone and the keyboard comes up once it has landed.

// MARK: - The row that pushes

/// Which keyboard a screen opens on. Its key is drawn before the screen is there, so the row has to know it too: `doneLine` for
/// a field with an `onReturn`, whose key is a ✓.
enum KeyboardPushKind { case line, doneLine, paragraph }

extension View {
    /// On a List row that pushes a screen with a `KeyboardPushField`. `text` is what the field will open on, as the keyboard
    /// reads its capitals off it. Nil leaves the row as it is. `kind` as the field's own.
    @ViewBuilder
    func keyboardPushRow(text: String?, kind: KeyboardPushKind = .line) -> some View {
        if let text {
            background(KeyboardPushRow(text: text, kind: kind))
                .instantPressDelivery() //A List that holds a touch back hands it over with its lift, past the hold below
        } else {
            self
        }
    }

    /// On a pushed screen with a `KeyboardPushField` somewhere in it: where the keyboard stands while the two slide. Over
    /// everything, as what is drawn after the field would cover it, and a scroll view round the field would clip it.
    func keyboardPushPage() -> some View {
        overlay { KeyboardPushPage().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct KeyboardPushPage: UIViewRepresentable {

    final class Dock: UIView {}

    func makeUIView(context: Context) -> Dock {
        let dock = Dock()
        dock.isUserInteractionEnabled = false
        return dock
    }

    func updateUIView(_ dock: Dock, context: Context) {}
}

private struct KeyboardPushRow: UIViewRepresentable {

    let text: String
    let kind: KeyboardPushKind

    final class Marker: UIView {
        let hold = LiftHold()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            hold.letGo()
            hold.view?.removeGestureRecognizer(hold)
            guard window != nil else { return }
            var view = superview
            while let current = view, !(current is UICollectionViewCell) { view = current.superview }
            view?.addGestureRecognizer(hold) //On the cell: a gesture on the row's own content stops a List row pushing
            warmUpOnceStill(after: 1)
        }

        //It takes the main thread for a moment: only over a list at rest
        private func warmUpOnceStill(after delay: TimeInterval) {
            guard KeyboardPush.shared.isCold else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let window, let list = hold.list else { return }
                guard !list.isTracking, !list.isDecelerating, !hold.isListSliding else { return warmUpOnceStill(after: 0.1) }
                KeyboardPush.shared.warmUp(text: hold.text, kind: hold.kind, in: window)
            }
        }
    }

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Marker, context: Context) {
        view.hold.text = text
        view.hold.kind = kind
    }
}

//A double tap that never comes. UIKit keeps a lift from the List for as long as a second tap could follow, 0.35s, and hands it
//over the moment this fails: the row stays pressed until then, and the push is its own
private final class LiftHold: UITapGestureRecognizer {

    var text = ""
    var kind = KeyboardPushKind.line
    var list: UIScrollView? { view?.superview as? UIScrollView }
    var isListSliding: Bool { //A push or a pop is running
        let screen = sequence(first: list as UIResponder?, next: { $0?.next }).first { $0 is UIViewController } as? UIViewController
        return screen?.transitionCoordinator != nil
    }
    //Lit, the row is going to push. A scroll puts it out, and a touch that only stopped one never lit it
    private var isRowLit: Bool { (view as? UICollectionViewCell)?.isHighlighted == true }
    private weak var heldList: UIScrollView?

    init() {
        super.init(target: nil, action: nil)
        numberOfTapsRequired = 2
    }

    //A finger that stays will push too, and UIKit keeps no lift past a press of 1.5s: the keyboard comes up ahead of it
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        perform(#selector(raise), with: nil, afterDelay: 0.5, inModes: [.common])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard state == .possible else { return }
        guard isRowLit, let list else { return state = .failed }
        heldList = list
        list.isUserInteractionEnabled = false //Deaf to a second tap, which would push twice
        raise()
    }

    @objc private func raise() {
        guard state == .possible, isRowLit, let window = view?.window else { return }
        KeyboardPush.shared.raise(text: text, kind: kind, in: window, isMidSlide: isListSliding) { [weak self] in
            guard let self, letGo(), state == .possible else { return }
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        if letGo() { KeyboardPush.shared.stopWaiting() }
        KeyboardPush.shared.lowerUnlessClaimed(onceFreeOf: list)
    }

    /// False when no lift was held.
    @discardableResult
    func letGo() -> Bool {
        guard let heldList else { return false }
        heldList.isUserInteractionEnabled = true
        self.heldList = nil
        return true
    }

    //Not even by the List's scroll: a tap that slides a little starts one as it lifts, and still pushes
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

// MARK: - The pushed screen's field

/// A text field that arrives with its keyboard. One line shrinks and reads as a `TextField` does, a paragraph wraps and scrolls
/// as a `TextEditor` does. Either takes whatever height it is given: frame it.
struct KeyboardPushField: UIViewControllerRepresentable {

    /// Lines that wrap. The placeholder is then only read out: draw it over the field, as over a `TextEditor`. Return goes into
    /// the text, for the screen to take out again.
    struct Paragraph {
        let lineSpacing: CGFloat
        let inset: CGFloat
    }

    private let placeholder: String
    @Binding private var text: String
    private let font: UIFont
    private let paragraph: Paragraph?
    private let takesFocus: Bool
    private let onReturn: (() -> Void)?

    /// - Parameters:
    ///   - takesFocus: false for the fields of a screen that don't have the keyboard. Moving it moves the keyboard.
    ///   - onReturn: one line only. What Return, then a ✓, does in place of closing the keyboard. The row's `kind` is `doneLine`.
    init(_ placeholder: String, text: Binding<String>, font: UIFont, paragraph: Paragraph? = nil, takesFocus: Bool = true,
         onReturn: (() -> Void)? = nil) {
        self.placeholder = placeholder
        _text = text
        self.font = font
        self.paragraph = paragraph
        self.takesFocus = takesFocus
        self.onReturn = onReturn
    }

    func makeUIViewController(context: Context) -> Controller {
        Controller(placeholder: placeholder, font: font, paragraph: paragraph, text: text, takesFocus: takesFocus,
                   kind: paragraph != nil ? .paragraph : onReturn != nil ? .doneLine : .line)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onEdit = { text = $0 }
        controller.onReturn = onReturn
        controller.show(text)
        controller.takesFocus = takesFocus
    }

    final class Controller: UIViewController, UITextFieldDelegate, UITextViewDelegate {

        var onEdit: ((String) -> Void)?
        var onReturn: (() -> Void)?
        var takesFocus: Bool {
            didSet { if takesFocus, !oldValue, hasLanded { takeKeyboard() } }
        }
        private let placeholder: String
        private let font: UIFont
        private let paragraph: Paragraph?
        private let kind: KeyboardPushKind
        private var text: String
        private var field: PushedField?
        private weak var shown: UIView? //The field, or the picture of it that leaves with the screen
        private var isFocusDue = false
        private var hasLanded = false

        init(placeholder: String, font: UIFont, paragraph: Paragraph?, text: String, takesFocus: Bool, kind: KeyboardPushKind) {
            self.placeholder = placeholder
            self.font = font
            self.paragraph = paragraph
            self.text = text
            self.takesFocus = takesFocus
            self.kind = kind
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        func show(_ text: String) {
            self.text = text
            guard let field, field.superview === view, field.words != text else { return } //Gone once this screen leaves: the next may have it by then
            field.words = text //A change from elsewhere: writing back what was typed moves the caret
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            guard field == nil else { return } //Back from a swipe that was let go
            let raised = takesFocus ? KeyboardPush.shared.claimField(for: self, kind: kind) : nil
            let field = raised ?? KeyboardPush.makeField(text: text, kind: kind)
            dress(field)
            self.field = field
            fill(with: field)
            show(text)
            isFocusDue = raised == nil
        }

        private func dress(_ field: PushedField) {
            let scaled = UIFontMetrics(forTextStyle: .body).scaledFont(for: font) //Follows Dynamic Type, as `Font.custom` does
            field.accessibilityLabel = placeholder
            if let field = field as? UITextField {
                field.font = scaled
                field.minimumFontSize = scaled.pointSize / 2
                field.placeholder = placeholder
                field.delegate = self
                field.addTarget(self, action: #selector(edited), for: .editingChanged)
            } else if let field = field as? UITextView, let paragraph {
                let style = NSMutableParagraphStyle()
                style.lineSpacing = paragraph.lineSpacing
                field.typingAttributes = [.font: scaled, .paragraphStyle: style, .foregroundColor: UIColor.label]
                field.words = field.words //In that style
                field.contentInset = UIEdgeInsets(top: paragraph.inset, left: paragraph.inset, bottom: paragraph.inset, right: paragraph.inset)
                field.alwaysBounceVertical = true
                field.delegate = self
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            hasLanded = true
            if isFocusDue, takesFocus { field?.becomeFirstResponder() } //Not during the push, or UIKit slides its picture in
            isFocusDue = false
        }

        //The way back, by a tap or under a finger
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let field, transitionCoordinator?.viewController(forKey: .to)?.parent is UINavigationController, //Not a cover coming up over it
                  let picture = field.snapshotView(afterScreenUpdates: false),
                  KeyboardPush.shared.slideOut(field, from: self, ifStopped: { [weak self] in self?.fill(with: field) })
            else { return }
            fill(with: picture) //The words stay on the screen as it leaves
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            shown?.frame = view.bounds
        }

        //From another of the screen's fields. UIKit shows a field's capitals as the keyboard arrives and only then reads its
        //words, a flash of them before a word already begun: so they are off while it changes hands, and back for what is typed
        private func takeKeyboard() {
            guard let line = field as? UITextField, line.hasText else { field?.becomeFirstResponder(); return }
            let capitals = line.autocapitalizationType
            line.autocapitalizationType = .none
            line.becomeFirstResponder()
            line.autocapitalizationType = capitals
            line.reloadInputViews() //Read again now, or an emptied field stays in lowercase
        }

        private func fill(with new: UIView) {
            if shown?.superview === view { shown?.removeFromSuperview() }
            new.alpha = 1
            new.frame = view.bounds
            view.addSubview(new)
            shown = new
        }

        @objc private func edited(_ field: UIView) {
            guard let field = field as? PushedField, field.superview === view else { return } //Another screen's by now
            onEdit?(field.words)
        }

        func textViewDidChange(_ field: UITextView) { edited(field) }

        func textFieldShouldReturn(_ field: UITextField) -> Bool { //Return closes the keyboard, as in a TextField, or does what the screen asked
            if let onReturn { onReturn() } else { field.resignFirstResponder() } //Leaving, the keyboard stays up: the pop slides it out with the screen
            return false
        }
    }
}

//The two kinds, as far as the keyboard cares
private protocol PushedField: UIView {
    var words: String { get set }
    var kind: KeyboardPushKind { get }
}

extension UITextField: PushedField {
    fileprivate var words: String {
        get { text ?? "" }
        set { text = newValue }
    }
    fileprivate var kind: KeyboardPushKind { returnKeyType == .done ? .doneLine : .line }
}

extension UITextView: PushedField {
    fileprivate var words: String {
        get { text }
        set { //Setting `text` drops the line spacing, and setting it styled drops what is typed next
            let style = typingAttributes
            attributedText = NSAttributedString(string: newValue, attributes: style)
            typingAttributes = style
        }
    }
    fileprivate var kind: KeyboardPushKind { .paragraph }
}

// MARK: - The keyboard

@MainActor
private final class KeyboardPush {

    static let shared = KeyboardPush()

    private(set) var isCold = true //None seen yet. This is made with the first such row, and knows of none before
    private var isOutOfReach = false //The last one came without its window, drawn by the system outside the app, or not in time: never, with a hardware keyboard
    private weak var window: UIWindow? //The keyboard's own
    private var isParked = false //What that window shows stands a screen to the side
    private var isRising = false //Asked for, and not up yet
    private var field: PushedField? //Has the keyboard, and is on no screen
    private var isAwaited = false //That field is for a screen still to come, not from one that is leaving
    private weak var seated: PushedField? //The last one given to a screen
    private var whenUp: (() -> Void)?
    private var lent: (content: UIView, window: UIWindow, edges: [NSLayoutConstraint])? //What the window shows, while a screen has it
    private var loans = 0 //Goes up with every new taker: what an earlier one left for later finds it changed, and does nothing

    //A push that cross-fades carries nothing in. Not tried before iOS 26, nor on an iPad
    private var canSlide: Bool {
        guard #available(iOS 26.0, *), !isOutOfReach else { return false }
        return UIDevice.current.userInterfaceIdiom == .phone && !UIAccessibility.prefersCrossFadeTransitions
    }

    //UIKit announces the keyboard's window as it does every other, and what it shows moves like any view: nothing private is called
    private init() {
        observe(UIWindow.didBecomeVisibleNotification) { push, note in
            guard let window = note.object as? UIWindow, NSStringFromClass(type(of: window)).hasSuffix("RemoteKeyboardWindow") else { return }
            push.window = window
            if push.isRising { push.park() } //Before it has drawn a frame
        }
        observe(UIWindow.didBecomeHiddenNotification) { push, note in
            if note.object as? UIWindow === push.window, push.field == nil { push.putBack() }
        }
        observe(UIResponder.keyboardWillShowNotification) { push, _ in push.keyboardWillShow() }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (KeyboardPush, Notification) -> Void) {
        _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [self] note in
            MainActor.assumeIsolated { action(self, note) }
        }
    }

    //The keyboard reads its keys off the field as it comes up, so they are set here
    static func makeField(text: String, kind: KeyboardPushKind) -> PushedField {
        if kind == .paragraph {
            let field = UITextView()
            field.words = text
            field.returnKeyType = .done
            field.adjustsFontForContentSizeCategory = true
            field.backgroundColor = .clear
            return field
        }
        let field = UITextField()
        field.text = text
        field.autocorrectionType = .no
        if kind == .doneLine { field.returnKeyType = .done }
        field.adjustsFontForContentSizeCategory = true
        field.adjustsFontSizeToFitWidth = true
        return field
    }

    // MARK: Raising it out of sight

    /// The session's first keyboard takes three times as long as the next, even after `keyboardPrewarmed()`, which is over before
    /// one comes up. So one comes and goes out of sight ahead of the first tap.
    func warmUp(text: String, kind: KeyboardPushKind, in appWindow: UIWindow) {
        guard isCold, canSlide, field == nil, !UIAccessibility.isVoiceOverRunning else { return } //VoiceOver would read it out
        isCold = false
        raise(text: text, kind: kind, in: appWindow) { [self] in field.map { lower($0) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self, weak field] in
            if let field, self.field === field { stopWaiting() } //None comes with a hardware keyboard, and the first tap is not to wait for it
        }
    }

    /// Brings the keyboard up one screen to the side, for a field that is on no screen yet. `whenUp` always runs: once it stands
    /// there, or as soon as it won't.
    func raise(text: String, kind: KeyboardPushKind, in appWindow: UIWindow, isMidSlide: Bool = false, whenUp: @escaping () -> Void) {
        guard canSlide, !isMidSlide || field?.isFirstResponder == true else { return whenUp() } //Asked for during a push or a pop, it comes as UIKit's picture
        if let field, field.isFirstResponder, field.kind != kind { return whenUp() } //Up for the other kind, and about to go down
        self.whenUp = whenUp
        isAwaited = true
        if field?.isFirstResponder == true { //Asked for already, by the warm-up or a finger that stayed, or still leaving with the last visit's screen
            loans += 1 //That screen no longer puts it away
            if !isRising { release() }
            return
        }
        field?.removeFromSuperview()
        let field = Self.makeField(text: text, kind: kind)
        self.field = field
        isRising = true
        setAside(field, in: appWindow)
        if window?.isHidden == false { park() } //Still going down from the last visit
        if !field.becomeFirstResponder() { stopWaiting() }
    }

    private func keyboardWillShow() {
        isCold = false
        isOutOfReach = window == nil
        guard isRising else {
            if field?.isFirstResponder != true, seated?.isFirstResponder != true { putBack() } //Another field's keyboard
            return
        }
        isRising = false
        DispatchQueue.main.async { [self] in //UIKit has begun the rise by then, and it ends here
            window?.subviews.forEach(endAnimations)
            if isOutOfReach { field.map { lower($0) } } //It is coming up over the List
            release()
        }
    }

    private func endAnimations(in view: UIView) {
        view.layer.removeAllAnimations()
        view.subviews.forEach(endAnimations)
    }

    /// Gives up on a keyboard that hasn't come, so the List gets its lift. Later taps don't wait either, until one is seen again.
    func stopWaiting() {
        if isRising {
            isRising = false
            isOutOfReach = true
            unpark()
        }
        release()
    }

    private func release() {
        let whenUp = whenUp
        self.whenUp = nil
        whenUp?()
    }

    /// Puts the keyboard away when no screen comes for it: the finger slid off the row, or only stopped the list.
    func lowerUnlessClaimed(onceFreeOf list: UIScrollView?) {
        guard isAwaited, let field else { return }
        let loan = loans
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self, weak list] in
            guard self.field === field, loan == loans else { return } //A screen has it, or another tap
            if list?.isTracking == true { lowerUnlessClaimed(onceFreeOf: list) } else { lower(field) }
        }
    }

    private func lower(_ field: PushedField) {
        self.field = nil
        if field.isFirstResponder {
            park()
            takeBack()
            field.resignFirstResponder() //It goes down out of sight, and the window is unparked as it hides
        } else {
            putBack() //Another field has the keyboard by now
        }
        field.removeFromSuperview()
    }

    private func setAside(_ field: PushedField, in appWindow: UIWindow) {
        field.alpha = 0
        appWindow.addSubview(field) //Moving a field keeps its keyboard up. Passing it to another field takes UIKit 0.1s
    }

    private func park() { place(at: window?.bounds.width ?? 0) }
    private func unpark() { place(at: 0) }

    //What the window shows is moved, not the window, whose frame and transform are UIKit's
    private func place(at x: CGFloat) {
        guard let layer = window?.layer else { return }
        isParked = x != 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = CATransform3DMakeTranslation(x, 0, 0)
        CATransaction.commit()
    }

    //All as UIKit had it: what the window shows is in it, and no longer aside
    private func putBack() {
        takeBack()
        unpark()
    }

    // MARK: Lending it to the screen

    /// The field a row has raised, for the screen it pushed, which slides in with the keyboard on it. Nil when none was.
    func claimField(for screen: UIViewController, kind: KeyboardPushKind) -> PushedField? {
        guard let field, field.kind == kind else { return nil }
        self.field = nil
        seated = field
        if isParked || lent != nil, !lend(to: screen, comingIn: true, until: { [self] _ in takeBack() }) { takeBack() }
        unpark() //Nothing is left in the window, or no push is there to slide with
        return field
    }

    /// Sends the keyboard out on a screen that is leaving. False when there is none to send, and before iOS 27.2: its window lets
    /// go of it a frame ahead of the screen showing it, and it would blink.
    func slideOut(_ field: PushedField, from screen: UIViewController, ifStopped: @escaping () -> Void) -> Bool {
        guard #available(iOS 27.2, *), canSlide, field.isFirstResponder, let appWindow = field.window, window?.isHidden == false,
              lend(to: screen, comingIn: false, until: { [self] isStopped in
                  guard isStopped else { return lower(field) }
                  self.field = nil
                  takeBack()
                  ifStopped()
              })
        else { return false }
        self.field = field
        isAwaited = false
        setAside(field, in: appWindow) //Off the screen before UIKit looks there for a keyboard to take down
        return true
    }

    /// Puts what the keyboard's window shows on `screen`, which is sliding, until it has stopped. False when it can't be.
    private func lend(to screen: UIViewController, comingIn: Bool, until: @escaping (_ isStopped: Bool) -> Void) -> Bool {
        guard let transition = screen.transitionCoordinator, transition.isAnimated,
              let page = transition.viewController(forKey: comingIn ? .to : .from)?.view else { return false }
        if lent == nil, let window, let content = window.rootViewController?.view {
            lent = (content, window, window.constraints.filter { $0.firstItem === content || $0.secondItem === content })
        }
        guard let content = lent?.content, let dock = dock(in: page) else { return false }
        if content.superview !== dock {
            UIView.performWithoutAnimation {
                dock.addSubview(content) //SwiftUI takes no views on the page's own
                NSLayoutConstraint.activate([
                    content.topAnchor.constraint(equalTo: page.topAnchor), content.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                    content.bottomAnchor.constraint(equalTo: page.bottomAnchor), content.trailingAnchor.constraint(equalTo: page.trailingAnchor)
                ])
                page.layoutIfNeeded()
            }
        }
        loans += 1
        let loan = loans
        let isOn = transition.animate(alongsideTransition: nil) { [self] context in
            let isStopped = context.isCancelled
            let end = { [self] in if loan == loans { until(isStopped) } }
            if !comingIn, !isStopped {
                end() //Away before the next screen is laid out, which would make room for it
            } else {
                DispatchQueue.main.async(execute: end) //A way back asked for during the push begins as that ends, in the same turn, and is a loan of its own
            }
        }
        if !isOn { takeBack() }
        return isOn
    }

    private func dock(in view: UIView) -> UIView? {
        if view is KeyboardPushPage.Dock { return view }
        for subview in view.subviews { if let dock = dock(in: subview) { return dock } }
        return nil
    }

    private func takeBack() {
        guard let lent else { return }
        self.lent = nil
        UIView.performWithoutAnimation {
            lent.window.insertSubview(lent.content, at: 0)
            NSLayoutConstraint.activate(lent.edges)
            lent.window.layoutIfNeeded()
        }
    }
}
