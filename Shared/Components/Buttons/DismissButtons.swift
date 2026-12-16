//
//  DismissButtons.swift
//  Scoop
//
//  Created by Art Ostin on 16/03/2026.
//

import SwiftUI

enum DismissType {
    case back, cross
    var symbolName: String { self == .cross ? "xmark" : "chevron.left" }
}

private extension Image {
    /// Shared size/weight for the toolbar dismiss & close glyphs, so the two can't drift.
    func dismissGlyphStyle() -> some View { font(.icon(14)) }
}

///Dismiss Button when Toolbar is available
struct DismissToolbarItem: ToolbarContent {
    @Environment(\.dismiss) private var dismiss
    
    let type: DismissType
    var isLeading: Bool = true
    var isDisabled: Bool = false

    var body: some ToolbarContent {
        ToolbarItem(placement: isLeading ? .topBarLeading : .topBarTrailing) {
            Button(action: dismiss.callAsFunction) {
                Image(systemName: type.symbolName)
                    .dismissGlyphStyle()
            }
            .disabled(isDisabled)
        }
    }
}

///Dismiss Button when toolbar unavailable
struct DismissButton: View {
    @Environment(\.dismiss) private var dismiss
    let type: DismissType
    var action: (() -> Void)? = nil //A screen that leaves its own way (a slide it drives itself) closes through this
    var wearsToolbarGlyph = false //Standing where a toolbar's dismiss would: its glyph at that size

    var body: some View {
        ScoopButton(shape: Circle(), size: .large, action: { if let action { action() } else { dismiss() } }) {
            if wearsToolbarGlyph {
                Image(systemName: type.symbolName)
                    .dismissGlyphStyle()
            } else {
                Image(systemName: type.symbolName)
            }
        }
    }
}

/// A pushed screen's veto over the back button its container owns. The flow's leading slot
/// holds ONE lens (see `EditProfileContainer.leadingAction`), so a screen that can refuse to
/// be left publishes its check here rather than drawing a second chevron the lens would cover.
private struct PopGuardKey: EnvironmentKey {
    static let defaultValue: Binding<(() -> Bool)?> = .constant(nil)
}

extension EnvironmentValues {
    /// Written by the pushed screen, read by the container's back button. `nil` = nothing to ask.
    var popGuard: Binding<(() -> Bool)?> {
        get { self[PopGuardKey.self] }
        set { self[PopGuardKey.self] = newValue }
    }
}

/// Refuses the pop while `invalid`, raising the screen's own alert instead — and commits on the way
/// out, at the tap, so the list behind is already current before the pop begins.
struct CheckBeforePop: ViewModifier {
    let invalid: Bool
    @Binding var triggerAlert: Bool
    /// Run when the pop is ALLOWED, before it happens. `onDisappear` is a transition too late: the
    /// screen behind renders its old values for the whole slide and then snaps.
    let onPop: (() -> Void)?

    @Environment(\.popGuard) private var popGuard

    func body(content: Content) -> some View {
        content
            //Rewritten on every change: the closure has to answer with the validity at TAP time,
            //not the one captured when the screen appeared.
            .onChange(of: invalid, initial: true) {
                popGuard.wrappedValue = {
                    guard invalid else { onPop?(); return true }
                    triggerAlert = true
                    return false
                }
            }
            .onDisappear { popGuard.wrappedValue = nil }
    }
}

extension View {
    func checkBeforePop(invalid: Bool, triggerAlert: Binding<Bool>, onPop: (() -> Void)? = nil) -> some View {
        modifier(CheckBeforePop(invalid: invalid, triggerAlert: triggerAlert, onPop: onPop))
    }


    func commitBeforePop(_ commit: @escaping () -> Void) -> some View {
        modifier(CheckBeforePop(invalid: false, triggerAlert: .constant(false), onPop: commit))
    }
}

//MARK: - Edge swipe back

extension View {
    /// Gives a pushed screen back the leading-edge swipe that hiding its back button takes away.
    /// `canPop` is asked as the swipe begins; false refuses it. All the UIKit is in `EdgeSwipeBack`.
    func edgeSwipeBack(canPop: @escaping () -> Bool = { true }) -> some View {
        background(EdgeSwipeBack(canPop: canPop))
    }
}

/// SwiftUI's stack is a UINavigationController. Its edge-swipe recognizer asks a delegate whether to
/// begin, and the system's delegate refuses on a screen with no back button. While that screen is up
/// and still, this controller answers instead; it hands the system's back as the screen starts to leave.
private struct EdgeSwipeBack: UIViewControllerRepresentable {
    let canPop: () -> Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.canPop = canPop }
    static func dismantleUIViewController(_ controller: Controller, coordinator: Coordinator) {
        controller.handBack() //A net: a recognizer left with no delegate begins at the root too
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var canPop: () -> Bool = { true }
        private weak var edgeSwipe: UIGestureRecognizer?
        private var systemDelegate: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) { //The push has landed
            super.viewDidAppear(animated)
            takeOver()
        }

        override func viewWillDisappear(_ animated: Bool) { //A pop or push is starting: no swipe may begin during one
            super.viewWillDisappear(animated)
            handBack()
        }

        private func takeOver() {
            guard let swipe = navigationController?.interactivePopGestureRecognizer, swipe.delegate !== self else { return }
            edgeSwipe = swipe
            systemDelegate = swipe.delegate
            swipe.delegate = self
        }

        func handBack() {
            guard let swipe = edgeSwipe, swipe.delegate === self else { return }
            swipe.delegate = systemDelegate
            edgeSwipe = nil
            systemDelegate = nil
        }

        //Only with a screen to go back to: a swipe that begins at the root wedges the stack
        func gestureRecognizerShouldBegin(_ swipe: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1 && canPop()
        }

        //A pager takes any sideways drag first, so it waits for this one to fail: at once, for a drag that isn't from the edge
        func gestureRecognizer(_ swipe: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return scroll.contentSize.width > scroll.bounds.width
        }
    }
}

