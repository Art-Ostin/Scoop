//
//  SelectPrompt.swift
//  Scoop
//
//  Created by Art Ostin on 28/10/2025.
//

import SwiftUI

struct SelectPrompt: View {

    //Injected
    @Binding var isPresented: Bool
    let prompts: [String]
    @Binding var userPrompt: PromptResponse

    //Local view state
    @State private var isLeaving = false //A way out has been taken: the rows take no more taps on the way
    @State private var selectionTick = 0 //Bumps once per new choice, so only a changed prompt clicks

    private static let title = "Choose a prompt"
    //The system's own exit is a flat spring, response 0.35 (measured on device, 2026-12-11: the seven frames it can be
    //tracked for all sit within 5pt of it). This is that spring taken a little slower: see `SlowerExit`
    private static let exitDuration: TimeInterval = 0.45
    private static let chosenFrame: TimeInterval = 1.0 / 60 //One frame: the tapped row is on screen as chosen before the cover begins to move

    //Nothing in here reads the safe area. A cover on its way out leaves the edges that area is measured from, and one
    //that read it was laid out again mid-flight (recorded on device, 2026-12-11). So one reader claims the full screen
    //whatever the safe area says, and `header` draws the bar by hand
    var body: some View {
        GeometryReader { _ in
            VStack(spacing: 0) {
                header
                list
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appCanvas)
        }
        .background(SlowerExit(duration: Self.exitDuration))
        .ignoresSafeArea()
        .allowsHitTesting(!isLeaving)
        .sensoryFeedback(.selection, trigger: selectionTick) //The light tick the app's other selections give
        .presentationBackground(.clear) //The cover draws nothing itself, so the editor shows behind it as it leaves
    }
}

//The screen
extension SelectPrompt {

    //The system's large-title bar, by hand, on the measures it had here (iPhone 17 Pro, iOS 26, 2026-12-11): a 44pt
    //control row under the top inset with its button 16 from the edge, the title's line 16 below that row and 16 in,
    //and the content beginning 8 under the title
    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            DismissButton(type: .cross, action: { close() }, wearsToolbarGlyph: true)
                .frame(maxWidth: .infinity, alignment: .trailing)

            Text(Self.title)
                .font(.title())
        }
        .padding(.top, Self.topInset)
        .padding(.horizontal, Spacing.md)
        .padding(.bottom, Spacing.xs)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                ForEach(prompts, id: \.self) { text in
                    PromptRow(text: text, isSelected: userPrompt.prompt == text) { pick(text) }
                }
            }
            .padding(.top, Spacing.xxl)
            .padding(.leading, Spacing.margin)
            .padding(.bottom, Spacing.xxl) //Clear of the home indicator: the screen has no safe area to do it
            .instantPressDelivery() //Inside a scroll the rows' press would otherwise land ~150ms late
        }
        .scrollIndicators(.hidden)
        .customScrollFade(height: Spacing.lg, edge: .top, curve: .even) //Rows scrolled up dissolve under the header
    }

    //The window's top inset. Not the cover's own safe area, which isn't settled until its opening transition completes
    //(see PhotoCropper)
    private static var topInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }
}

//Choosing and leaving
extension SelectPrompt {

    //The write and the close go together, at the tap
    private func pick(_ text: String) {
        if text != userPrompt.prompt { //The standing choice writes nothing: no edit left to save, and no click
            userPrompt.prompt = text
            selectionTick += 1
        }
        close()
    }

    //Out by the system's own dismissal, which `SlowerExit` re-times: the keyboard the cover took from the editor comes
    //back as that dismissal starts. A frame after the tap, not in it: taken in the same pass as the dismissal, the
    //tapped row left without ever drawing as chosen (recorded on device, 2026-12-11)
    private func close() {
        guard !isLeaving else { return }
        isLeaving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.chosenFrame) { isPresented = false }
    }
}

struct PromptRow: View {

    //Injected
    let text: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(isSelected ? Color.textAccent : Color.textPrimary)
                .font(.body(16, isSelected ? .bold : .medium))

            LightDivider()
        }
        .frame(maxWidth: .infinity)
        .background(Color.appCanvas)
        .shrinkPress(action: action)
    }
}

// MARK: - A slower way out

//SwiftUI can't re-time a cover's exit, but UIKit asks the cover's own controller how to animate it. This sits behind
//the picker, finds that controller, and answers with the same slide down, taken at `duration`. So the exit is the
//system's dismissal from its first frame, and the keyboard the cover took from the editor comes back as it starts.
//(A picker that slid itself away inside a cover left standing got that keyboard only once the cover had gone: 0.97s
//after the tap, in one frame, and a request for it sooner went unanswered. Recorded on device, 2026-12-11)
private struct SlowerExit: UIViewRepresentable {

    //Injected
    let duration: TimeInterval

    func makeCoordinator() -> Coordinator {
        Coordinator(duration: duration)
    }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.exit = context.coordinator
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.claim() //SwiftUI has just been through the cover: its exit is still this one's to answer
    }

    final class Marker: UIView {
        weak var exit: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            claim()
        }

        //The cover's controller: the first one up from here that something presented. It is asked for an animator
        //only as a transition starts, so claiming it with the cover already up changes its exit and nothing else
        func claim() {
            guard window != nil, let exit else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController,
                   controller.presentingViewController?.presentedViewController === controller {
                    if controller.transitioningDelegate !== exit { controller.transitioningDelegate = exit }
                    return
                }
                responder = current.next
            }
        }
    }

    final class Coordinator: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
        private let duration: TimeInterval

        init(duration: TimeInterval) {
            self.duration = duration
            super.init()
        }

        func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
            self
        }

        func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
            duration
        }

        func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
            let container = transitionContext.containerView
            guard let cover = transitionContext.view(forKey: .from) ?? transitionContext.viewController(forKey: .from)?.view else {
                return transitionContext.completeTransition(true)
            }
            //Only a presentation that took the screen behind out of the window hands it over here: it goes back in, under the cover
            if let behind = transitionContext.view(forKey: .to), behind.window == nil {
                if let controller = transitionContext.viewController(forKey: .to) {
                    let frame = transitionContext.finalFrame(for: controller)
                    if !frame.isEmpty { behind.frame = frame }
                }
                container.insertSubview(behind, at: 0)
            }
            //A transform: the cover's frame and layout stay as they are, so nothing inside it is laid out again on the way
            UIView.animate(springDuration: duration, bounce: 0) {
                cover.transform = CGAffineTransform(translationX: 0, y: container.bounds.height)
            } completion: { _ in
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                if cover.window == nil { cover.transform = .identity } //Gone: left as it was found, should it ever be shown again
            }
        }
    }
}
