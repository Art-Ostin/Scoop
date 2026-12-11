
//  ZoomTransition.swift
//
//  A reusable, catchable zoom-morph navigation transition.
//

import Combine
import SwiftUI
import UIKit

// MARK: - Public style constants

public enum ZoomStyle {
    /// Corner radius shared by the card, the hero pages, and the morph mask.
    /// A source card should use this radius so the flight is pixel-identical.
    public static let cornerRadius: CGFloat = 20
    /// ImageCarousel defaults: side padding, and resting crop
    /// height = width × detailAspect.
    public static let detailInset: CGFloat = 8
    public static let detailAspect: CGFloat = 1.05

    /// One layer of the card's resting drop shadow: black at `opacity`,
    /// blurred by `radius`, offset `yOffset` down.
    public struct ShadowLayer {
        public let opacity: Double
        public let radius: CGFloat
        public let yOffset: CGFloat
        public init(opacity: Double, radius: CGFloat, yOffset: CGFloat) {
            self.opacity = opacity
            self.radius = radius
            self.yOffset = yOffset
        }
    }
    /// The App Store-style press-down: a held card shrinks to `pressScale`,
    /// release or cancel springs it back, and a release-as-tap launches the
    /// open morph FROM the pressed frame. Both springs are overshoot-free —
    /// damping stays 1; only the responses are meant for tuning.
    public static let pressScale: CGFloat = 0.96
    public static let pressDownResponse: TimeInterval = 0.4
    public static let pressReleaseResponse: TimeInterval = 0.3

    /// The flight elevation shadow under the flying/dragged screen. With no
    /// shadowPath it derives from the masked screen's rendered alpha, so it
    /// hugs the reveal at every mid-flight shape.
    public static let flightShadowOpacity: Float = 0.3
    public static let flightShadowRadius: CGFloat = 36
    public static let flightShadowOffset = CGSize(width: 0, height: 12)

    /// The dissolve between the hero's pixels and the ones a destination
    /// swaps in over them (`ImageCarousel(displaying:)`).
    public static let imageSwapDuration: TimeInterval = 0.12

    /// The card's resting shadow, drawn by the library beneath every
    /// `.zoomTransition` card — UIKit-owned so the flights can drive it on
    /// their clocks. The repeated pairs are DELIBERATE: the density is
    /// tuned to the card's original four stacked SwiftUI shadows;
    /// deduplicating would halve it.
    /// Both pairs are offset well below their blur radius so no shadow
    /// spills above the card: the halo's perceived weight depends on the
    /// photo content beside it, so the only content-independent way to keep
    /// cards looking alike is a bottom-only shadow.
    public static let cardShadows: [ShadowLayer] = [
        ShadowLayer(opacity: 0.05, radius: 4, yOffset: 3),
        ShadowLayer(opacity: 0.08, radius: 16, yOffset: 10),
        ShadowLayer(opacity: 0.05, radius: 4, yOffset: 3),
        ShadowLayer(opacity: 0.08, radius: 16, yOffset: 10),
    ]

    /// Horizontal inset of the resting shadowPath: pulls the side blur back
    /// under the opaque card so bright-edged photos show no side band. The
    /// pool below keeps its full depth; only its flanks narrow by this much.
    public static let cardShadowInsetX: CGFloat = 8
}

// MARK: - Public navigation container
public struct ZoomNavigationStack<Root: View>: UIViewControllerRepresentable {


    /// The app-root plane presentations render in, when one is mounted (see
    @Environment(ZoomPresentationHost.self) private var presentationHost: ZoomPresentationHost?
    private let title: String?
    /// Mirrors "a detail is up" (present → landed teardown) out to SwiftUI.
    /// A stack living inside a dismissable cover feeds this into that
    /// cover's `.interactiveDismissDisabled` — the ONE writer SwiftUI
    /// re-asserts on every render. The library's own UIKit-side hold
    /// (holdHostModal) is stomped by exactly those re-renders, so the
    /// suppression must travel through SwiftUI's writer to stick.
    private let isDetailPresented: Binding<Bool>?
    private let root: Root

    public init(title: String? = nil,
                isDetailPresented: Binding<Bool>? = nil,
                @ViewBuilder root: () -> Root) {
        self.title = title
        self.isDetailPresented = isDetailPresented
        self.root = root()
    }

    public func makeUIViewController(context: Context) -> ZoomRootController {
        let controller = ZoomRootController(root: AnyView(root), title: title)
        controller.adoptPresentationPlane(presentationHost?.controller)
        controller.detailPresentationBinding = isDetailPresented
        return controller
    }

    public func updateUIViewController(_ controller: ZoomRootController, context: Context) {
        controller.adoptPresentationPlane(presentationHost?.controller)
        controller.detailPresentationBinding = isDetailPresented
        controller.updateRoot(AnyView(root))
    }
}

@MainActor
@Observable
public final class ZoomPresentationHost {
    /// A UIKit plane handed straight to the presenting controller — never observed.
    @ObservationIgnored public let controller = ZoomPresentationHostController()
    public init() {}
}

/// The plane's controller. It must be a CONTROLLER, not a bare view: UIKit
/// raises `UIViewControllerHierarchyInconsistency` the moment a view controller's
/// view enters a hierarchy managed by anyone but its parent, so the presented
/// profile is parented HERE while its home keeps living in its tab.
public final class ZoomPresentationHostController: UIViewController {

    /// The presented profile, while it owns the status bar. UIKit resolves the
    /// bar down whichever chain reaches it first — the home's root controller
    /// answers for its own tab, this one for the root-hosted presentation.
    weak var statusBarChild: UIViewController?

    public override func loadView() { view = ZoomPresentationHostView() }

    public override var childForStatusBarStyle: UIViewController? { statusBarChild }
    public override var childForStatusBarHidden: UIViewController? { statusBarChild }
}

/// Touches pass through the empty plane to the tab bar beneath it. Once a
/// presentation is up its own full-screen scrim is the hit-test target, so the
/// covered bar is unreachable for as long as the profile owns the screen.
public final class ZoomPresentationHostView: UIView {
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// Mount directly above the TabView in the app root's ZStack, ignoring the safe
/// area — the plane must span the whole screen for the scrim to cover the bar.
public struct ZoomPresentationLayer: UIViewControllerRepresentable {
    private let host: ZoomPresentationHost

    public init(host: ZoomPresentationHost) { self.host = host }

    public func makeUIViewController(context: Context) -> ZoomPresentationHostController {
        host.controller
    }
    public func updateUIViewController(_ controller: ZoomPresentationHostController,
                                       context: Context) {}
}

// MARK: - Root container (nav below, overlay presentations above)

/// Owns the untouched UINavigationController and hosts profile
/// presentations in a layer above it. Nothing here ever pushes, pops, or
/// reconfigures the navigation bar — that is the whole point.
public final class ZoomRootController: UIViewController {

    let nav: UINavigationController?
    let host: ZoomHostController
    /// The home plane the presentations recede behind them: the nav when the
    /// library owns the bar (title given), else the bare host.
    var homePlane: UIViewController { nav ?? host }
    /// The profile currently presented (or mid-flight), if any.
    private(set) var presentedDetail: ZoomDetailController?

    /// SwiftUI mirror of `presentedDetail != nil`, when the container asked
    /// for one (ZoomNavigationStack(isDetailPresented:)). Spans present →
    /// landed teardown — the same span holdHostModal covers.
    var detailPresentationBinding: Binding<Bool>?

    /// The app-root plane, when one is mounted. The presentation is parented to
    /// it — controller AND views — so the scene passes ABOVE the tab bar; the
    /// home keeps living in its tab, and only the HOME's geometry still
    /// measures against `view`.
    private weak var presentationHost: ZoomPresentationHostController?

    /// Which side of the tab bar the scene currently renders on.
    ///
    /// OPEN, REST, and the whole INTERACTIVE dismissal are ABOVE it: the
    /// profile covers the bar at rest, and a dismiss drag reveals the bar
    /// BEHIND the shrinking screen, brightening with the rest of the home
    /// content as the scrim clears. Only a COMMITTED collapse whose landing
    /// slot reaches into the bar's band (landingNeedsBarInFront) drops
    /// behind it — that card lands under the bar, and a flight kept above
    /// would z-flip beneath it on the last frame. Every other landing sits
    /// clear of the bar, so the teardown swap is z-invisible and the scene
    /// never leaves the root plane. There is no plane between the tab's
    /// content and the tab's bar other than the tab itself, so "behind the
    /// bar" *is* this controller's own view.
    private var sceneIsBehindTabBar = false
    private var presentationParent: UIViewController {
        sceneIsBehindTabBar ? self : (presentationHost ?? self)
    }
    var overlayContainer: UIView { presentationParent.view }

    /// Swapping planes mid-presentation would strand the live scene in the old one.
    func adoptPresentationPlane(_ host: ZoomPresentationHostController?) {
        guard presentedDetail == nil else { return }
        presentationHost = host
    }

    /// The presentation this whole stack lives INSIDE, when it lives inside one
    /// (Edit Profile is itself a full-screen cover). Such a host usually carries
    /// an interactive dismissal of its own — a zoom-presented cover is dragged
    /// down to leave it — and that gesture reads the very drag our collapse is
    /// driving: the detail flies home and takes its host screen with it. So the
    /// host is held modal for exactly as long as a detail is up, then restored
    /// to whatever it was. A stack hosted in a tab has no presenting controller
    /// and never reaches past the guard.
    private weak var modalHost: UIViewController?
    private var hostWasModal = false

    private func holdHostModal() {
        var top: UIViewController = self
        while let parent = top.parent { top = parent }
        guard top.presentingViewController != nil else { return }
        modalHost = top
        hostWasModal = top.isModalInPresentation
        top.isModalInPresentation = true
    }

    private func releaseHostModal() {
        modalHost?.isModalInPresentation = hostWasModal
        modalHost = nil
    }

    /// Re-hands the home's content to the host on every SwiftUI update, so the hosted tree
    /// tracks the caller's body instead of the snapshot taken at make time.
    func updateRoot(_ root: AnyView) {
        host.updateRoot(root)
    }

    /// Whether a dismissal landing on `slot` (scene-container coordinates)
    /// needs the tab bar IN FRONT of the flight: true when the slot reaches
    /// into the bar's bottom band, where the landed card renders behind the
    /// bar. The band is the tab content's bottom safe-area inset — which the
    /// bar inflates, and which collapses to the home-indicator strip when
    /// the bar is hidden (chat) or absent (a stack hosted in a cover); a
    /// swap into a bar-less band is visually free, so over-matching there
    /// costs nothing.
    func landingNeedsBarInFront(of slot: CGRect) -> Bool {
        view.convert(slot, from: overlayContainer).maxY
            > view.bounds.height - view.safeAreaInsets.bottom
    }

    /// Drops a live presentation behind the tab bar. Called at the seam that
    /// COMMITS a collapse (finishDismiss for a gesture release, a turn early
    /// on the programmatic path, runCollapse's entry as the fail-safe
    /// backstop), and only when landingNeedsBarInFront says the
    /// slot demands it. The flight geometry already measured in the old plane
    /// stays valid: moveScene re-anchors every scene view to its exact screen
    /// rect, and the flight's transform math is relative to those anchors, so
    /// the plane offset cancels out of every pose.
    func moveSceneBehindTabBar() {
        guard !sceneIsBehindTabBar, let detail = presentedDetail,
              let plane = presentationHost, let from = plane.viewIfLoaded,
              from !== view
        else { return }
        sceneIsBehindTabBar = true
        moveScene(from: from, to: view, detail: detail, newParent: self)
        // Containment moved, so the bar answers down this chain again.
        plane.statusBarChild = nil
        refreshStatusBarChain(plane)
    }

    /// Lifts it back above the bar. Cancels normally never leave the root
    /// plane (the swap now waits for the commit, and committed flights refuse
    /// the catch), so this is insurance for any path that resolves back to
    /// presented with the scene still behind the bar.
    func moveSceneAboveTabBar() {
        guard sceneIsBehindTabBar, let detail = presentedDetail,
              let plane = presentationHost, let to = plane.viewIfLoaded,
              to !== view
        else { return }
        sceneIsBehindTabBar = false
        moveScene(from: view, to: to, detail: detail, newParent: plane)
        if detailOwnsStatusBar { plane.statusBarChild = detail }
        refreshStatusBarChain(plane)
    }

    /// Re-parents the whole scene — controller AND views — without moving a
    /// pixel of it: every view is re-anchored to the same SCREEN rect it
    /// already occupied, so a plane swap is invisible even if the two planes
    /// were not perfectly coincident.
    ///
    /// The FLIGHT must be at a static pose: every caller sits at a seam
    /// where any flight animator has already been folded (folding below
    /// kills a live animator's CA animations but not the animator, whose
    /// completion would then never fire). Secondary glides need no such
    /// care — the swap folds every in-flight layer animation in the moved
    /// subtrees into its on-screen pose first (foldAnimations), because the
    /// re-parent strips animations wholesale: unfolded, the grab beat's
    /// scrim fade and shadow lift, or a caught open's crop layout and
    /// curtain fade riding the 0.15s re-establish beat, would snap to their
    /// end values between frames.
    /// Known cost, measured rather than assumed: the RE-PARENT (not the view
    /// hand-off, which is silent) makes UIKit run an appearance transition, so
    /// the hosted SwiftUI hears onDisappear/onAppear and re-runs its `.task`
    /// once — on a screen that never left the display and is torn down a beat
    /// later. `shouldAutomaticallyForwardAppearanceMethods` does not gate it at
    /// any of the three levels involved. Harmless here (the profile's task is
    /// `loadImagesIfNeeded`); the programmatic dismissal still pre-pays it a
    /// turn early so its clock-driven spring never eats the layout pass. If it
    /// ever needs to go, the route is a container controller that owns the
    /// scene permanently, so a swap re-parents IT and never the detail.
    private func moveScene(from: UIView, to: UIView,
                           detail: ZoomDetailController, newParent: UIViewController) {
        // The home plane lives in this controller's view too — it stays put.
        let scene = from.subviews.filter { $0 !== homePlane.viewIfLoaded }
        // Fold BEFORE reading centers: folding writes each animating layer's
        // presentation position into the model, and the re-anchor below must
        // carry the pose the user can see, not a stale model value.
        foldAnimations(under: scene)
        // UIKit polices containment from BOTH ends: an insertion refuses a
        // view whose controller is parented elsewhere, and `addChild` refuses a
        // child whose view still sits in another controller's hierarchy. The
        // way through is to be parentless in between — an unowned controller's
        // view may enter any hierarchy (this is why the unparented card-chrome
        // hosting controller has always been free to sit in the plane), and
        // re-adopting it once its view is already inside the new plane is the
        // consistent state UIKit asks for.
        // It also hands each view straight from one superview to the other
        // rather than detaching it first, so the scene never leaves the window.
        //
        // `center` is layer.position: expressed in the SUPERVIEW's space and
        // untouched by the view's own transform, so this re-anchors a
        // mid-flight rig as safely as a resting scrim. (Assigning `frame`
        // under a live transform is undefined.)
        let positions = scene.map { to.convert($0.center, from: from) }

        detail.willMove(toParent: nil)
        detail.removeFromParent() // calls didMove(toParent: nil)

        for (v, position) in zip(scene, positions) {
            to.addSubview(v) // one hand-off each: bottom-to-top, z-order survives
            v.center = position
        }

        newParent.addChild(detail)
        detail.didMove(toParent: newParent)
    }

    /// Folds every in-flight layer animation under `views` into the model:
    /// presentation values become model values, then the animations are
    /// removed — so the re-parent's wholesale strip has nothing left to
    /// snap. Whatever launches next re-animates each property from where it
    /// visibly is; a property nothing retargets simply holds its pose,
    /// which is still strictly better than jumping to its end value. At
    /// rest (the programmatic pre-pay) no layer is animating and the whole
    /// walk is a read-only sweep.
    private func foldAnimations(under views: [UIView]) {
        // The writes below are model-value restatements of what is already
        // on screen; implicit actions (standalone sublayers take a 0.25s
        // default) would animate the no-op.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for v in views { foldLayerTree(v.layer) }
        CATransaction.commit()
    }

    private func foldLayerTree(_ layer: CALayer) {
        if let keys = layer.animationKeys(), !keys.isEmpty,
           let p = layer.presentation() {
            layer.position = p.position
            layer.bounds = p.bounds
            layer.transform = p.transform
            layer.opacity = p.opacity
            layer.cornerRadius = p.cornerRadius
            layer.shadowOpacity = p.shadowOpacity
            layer.removeAllAnimations()
        }
        if let mask = layer.mask { foldLayerTree(mask) }
        for sub in layer.sublayers ?? [] { foldLayerTree(sub) }
    }

    private func refreshStatusBarChain(_ plane: ZoomPresentationHostController) {
        setNeedsStatusBarAppearanceUpdate()
        plane.setNeedsStatusBarAppearanceUpdate()
    }

    init(root: AnyView, title: String?) {
        let host = ZoomHostController(root: root, title: title)
        self.host = host
        if title != nil {
            let nav = UINavigationController(rootViewController: host)
            nav.navigationBar.prefersLargeTitles = true
            // Absolute layout margins keep the large title glued to the nav
            // plane; screen-relative margins would snap mid-recede.
            nav.viewRespectsSystemMinimumLayoutMargins = false
            self.nav = nav
        } else {
            // No title: the content brings its own SwiftUI NavigationStack,
            // and there must be NO ambient UIKit nav at all. A hosted SwiftUI
            // stack that detects one BRIDGES its bar onto it, and a UIKit bar
            // cannot track a SwiftUI scroll — the large title then never
            // collapses to inline. Bare host → the stack owns a fully SwiftUI
            // bar, which collapses normally.
            nav = nil
        }
        host.viewRespectsSystemMinimumLayoutMargins = false
        super.init(nibName: nil, bundle: nil)
        host.rootController = self
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A window-watching root: the scene it presents lives at the APP root, so
    /// a home that leaves the window (a programmatic tab switch — a deep link,
    /// a notification tap) would strand the profile above the screen that
    /// replaced it. Watching the view beats appearance callbacks: it holds
    /// whether or not SwiftUI forwards them to a representable's controller.
    public override func loadView() {
        view = ZoomRootPlaneView { [weak self] hasWindow in
            if !hasWindow { self?.abortPresentation() }
        }
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let plane = homePlane
        addChild(plane)
        plane.view.frame = view.bounds
        plane.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Absolute 16pt side margins (see init): the bar derives the large
        // title's leading from these; they must not float with the screen.
        if let nav {
            nav.view.directionalLayoutMargins.leading = 16
            nav.view.directionalLayoutMargins.trailing = 16
        }
        view.addSubview(plane.view)
        plane.didMove(toParent: self)
    }

    /// While a LANDED profile is presented, it owns the status bar. The
    /// hand-off is gated on the landing, not the present: flipping
    /// authority at flight start re-resolves while the dark image still
    /// fills the top, and the content-adaptive bar fights it.
    private var detailOwnsStatusBar = false

    func detailDidTakeStatusBar() {
        guard presentedDetail != nil, !detailOwnsStatusBar else { return }
        detailOwnsStatusBar = true
        presentationHost?.statusBarChild = presentedDetail
        UIView.animate(withDuration: 0.25) {
            self.setNeedsStatusBarAppearanceUpdate()
            self.presentationHost?.setNeedsStatusBarAppearanceUpdate()
        }
    }

    /// Only claimable while the detail is OUR child: root-hosted, it answers
    /// through the host controller's chain instead (statusBarChild).
    private var claimsStatusBar: Bool {
        detailOwnsStatusBar && presentedDetail?.parent === self
    }
    public override var childForStatusBarStyle: UIViewController? {
        claimsStatusBar ? presentedDetail : homePlane
    }
    public override var childForStatusBarHidden: UIViewController? {
        claimsStatusBar ? presentedDetail : homePlane
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Rotation / iPad resize while presented: re-fit the persistent scene.
        presentedDetail?.dismissController.refreshRestGeometry()
    }

    /// Presents the profile for a tapped card as an overlay morph.
    func present(from marker: ZoomSourceMarkerView) {
        // One presentation at a time; also covers taps landing while a
        // dismissal flight is still airborne.
        guard presentedDetail == nil else { return }
        // No hero, no morph: an empty image set (an unloaded set at the
        // call site) would crash on pageImages[0] mid-flight.
        guard !marker.images.isEmpty else { return }
        host.activeSource = marker
        // The card's own aspect IS the flight crop: page 1 at this crop is
        // pixel-identical to the card at the first frame of the morph.
        let f = marker.bounds
        let aspect = f.width > 0 ? f.height / f.width : ZoomStyle.detailAspect
        let detail = ZoomDetailController(
            images: marker.images, sourceAspect: aspect,
            cardRadii: marker.cardRadii,
            detailContent: marker.detail())
        presentedDetail = detail
        detailPresentationBinding?.wrappedValue = true
        detail.dismissController.continuousCollapse = marker.continuousCollapse
        detail.dismissController.windDismiss = marker.windDismiss
        detail.dismissController.squeezeLanding = marker.squeezeLanding
        detail.dismissController.dismissDurationScale = marker.dismissDurationScale
        sceneIsBehindTabBar = false // every open starts above the bar
        // Parented to whoever owns the plane the views are added to — UIKit
        // checks exactly that as the detail enters the window.
        presentationParent.addChild(detail)
        detail.dismissController.present(root: self, home: host, detail: detail)
        detail.didMove(toParent: presentationParent)
        // The covered home must not scroll or retap.
        homePlane.view.isUserInteractionEnabled = false
        // ...and a host presentation must not read our drag as its own dismissal.
        holdHostModal()
    }

    /// Fail-safe for a home that leaves the window mid-presentation: dismantle
    /// the root-hosted scene instantly rather than leave it floating over
    /// whatever screen took its place. No flight — there is nothing left on
    /// screen to fly back to.
    func abortPresentation() {
        presentedDetail?.dismissController.abort()
    }

    /// Called by the dismiss controller's teardown once a dismissal lands.
    func presentationDidEnd() {
        presentedDetail?.willMove(toParent: nil)
        presentedDetail?.view.removeFromSuperview()
        presentedDetail?.removeFromParent()
        presentedDetail = nil
        detailPresentationBinding?.wrappedValue = false
        sceneIsBehindTabBar = false
        homePlane.view.isUserInteractionEnabled = true
        releaseHostModal() // The host owns its own dismissal again

        // Status bar authority returns to the home in one crossfade.
        detailOwnsStatusBar = false
        presentationHost?.statusBarChild = nil
        UIView.animate(withDuration: 0.25) {
            self.setNeedsStatusBarAppearanceUpdate()
            self.presentationHost?.setNeedsStatusBarAppearanceUpdate()
        }
    }
}

/// The root controller's own view, reporting window changes so a presentation
/// can never outlive the home it collapses back into.
final class ZoomRootPlaneView: UIView {
    private let onWindowChange: (Bool) -> Void

    init(onWindowChange: @escaping (Bool) -> Void) {
        self.onWindowChange = onWindowChange
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange(window != nil)
    }
}

// MARK: - Public modifier

public extension View {
    /// Makes this view a zoom-transition source: tapping it morphs it into a
    /// full screen whose hero is `images` (a paging carousel when several
    /// are given). `content` is the ENTIRE destination screen, free SwiftUI,
    /// hosted in a vertical scroll — place `ImageCarousel()` inside it
    /// wherever the carousel should live. Dismissal is the drag, or your
    /// own control calling `@Environment(\.zoomDismiss)`.
    /// `cardOverlay` is chrome drawn over the card (labels, badges): it
    /// hides during flights and fades back in over the landing card. The
    /// library also draws the card's resting drop shadow
    /// (ZoomStyle.cardShadows) — do not add your own .shadow to the card.
    /// `showsCardShadow: false` opts out of it entirely — for a source that
    /// is not a free-floating card (one nested inside a surface that already
    /// carries its own elevation, so a second shadow would ring the image
    /// inside its own container). It suppresses the resting shadow AND the
    /// landing rig together; the two are one shadow rendered by two owners,
    /// and dropping only one would pop it in at the collapse.
    /// `bottomCornerRadius` is the card's OWN bottom radius when it differs
    /// from `ZoomStyle.cornerRadius` — a card whose image is the top of a
    /// taller surface is clipped square along its bottom edge. The flight
    /// then morphs the reveal AND the hero image's bottom corners to it,
    /// instead of landing round and snapping square at the hand-off.
    /// `page` binds the card's own carousel page to the destination's: the
    /// open flies the photo the card is showing (not always the first), and
    /// a dismissal writes the destination's page back, so the card returns
    /// showing whatever the profile ended on. A source with a single image —
    /// or one whose card should never follow — leaves it unbound.
    /// `cornerRadius` is the card's OWN top radius when it is not the library's
    /// card radius — a small cell in a grid rounds tighter than a full-width
    /// card. The flight starts and lands on it, so the first frame matches the
    /// card that was tapped instead of popping to the hero's radius.
    /// `cornerRadii` is the card's shape when its corners differ from one
    /// another — a cell on a grid's edge that rounds the one corner it
    /// presents to the surface around it harder than its inward ones. Given,
    /// it wins over `cornerRadius` and `bottomCornerRadius`: the open leaves
    /// from these four corners and every close lands on them, each corner on
    /// its own radius, so no corner is left to snap once the card takes over.
    /// Leading and trailing resolve through the card's layout direction.
    /// `pressScale` is that card's press depth: press travel reads by absolute
    /// distance, so a small source needs a deeper factor than a big one.
    /// `continuousCollapse` opts a source out of the TWO-BEAT ARC its slot
    /// would otherwise earn (see DragTuning): the release shrinks and travels
    /// home as ONE motion — exactly the collapse a card sitting past
    /// `arcCutoffY` already flies — instead of diving below the slot and
    /// springing up into it. For a source whose card is small and sits in a
    /// dense grid, where a dive past the destination reads as a detour rather
    /// than as weight. Default false: the arc is the tuned default and every
    /// existing card keeps it.
    /// `windDismiss` replaces this source's flick dismissal with the
    /// one-piece WIND trajectory (see DragTuning's wind section): the card
    /// rides the flick's own momentum down, rounds a ballistic turnaround
    /// under a constant pull toward the card — never hovering, never
    /// splitting into a dive-then-spring second beat — and lands with a
    /// small overshoot and one tight settle. Slow lets-go keep the calm
    /// continuous morph. Wins over `continuousCollapse` when both are set.
    /// Default false: every existing card keeps its arc.
    /// `squeezeLanding` gives this source's BUTTON close (`zoomDismiss`) a
    /// landing with weight (see DragTuning's squeeze section): the screen
    /// collapses at a level speed, meets the card's slot still moving, dips
    /// below the slot's size as the slot takes the blow and swells back out
    /// to it. The card is the only copy of its photo on screen throughout:
    /// the dip bares the surface the card rests on, as a press of the card
    /// does. Gesture closes are untouched. Default false.
    /// `dismissDurationScale` stretches this source's dismissal clock — 1.5
    /// plays the whole collapse half again as long. It scales the travel, the
    /// mask's condense race and the settle as one, so the flight only ever
    /// gets slower, never looser. A big screen folding into a SMALL card
    /// travels a short way while shrinking enormously, and the tuned clock
    /// reads fast on it. Default 1: no existing card's timing is touched.
    func zoomTransition<Overlay: View, Content: View>(
        images: [UIImage],
        page: Binding<Int> = .constant(0),
        showsCardShadow: Bool = true,
        cornerRadius: CGFloat = ZoomStyle.cornerRadius,
        bottomCornerRadius: CGFloat? = nil,
        cornerRadii: RectangleCornerRadii? = nil,
        pressScale: CGFloat = ZoomStyle.pressScale,
        continuousCollapse: Bool = false,
        windDismiss: Bool = false,
        squeezeLanding: Bool = false,
        dismissDurationScale: Double = 1,
        @ViewBuilder cardOverlay: @escaping () -> Overlay,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(ZoomTransitionModifier(
            images: images,
            page: page,
            showsCardShadow: showsCardShadow,
            cornerRadius: cornerRadius,
            bottomCornerRadius: bottomCornerRadius ?? cornerRadius,
            cornerRadii: cornerRadii,
            pressScale: pressScale,
            continuousCollapse: continuousCollapse,
            windDismiss: windDismiss,
            squeezeLanding: squeezeLanding,
            dismissDurationScale: dismissDurationScale,
            cardOverlay: { AnyView(cardOverlay()) },
            detail: { AnyView(content()) }))
    }

    /// Overlay-less variant.
    func zoomTransition<Content: View>(
        images: [UIImage],
        page: Binding<Int> = .constant(0),
        showsCardShadow: Bool = true,
        cornerRadius: CGFloat = ZoomStyle.cornerRadius,
        bottomCornerRadius: CGFloat? = nil,
        cornerRadii: RectangleCornerRadii? = nil,
        pressScale: CGFloat = ZoomStyle.pressScale,
        continuousCollapse: Bool = false,
        windDismiss: Bool = false,
        dismissDurationScale: Double = 1,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        zoomTransition(images: images, page: page, showsCardShadow: showsCardShadow,
                       cornerRadius: cornerRadius, bottomCornerRadius: bottomCornerRadius,
                       cornerRadii: cornerRadii,
                       pressScale: pressScale, continuousCollapse: continuousCollapse,
                       windDismiss: windDismiss,
                       dismissDurationScale: dismissDurationScale,
                       cardOverlay: { EmptyView() }, content: content)
    }

    /// Registers this view as the morph source without adding another Button.
    /// Increment `trigger` from the source's existing control or gesture to
    /// present the destination.
    func zoomTransition<Content: View>(
        images: [UIImage],
        trigger: Int,
        page: Binding<Int> = .constant(0),
        showsCardShadow: Bool = true,
        cornerRadius: CGFloat = ZoomStyle.cornerRadius,
        bottomCornerRadius: CGFloat? = nil,
        cornerRadii: RectangleCornerRadii? = nil,
        continuousCollapse: Bool = false,
        windDismiss: Bool = false,
        dismissDurationScale: Double = 1,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(TriggeredZoomTransitionModifier(
            trigger: trigger,
            images: images,
            page: page,
            showsCardShadow: showsCardShadow,
            cornerRadius: cornerRadius,
            bottomCornerRadius: bottomCornerRadius ?? cornerRadius,
            cornerRadii: cornerRadii,
            continuousCollapse: continuousCollapse,
            windDismiss: windDismiss,
            dismissDurationScale: dismissDurationScale,
            detail: { AnyView(content()) }))
    }

    /// The card press-down on its own, without the morph: a Button wearing the
    /// same slow App Store shrink a zoom source wears. Inside a scroll, pair it
    /// with `instantPressDelivery()` so the press lands on touch-down — a pan
    /// still cancels it and scrolls, which a press *gesture* can't do.
    /// `scale` overrides the card's press depth for small sources.
    func zoomCardPress(scale: CGFloat = ZoomStyle.pressScale) -> some View {
        buttonStyle(ZoomCardPressStyle(scale: scale))
    }
}

/// Programmatic dismissal for a zoom destination: read it in the content via
/// `@Environment(\.zoomDismiss)` and call it — the screen collapses into its
/// card with the same morph the Back button drives (a `squeezeLanding`
/// source lands with a squeeze instead). Outside a zoom destination it is a
/// no-op, unless whoever presents the screen supplies its own (a lens cover,
/// onboarding's photo cover). `isReady` tells a control that leaves chrome
/// behind with the tap whether the call would be taken up: a zoom
/// destination refuses it while a flight or a drag owns the screen.
public struct ZoomDismissAction {
    let run: () -> Void
    var isReady: () -> Bool = { true }
    public func callAsFunction() { run() }
}

private struct ZoomDismissKey: EnvironmentKey {
    static let defaultValue = ZoomDismissAction(run: {}, isReady: { false })
}

public extension EnvironmentValues {
    var zoomDismiss: ZoomDismissAction {
        get { self[ZoomDismissKey.self] }
        set { self[ZoomDismissKey.self] = newValue }
    }
}

/// What the zoom is doing with a destination screen, for the screen's own
/// chrome: read it in the content via `@Environment(\.zoomFlight)`.
/// `isClosing` turns true the moment a dismissal is COMMITTED — a
/// `zoomDismiss` call the destination took up, or a drag released past its
/// threshold — and stays true to the landing: a committed flight refuses
/// the catch, so nothing un-closes. A screen that hangs controls off its
/// hero, or edits what it flew in, retires them on it, whichever way it
/// leaves. Outside a zoom destination it never changes.
@Observable
public final class ZoomFlightState {
    public internal(set) var isClosing = false
}

private struct ZoomFlightKey: EnvironmentKey {
    static let defaultValue = ZoomFlightState()
}

public extension EnvironmentValues {
    var zoomFlight: ZoomFlightState {
        get { self[ZoomFlightKey.self] }
        set { self[ZoomFlightKey.self] = newValue }
    }
}

/// The hero slot: renders the transition's image carousel (the morph-around
/// object — its first image is always the one that flies) inline in the
/// destination screen's SwiftUI layout. Place exactly one inside a
/// `.zoomTransition` content builder; it spans the proposed width.
/// - `horizontalPadding`: gap between the screen edge and each page image.
/// - `aspectRatio`: the resting image crop, as height = width × aspectRatio.
///   The in-flight crop is always the tapped card's own measured aspect,
///   morphing to this one.
/// - `displaying`: the image the destination itself owns, when the screen EDITS
///   what it flew in (crop, replace). The hero is UIKit's — a SwiftUI copy drawn
///   over it would be a second image — so the editor hands its working value
///   down here and the flown-in pixels are swapped in place, on a short
///   dissolve. Leave it nil and the hero keeps showing what the source handed
///   over.
///
/// Outside a zoom destination there is no hero to render. A screen that is
/// also presented plainly (the photo editor, in onboarding's cover) still
/// needs its photo, so given `displaying` the slot draws that image itself,
/// in the hero's resting crop: whatever the screen hangs on the slot then
/// sits where it does after a flight. Without `displaying` there is nothing
/// to draw, and the slot stays empty.
public struct ImageCarousel: View {
    @Environment(\.zoomHeroContainer) private var container
    private let horizontalPadding: CGFloat
    private let aspectRatio: CGFloat
    private let displaying: UIImage?

    public init(horizontalPadding: CGFloat = ZoomStyle.detailInset,
                aspectRatio: CGFloat = ZoomStyle.detailAspect,
                displaying: UIImage? = nil) {
        self.horizontalPadding = horizontalPadding
        self.aspectRatio = aspectRatio
        self.displaying = displaying
    }

    public var body: some View {
        if container == nil, let displaying {
            restingCrop(of: displaying)
        } else {
            ZoomHeroRepresentable(container: container,
                                  horizontalPadding: horizontalPadding,
                                  aspectRatio: aspectRatio,
                                  displaying: displaying)
        }
    }

    /// The hero's resting crop, redrawn in SwiftUI: a page image's padding,
    /// fill and corners, sized as `sizeThatFits` sizes the slot — by the
    /// proposed width alone, which is what the vertical `fixedSize` is for
    /// (a plain `.fit` would shrink the photo to a short proposed height).
    private func restingCrop(of image: UIImage) -> some View {
        Color.clear
            .aspectRatio(1 / aspectRatio, contentMode: .fit)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: ZoomStyle.cornerRadius))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, horizontalPadding)
    }
}

private struct ZoomHeroRepresentable: UIViewRepresentable {
    let container: ZoomHeroContainer?
    let horizontalPadding: CGFloat
    let aspectRatio: CGFloat
    let displaying: UIImage?

    func makeUIView(context: Context) -> UIView {
        configure()
        return container ?? UIView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        configure()
    }

    private func configure() {
        container?.setHorizontalPadding(horizontalPadding)
        if let displaying { container?.setImage(displaying, at: 0) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        // Resting crop: the pages carry the side padding themselves, so the
        // slot spans full width and the image height drives the slot height.
        let w = proposal.width ?? uiView.bounds.width
        guard w > 0 else { return nil }
        return CGSize(width: w, height: max(0, w - 2 * horizontalPadding) * aspectRatio)
    }
}

private struct ZoomHeroContainerKey: EnvironmentKey {
    static let defaultValue: ZoomHeroContainer? = nil
}

extension EnvironmentValues {
    var zoomHeroContainer: ZoomHeroContainer? {
        get { self[ZoomHeroContainerKey.self] }
        set { self[ZoomHeroContainerKey.self] = newValue }
    }
}

// MARK: - Modifier plumbing

/// Bridges the SwiftUI card to the UIKit machinery: an invisible marker view
/// behind the card gives the transition a measurable, always-current frame in
/// UIKit coordinates, a place to hang the landing overlay, and a responder
/// chain up to the host controller.
private struct ZoomTransitionModifier: ViewModifier {
    @StateObject private var state = ZoomSourceState()
    let images: [UIImage]
    let page: Binding<Int>
    let showsCardShadow: Bool
    let cornerRadius: CGFloat
    let bottomCornerRadius: CGFloat
    let cornerRadii: RectangleCornerRadii?
    let pressScale: CGFloat
    let continuousCollapse: Bool
    let windDismiss: Bool
    let squeezeLanding: Bool
    let dismissDurationScale: Double
    let cardOverlay: () -> AnyView
    let detail: () -> AnyView

    func body(content: Content) -> some View {
        // A Button (not a tap gesture) so the press-down rides UIKit scroll
        // interplay for free: a drag that becomes a scroll cancels the
        // press, and the action fires on touch-up. The marker sits INSIDE
        // the scaled label, so the morph measures and launches from the
        // pressed frame exactly.
        Button {
            state.marker?.requestPush()
        } label: {
            content
                .overlay { cardOverlay() } // rest-state chrome; hides with the card
                .opacity(state.isHidden ? 0 : 1)
                .background(ZoomSourceRepresentable(
                    state: state, images: images, page: page,
                    showsCardShadow: showsCardShadow,
                    cornerRadius: cornerRadius,
                    bottomCornerRadius: bottomCornerRadius,
                    cornerRadii: cornerRadii,
                    continuousCollapse: continuousCollapse,
                    windDismiss: windDismiss,
                    squeezeLanding: squeezeLanding,
                    dismissDurationScale: dismissDurationScale,
                    cardOverlay: cardOverlay, detail: detail))
                .contentShape(Rectangle())
        }
        .buttonStyle(ZoomCardPressStyle(scale: pressScale))
    }
}

/// Trigger-driven counterpart to `ZoomTransitionModifier`. It installs the
/// same source marker and visibility hand-off, but leaves activation to an
/// existing control instead of nesting another Button around it.
private struct TriggeredZoomTransitionModifier: ViewModifier {
    @StateObject private var state = ZoomSourceState()
    let trigger: Int
    let images: [UIImage]
    let page: Binding<Int>
    let showsCardShadow: Bool
    let cornerRadius: CGFloat
    let bottomCornerRadius: CGFloat
    let cornerRadii: RectangleCornerRadii?
    let continuousCollapse: Bool
    let windDismiss: Bool
    let dismissDurationScale: Double
    let detail: () -> AnyView

    func body(content: Content) -> some View {
        content
            .opacity(state.isHidden ? 0 : 1)
            .background(ZoomSourceRepresentable(
                state: state,
                images: images,
                page: page,
                showsCardShadow: showsCardShadow,
                cornerRadius: cornerRadius,
                bottomCornerRadius: bottomCornerRadius,
                cornerRadii: cornerRadii,
                continuousCollapse: continuousCollapse,
                windDismiss: windDismiss,
                dismissDurationScale: dismissDurationScale,
                cardOverlay: { AnyView(EmptyView()) },
                detail: detail))
            .onChange(of: trigger) { _, _ in
                state.marker?.requestPush()
            }
    }
}

/// The App Store press-down: shrink to pressScale on a no-overshoot spring,
/// spring back on release — no bounce either way, no dim. A rendering
/// effect on the unmodified label; layout is untouched.
/// `scale` is the card's own depth unless a caller overrides it: press travel
/// reads by absolute distance, so a small cell needs a deeper factor than a
/// full-width card to feel the same.
private struct ZoomCardPressStyle: ButtonStyle {
    var scale: CGFloat = ZoomStyle.pressScale

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(
                configuration.isPressed
                    ? .spring(response: ZoomStyle.pressDownResponse, dampingFraction: 1)
                    : .spring(response: ZoomStyle.pressReleaseResponse, dampingFraction: 1),
                value: configuration.isPressed)
    }
}

final class ZoomSourceState: ObservableObject {
    /// Hides the SwiftUI card while the flying copy owns the screen.
    @Published var isHidden = false
    weak var marker: ZoomSourceMarkerView?
}

private struct ZoomSourceRepresentable: UIViewRepresentable {
    let state: ZoomSourceState
    let images: [UIImage]
    let page: Binding<Int>
    let showsCardShadow: Bool
    let cornerRadius: CGFloat
    let bottomCornerRadius: CGFloat
    let cornerRadii: RectangleCornerRadii?
    let continuousCollapse: Bool
    let windDismiss: Bool
    var squeezeLanding = false //Only the Button-wrapped modifier offers it
    let dismissDurationScale: Double
    let cardOverlay: () -> AnyView
    let detail: () -> AnyView

    func makeUIView(context: Context) -> ZoomSourceMarkerView {
        let v = ZoomSourceMarkerView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        configure(v, context: context)
        // A covered home can re-render and REMOUNT the marker
        // mid-presentation: a fresh view must re-derive the shadow's alpha
        // from the card's hidden state. Once, here — updateUIView would
        // stomp the alpha mid-landing-spring.
        v.restingShadow.alpha = state.isHidden ? 0 : 1
        return v
    }

    func updateUIView(_ v: ZoomSourceMarkerView, context: Context) { configure(v, context: context) }

    private func configure(_ v: ZoomSourceMarkerView, context: Context) {
        v.state = state
        state.marker = v
        v.images = images
        v.page = page
        v.showsCardShadow = showsCardShadow
        // Four corners win over the pair. They arrive in the card's own
        // leading and trailing, and the flight's layers only know left from
        // right, so the card's layout direction settles them here, once.
        v.cardRadii = cornerRadii.map {
            CardRadii($0, layoutDirection: context.environment.layoutDirection)
        } ?? CardRadii(top: cornerRadius, bottom: bottomCornerRadius)
        v.opensOnCardRadii = cornerRadii != nil
        v.continuousCollapse = continuousCollapse
        v.windDismiss = windDismiss
        v.squeezeLanding = squeezeLanding
        v.dismissDurationScale = dismissDurationScale
        v.cardOverlay = cardOverlay
        v.detail = detail
    }
}

// MARK: - Split-corner geometry

/// A card's corner radii, one per corner. Most cards are a top pair and a
/// bottom pair — the bottom squared off (`zoomTransition(bottomCornerRadius:)`)
/// when the image is the TOP of a taller surface rather than a free-floating
/// card; a card whose corners differ side to side hands over all four
/// (`zoomTransition(cornerRadii:)`). Carried as one value so no seam can move
/// one radius without the others. Left and right are the SCREEN's, as a
/// layer's corners are: a source's leading and trailing are resolved once,
/// where the marker takes them.
struct CardRadii: Equatable {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomLeft: CGFloat
    var bottomRight: CGFloat

    /// Each corner beside the layer corner that draws it.
    static let corners: [(radius: WritableKeyPath<CardRadii, CGFloat>, layer: CACornerMask)] = [
        (\.topLeft, .layerMinXMinYCorner), (\.topRight, .layerMaxXMinYCorner),
        (\.bottomLeft, .layerMinXMaxYCorner), (\.bottomRight, .layerMaxXMaxYCorner),
    ]

    init(topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
    }

    init(top: CGFloat, bottom: CGFloat) {
        self.init(topLeft: top, topRight: top, bottomLeft: bottom, bottomRight: bottom)
    }

    init(_ radii: RectangleCornerRadii, layoutDirection: LayoutDirection) {
        let leadingIsLeft = layoutDirection == .leftToRight
        self.init(topLeft: leadingIsLeft ? radii.topLeading : radii.topTrailing,
                  topRight: leadingIsLeft ? radii.topTrailing : radii.topLeading,
                  bottomLeft: leadingIsLeft ? radii.bottomLeading : radii.bottomTrailing,
                  bottomRight: leadingIsLeft ? radii.bottomTrailing : radii.bottomLeading)
    }

    static func uniform(_ r: CGFloat) -> CardRadii { CardRadii(top: r, bottom: r) }

    private static func each(_ radius: (KeyPath<CardRadii, CGFloat>) -> CGFloat) -> CardRadii {
        CardRadii(topLeft: radius(\.topLeft), topRight: radius(\.topRight),
                  bottomLeft: radius(\.bottomLeft), bottomRight: radius(\.bottomRight))
    }

    var isUniform: Bool { self == .uniform(topLeft) }

    /// Whether the shape is a top pair over a bottom pair no rounder than it
    /// — the one family SplitCornerView's two-rect union can draw.
    var isTopOverBottom: Bool {
        topLeft == topRight && bottomLeft == bottomRight && bottomLeft <= topLeft
    }

    /// What the hero image's own bottom corners morph to (setHeroBottomRadius).
    /// The image carries ONE bottom radius and sits UNDER the reveal, so it
    /// takes the squarer of the two: the image then reaches into both of the
    /// reveal's bottom corners and the reveal cuts each to its own radius,
    /// where the rounder one would leave the squarer corner short of image.
    /// A pair that agrees — every card before four corners existed — reads
    /// back as that pair's radius.
    var heroBottom: CGFloat { min(bottomLeft, bottomRight) }

    /// Mask geometry is PRE-transform: a radius must be divided by the
    /// flight's scale to render at its intended on-screen size.
    func scaled(by s: CGFloat) -> CardRadii {
        .each { self[keyPath: $0] / s }
    }

    static func lerp(_ a: CardRadii, _ b: CardRadii, _ t: CGFloat) -> CardRadii {
        .each { DragTuning.lerp(a[keyPath: $0], b[keyPath: $0], t) }
    }
}

/// A rounded rect whose corners carry their own radii. A layer's
/// `cornerRadius` is uniform, so the shape is a UNION of ordinary rounded
/// rects, in one of two constructions picked once from the card the flight
/// lands on (`init(card:)`) — every shape a flight passes through is a blend
/// of that card and a uniform screen, so it stays in the family it began in.
///
/// TOP OVER BOTTOM (a uniform card, or one whose bottom pair is squarer): one
/// rect over the full bounds at the top radius, and a bottom-anchored band at
/// the bottom radius whose own rounded top corners always sit under
/// full-width pixels of the first.
///
/// QUARTERED (corners that differ side to side): four rects, each anchored in
/// its own corner and rounding only that corner (`maskedCorners`), each
/// reaching across the middle to stop just short of where its neighbours'
/// corners begin — they overlap through the whole interior, so no seam can
/// open between them. A rect cuts its corner true only while it is at least
/// two corner runs (2 × ~1.53·r) on a side, which holds for a corner up to
/// about a fifth of the card's shorter side; the first construction has no
/// such limit, which is why every card it can draw keeps it.
///
/// All are plain views, so endpoints set inside an animator block interpolate
/// on that block's own spring and the union tracks the flight exactly — no
/// per-frame work, and no custom animatable layer property. (The obvious
/// alternative, a `CAShapeLayer` path, cannot ride a UIViewPropertyAnimator
/// spring at all: `path` takes no implicit action from a UIView animation.)
final class SplitCornerView: UIView {
    /// Top then bottom, or the four corners in `CardRadii.corners` order.
    private let shapes: [UIView]
    private let isQuartered: Bool

    /// Read back from the layers rather than a stored copy: a caught flight
    /// folds its presentation values into them (finishAnimation(at: .current))
    /// and the regrab baseline has to see that truth.
    var radii: CardRadii {
        guard isQuartered else {
            return CardRadii(top: shapes[0].layer.cornerRadius,
                             bottom: shapes[1].layer.cornerRadius)
        }
        var radii = CardRadii.uniform(0)
        for (shape, corner) in zip(shapes, CardRadii.corners) {
            radii[keyPath: corner.radius] = shape.layer.cornerRadius
        }
        return radii
    }

    init(card: CardRadii) {
        isQuartered = !card.isTopOverBottom
        let rounded: [CACornerMask?] = isQuartered ? CardRadii.corners.map { $0.layer } : [nil, nil]
        shapes = rounded.map { corner in
            let shape = UIView()
            shape.backgroundColor = .black // opaque: this view is only ever a mask
            shape.layer.cornerCurve = .continuous
            if let corner { shape.layer.maskedCorners = corner }
            return shape
        }
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        shapes.forEach { addSubview($0) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Frame and radii together — every rect's reach is derived from the
    /// radii, so a seam that moved one without the other would unfit it.
    func apply(frame: CGRect, radii: CardRadii) {
        self.frame = frame
        let full = CGRect(origin: .zero, size: frame.size)
        guard isQuartered else {
            shapes[0].frame = full
            shapes[0].layer.cornerRadius = radii.topLeft
            // A continuous corner runs ~1.53·r along each edge; starting the band
            // past that keeps its own top corners covered at every radius pair.
            let inset = min(radii.topLeft * 1.6, max(full.height - radii.bottomLeft * 2, 0))
            shapes[1].frame = CGRect(x: 0, y: inset, width: full.width,
                                     height: max(full.height - inset, 0))
            shapes[1].layer.cornerRadius = radii.bottomLeft
            return
        }
        // What the corners at each end of a side claim of it (the same 1.6·r
        // that clears a corner's run): a rect stops where the far end's
        // claim begins.
        let (left, right) = Self.claims(max(radii.topLeft, radii.bottomLeft),
                                        max(radii.topRight, radii.bottomRight),
                                        of: full.width)
        let (top, bottom) = Self.claims(max(radii.topLeft, radii.topRight),
                                        max(radii.bottomLeft, radii.bottomRight),
                                        of: full.height)
        let leftCorners: CACornerMask = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        let topCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        for (shape, corner) in zip(shapes, CardRadii.corners) {
            let atLeft = leftCorners.contains(corner.layer)
            let atTop = topCorners.contains(corner.layer)
            shape.frame = CGRect(x: atLeft ? 0 : left,
                                 y: atTop ? 0 : top,
                                 width: full.width - (atLeft ? right : left),
                                 height: full.height - (atTop ? bottom : top))
            shape.layer.cornerRadius = radii[keyPath: corner.radius]
        }
    }

    /// The claims of a side's two ends. On a side too short for both they
    /// shrink in proportion and leave the rects a point of overlap: corners
    /// that crowded cannot be drawn true, but the shape never opens.
    private static func claims(_ near: CGFloat, _ far: CGFloat,
                               of side: CGFloat) -> (CGFloat, CGFloat) {
        let wanted = (near + far) * 1.6
        let room = max(side - 1, 0)
        let fit = wanted > room ? room / wanted : 1
        return (near * 1.6 * fit, far * 1.6 * fit)
    }
}

/// The OPEN's reveal: a clip whose corners carry their own radii, around the
/// layered sheet the open flies (`content`). A layer clips to one radius, so
/// corners that differ are the INTERSECTION of nested clips — one per
/// distinct radius, each rounding only the corners that share it and each
/// spanning the whole reveal, so every corner is cut exactly as a uniform
/// clip of its radius would cut it. A card with one radius nests nothing:
/// the view itself is the clip, the single rounded view the open has always
/// flown.
///
/// Plain views again, for the reason SplitCornerView gives: the frame and
/// each clip's radius are animator endpoints. The inner clips follow the
/// frame by autoresizing, inside the same block.
final class CornerClipView: UIView {
    /// Outermost first (the view itself), each beside the corners it rounds.
    private var clips: [(view: UIView, corners: [WritableKeyPath<CardRadii, CGFloat>])] = []

    /// The innermost clip: what the reveal shows goes in here.
    var content: UIView { clips.last?.view ?? self }

    /// Read back from the layers, as SplitCornerView's are: a caught open
    /// folds its presentation values into them.
    var radii: CardRadii {
        var radii = CardRadii.uniform(0)
        for clip in clips {
            clip.corners.forEach { radii[keyPath: $0] = clip.view.layer.cornerRadius }
        }
        return radii
    }

    /// `radii` are the launch's: corners that launch alike share a clip, and
    /// go on sharing it — they all end on the display's radius.
    init(frame: CGRect, radii: CardRadii) {
        super.init(frame: frame)
        backgroundColor = .clear
        var groups: [(radius: CGFloat, corners: [WritableKeyPath<CardRadii, CGFloat>], layer: CACornerMask)] = []
        for corner in CardRadii.corners {
            let radius = radii[keyPath: corner.radius]
            if let shared = groups.firstIndex(where: { $0.radius == radius }) {
                groups[shared].corners.append(corner.radius)
                groups[shared].layer.insert(corner.layer)
            } else {
                groups.append((radius, [corner.radius], corner.layer))
            }
        }
        for group in groups {
            let clip = clips.isEmpty ? self : UIView(frame: content.bounds)
            clip.backgroundColor = .clear
            clip.clipsToBounds = true
            clip.layer.cornerCurve = .continuous
            clip.layer.maskedCorners = group.layer
            clip.layer.cornerRadius = group.radius
            if clip !== self {
                clip.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                content.addSubview(clip)
            }
            clips.append((clip, group.corners))
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Animatable. Each clip takes the radius its corners share.
    func setRadii(_ radii: CardRadii) {
        for clip in clips {
            clip.view.layer.cornerRadius = radii[keyPath: clip.corners[0]]
        }
    }
}

/// The card's resting drop shadow (ZoomStyle.cardShadows), rendered
/// shadow-only: an even-odd cutout mask removes the card's interior, so a
/// hidden card never shows a dark card-shaped blob while its shadow is
/// mid-fade. Serves two roles: the marker's resting instance, and the
/// dismissal's landing rig riding the flying card — same class, so the two
/// render identically by construction.
final class CardRestingShadowView: UIView {
    private var shadowLayers: [CALayer] = []
    private let cutout = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        for spec in ZoomStyle.cardShadows {
            let l = CALayer()
            l.shadowColor = UIColor.black.cgColor
            l.shadowOpacity = Float(spec.opacity)
            l.shadowRadius = spec.radius
            l.shadowOffset = CGSize(width: 0, height: spec.yOffset)
            layer.addSublayer(l)
            shadowLayers.append(l)
        }
        cutout.fillRule = .evenOdd
        layer.mask = cutout
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let slot = bounds
        let card = UIBezierPath(roundedRect: slot, cornerRadius: ZoomStyle.cornerRadius)
        // The shadow is cast by a horizontally inset path (see
        // cardShadowInsetX), while the even-odd punch below stays the card
        // shape so the silhouette is still fully cut out.
        let cast = UIBezierPath(
            roundedRect: slot.insetBy(dx: ZoomStyle.cardShadowInsetX, dy: 0),
            cornerRadius: ZoomStyle.cornerRadius)
        // Outer margin covers the blur's full extent; even-odd punches the
        // card shape back out. No implicit actions: layout must not animate.
        let punched = UIBezierPath(rect: slot.insetBy(dx: -200, dy: -200))
        punched.append(card)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in shadowLayers {
            l.frame = slot
            l.shadowPath = cast.cgPath
        }
        cutout.path = punched.cgPath
        CATransaction.commit()
    }
}

final class ZoomSourceMarkerView: UIView {
    weak var state: ZoomSourceState?
    var images: [UIImage] = []
    /// The card's carousel page, bound both ways: the open flies THIS page,
    /// and a dismissal writes the destination's back so the card lands
    /// showing what the profile showed. `.constant(0)` for a single-image
    /// card — the write is then a no-op and every flight is page 1's, exactly
    /// as before the binding existed.
    var page: Binding<Int> = .constant(0)
    /// Clamped into the images actually present.
    var pageIndex: Int { min(max(page.wrappedValue, 0), max(images.count - 1, 0)) }
    var cardOverlay: () -> AnyView = { AnyView(EmptyView()) }
    var detail: () -> AnyView = { AnyView(EmptyView()) }
    private weak var host: ZoomHostController?

    /// The card's resting shadow: hidden with the card at the open, faded
    /// back in by the landing spring, retreated on cancel/catch.
    let restingShadow = CardRestingShadowView()

    /// Opt-out for a source nested inside a surface that already carries its
    /// own elevation (`zoomTransition(showsCardShadow:)`). Hidden rather than
    /// unbuilt, so every alpha write on the flight paths stays a no-op
    /// instead of needing a nil check at each seam.
    var showsCardShadow = true {
        didSet { restingShadow.isHidden = !showsCardShadow }
    }

    /// The card's own radii (`zoomTransition(cornerRadius:bottomCornerRadius:)`,
    /// or all four through `cornerRadii:`); uniformly `ZoomStyle.cornerRadius`
    /// for an ordinary card cut to the library's radius. The top differs for
    /// a source that rounds tighter than a card; the bottom for one squared
    /// off inside a surface; side from side for a cell on a grid's edge.
    var cardRadii = CardRadii.uniform(ZoomStyle.cornerRadius)
    /// Whether the OPEN leaves from `cardRadii`: a source that handed over
    /// its four corners. One that handed over the pair opens from the
    /// library's radius whatever its own, as it always has.
    var opensOnCardRadii = false
    /// `zoomTransition(continuousCollapse:)` — handed to the dismiss
    /// controller at push, read only when a release picks its flight.
    var continuousCollapse = false
    /// `zoomTransition(windDismiss:)` — likewise handed over at push.
    var windDismiss = false
    /// `zoomTransition(squeezeLanding:)` — likewise handed over at push.
    var squeezeLanding = false
    /// `zoomTransition(dismissDurationScale:)` — likewise handed over at push.
    var dismissDurationScale: Double = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        restingShadow.frame = bounds
        restingShadow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(restingShadow)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            host?.unregister(self)
            host = nil
        } else {
            var r: UIResponder? = next
            while let cur = r, !(cur is ZoomHostController) { r = cur.next }
            host = r as? ZoomHostController
            host?.register(self)
            // Instant press delivery: the enclosing scroll's content-touch
            // delay would hold every touch ~150ms before the card's Button
            // sees it. The scroll still cancels the press the moment a
            // drag wins (canCancelContentTouches stays true).
            var v: UIView? = superview
            while let cur = v, !(cur is UIScrollView) { v = cur.superview }
            (v as? UIScrollView)?.delaysContentTouches = false
        }
    }

    func requestPush() { host?.push(from: self) }

    /// The flying image just landed pixel-identical on this card's slot, and
    /// the SwiftUI card un-hides on the NEXT render transaction — this UIKit
    /// overlay carries the exact card pixels through the gap so the landing
    /// never blinks.
    func showLandingOverlay() {
        // The page the card is about to show — a dismissal has already
        // written the destination's page here.
        guard images.indices.contains(pageIndex) else { return }
        let image = images[pageIndex]
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = cardRadii.topLeft
        iv.layer.cornerCurve = .continuous
        iv.frame = bounds
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // A card whose corners differ needs the same silhouette here, or the
        // bridge re-rounds what the flight just finished shaping. The shape
        // is static for its 100ms, so a plain mask carries it.
        if !cardRadii.isUniform {
            iv.layer.cornerRadius = 0
            let shape = SplitCornerView(card: cardRadii)
            shape.apply(frame: bounds, radii: cardRadii)
            iv.mask = shape
        }
        addSubview(iv)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            iv.removeFromSuperview()
        }
    }

    /// Adopts a scene view (the landed card-overlay copy) for the same
    /// landing bridge: pinned over the card slot, removed once SwiftUI has
    /// re-rendered the real card beneath.
    func adoptLandingOverlay(_ view: UIView) {
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            view.removeFromSuperview()
        }
    }
}

// MARK: - Drag tuning

//Internal (not private): SendInviteContainer's gesture dismissal reuses these exact constants
//and pure functions so the two flick dismissals share one source of truth and cannot drift.
enum DragTuning {
    /// Vertical drag that scrubs the collapse 0→1.
    static let collapseDistance: CGFloat = 300
    /// Release past this progress (or a downward flick) dismisses.
    static let dismissThreshold: CGFloat = 0.3
    /// Progressive shrink of the whole screen at full collapse.
    static let minDragScale: CGFloat = 0.82
    /// Gesture-path flight durations. With bounceDamping's 0.8 these are
    /// deliberately underdamped; the close's duration·damping = 0.36
    /// matches the open's 0.4·0.9 so the two directions read as one
    /// physical object.
    static let openFlightDuration: TimeInterval = 0.3   // cancel: spring back to presented
    static let closeFlightDuration: TimeInterval = 0.45 // complete: collapse into the card
    /// Back-button pop: a tap carries no gesture momentum, so no bounce is
    /// earned — near-critical damping at the family stiffness.
    static let buttonFlightDuration: TimeInterval = 0.4
    static let buttonDamping: CGFloat = 0.9
    /// Underdamped ratio for the gesture-driven dismiss springs (cancel
    /// spring-back + drag-release collapse). 1.0 = bounce-free.
    static let bounceDamping: CGFloat = 0.8
    /// ── THE TWO-BEAT ARC ──
    /// Every gesture dismissal dives BELOW its destination and springs up
    /// into it: at the pivot the flying image's top sits at
    /// slotTop + arcOvershoot(slotTop, velocity). The overshoot is an
    /// S-curve per velocity edge:
    ///
    ///   edge(D) = (shelf + (plateau − shelf) · logistic((mid − D)/steep))
    ///             · smoothstep((arcCutoffY − D)/arcCliffWidth)
    ///   O(D, v) = lerp(gentleEdge(D), hardEdge(D), flick(v))
    ///
    /// A flat plateau for slots at/above the screen top (negative minY
    /// needs no special case — the logistic saturates), a steep sigmoid
    /// dip through mid-screen, a low shelf to ~400, then a rounded cliff
    /// to zero at arcCutoffY — slots past the line keep the continuous
    /// morph, the arc's own zero-overshoot limit, no seam. flick(v) blends
    /// the gentle and hard parameter sets. The dive drives the DRAG RULE
    /// via a ghost finger's impulse (ω = launch/(e·Δ) soft-hovers exactly
    /// at the pivot); mask + crop + shadow rig complete by the pivot, and
    /// the physical spring then takes the card up from rest.
    static let arcCutoffY: CGFloat = 450
    static let arcMaxOvershoot: CGFloat = 320
    static let arcGentlePlateau: CGFloat = 290
    static let arcGentleShelf: CGFloat = 45
    static let arcGentleMid: CGFloat = 120
    static let arcGentleSteep: CGFloat = 40
    static let arcHardPlateau: CGFloat = 320
    static let arcHardShelf: CGFloat = 65
    static let arcHardMid: CGFloat = 205
    static let arcHardSteep: CGFloat = 55
    static let arcCliffWidth: CGFloat = 50
    /// What the cliff lands ON at arcCutoffY, per edge: the gentle edge
    /// dies to zero (seamless into the continuous morph), but a hard flick
    /// overextends by at least this much across the whole arc regime — a
    /// deliberate hard-flick seam at the 450 line.
    static let arcHardEndHold: CGFloat = 60
    static let arcFlickFloor: CGFloat = 300
    static let arcFlickCeil: CGFloat = 3000
    /// Flick blend shape: normalized exponential over the flick fraction —
    /// the blend hugs the gentle edge through most of the range and sweeps
    /// toward hard only near the top. Higher = harder flick needed for the
    /// same overshoot; → 0 ≈ linear.
    static let arcFlickBlendSteep: CGFloat = 4
    /// Below each join the edge is a cubic Hermite: diving from the
    /// unchanged position-0 value at the start slope, flattening through
    /// the middle, rolling into the sigmoid's exact value AND slope at the
    /// join. At/beyond the join and above the screen the curve is
    /// bit-identical to the plain sigmoid edge. Gentle: keep the slope
    /// ≤ ~−4 or the flat middle bottoms out; hard: keep it within ~−1.8 or
    /// the monotone rule forces an upward mid-range hump.
    static let arcGentleJoin: CGFloat = 175
    static let arcGentleStartSlope: CGFloat = -3.0
    static let arcHardJoin: CGFloat = 175
    static let arcHardStartSlope: CGFloat = -1.5
    /// The dive-pace band: launch = clamp(vy·arcPaceScale, min, max). The
    /// impulse's duration is e·Δ/launch, so the whole gesture family dives
    /// at similar tempos — depth, not speed, differentiates the band.
    static let arcMinLaunch: CGFloat = 2375
    static let arcMaxLaunch: CGFloat = 2850
    static let arcPaceScale: CGFloat = 0.95
    /// Hard ceiling on the descent beat; an exit here hands the spring a
    /// real downward residual, which the hand-over math absorbs.
    static let arcMaxDiveTime: TimeInterval = 0.6
    /// The whole dismissal (dive + return) is pinned to a total that
    /// varies only with overshoot depth — lerp(arcTimeMin, arcTimeMax,
    /// O / arcMaxOvershoot) — by rescaling both beats proportionally:
    /// each keeps its shape and their ratio; only the shared clock
    /// stretches or compresses.
    static let arcTimeMin: TimeInterval = 0.44
    static let arcTimeMax: TimeInterval = 0.50
    /// Above-screen destinations extend the SETTLE ONLY (never the dive —
    /// that would lengthen the visible drop and invert the arc's rhythm),
    /// proportionally to how far above the top the slot sits: the climb
    /// then moves at the same visible pace as an on-screen arc's rise.
    static let arcAboveScreenPace: TimeInterval = 0.00055
    static func aboveScreenTime(destinationTop D: CGFloat) -> TimeInterval {
        TimeInterval(max(-D, 0)) * arcAboveScreenPace
    }
    /// A fast flick's climb earns a settle-only extension so its ending
    /// dissolves gently. Ramps in with flick strength (zero at
    /// arcFlickFloor, full at fastFlickVelocity) so the gentle band is
    /// untouched; the dive never changes and the total grows by exactly
    /// the extension. Raise arcFlickFadeExtra for more fade.
    static let arcFlickFadeExtra: TimeInterval = 0.15
    static func arcFlickFadeTime(velocity vy: CGFloat) -> TimeInterval {
        let f = min(max((vy - arcFlickFloor)
            / (fastFlickVelocity - arcFlickFloor), 0), 1)
        return arcFlickFadeExtra * TimeInterval(f * f * (3 - 2 * f))
    }
    /// The dive's minimum share of the pinned total: guarantees the
    /// screen-to-card condense — bound to complete by the pivot — a
    /// workable window on gentle dives; the settle absorbs the remainder.
    static let arcMinDiveShare: TimeInterval = 0.4

    /// The flick band (floor/ceil/blendSteep) is parameterized so a smaller surface can pass
    /// its own velocity scale — the invite card's natural flicks live far below the profile's
    /// 300…3000pt/s band, which pins its dives to the gentle edge. Defaults reproduce the
    /// profile's blend exactly; the D-shapes (edges, cliff, cap) are never caller-tunable.
    static func arcOvershoot(destinationTop D: CGFloat, velocity vy: CGFloat,
                             flickFloor: CGFloat = arcFlickFloor,
                             flickCeil: CGFloat = arcFlickCeil,
                             blendSteep: CGFloat = arcFlickBlendSteep) -> CGFloat {
        func edge(_ plateau: CGFloat, _ shelf: CGFloat,
                  _ mid: CGFloat, _ steep: CGFloat, _ endHold: CGFloat) -> CGFloat {
            let sigmoid = 1 / (1 + exp((D - mid) / steep))
            let c = min(max((arcCutoffY - D) / arcCliffWidth, 0), 1)
            let cliff = c * c * (3 - 2 * c)
            return endHold + ((shelf + (plateau - shelf) * sigmoid) - endHold) * cliff
        }
        let f = min(max((vy - flickFloor) / (flickCeil - flickFloor), 0), 1)
        let flick = (exp(blendSteep * f) - 1) / (exp(blendSteep) - 1)
        let gentle: CGFloat
        if D > 0 && D < arcGentleJoin {
            let sig1 = 1 / (1 + exp((arcGentleJoin - arcGentleMid) / arcGentleSteep))
            let g0 = arcGentleShelf + (arcGentlePlateau - arcGentleShelf)
                / (1 + exp(-arcGentleMid / arcGentleSteep))
            let g1 = arcGentleShelf + (arcGentlePlateau - arcGentleShelf) * sig1
            let m1 = -(arcGentlePlateau - arcGentleShelf) * sig1 * (1 - sig1) / arcGentleSteep
            let t = D / arcGentleJoin
            let t2 = t * t, t3 = t2 * t
            gentle = (2 * t3 - 3 * t2 + 1) * g0
                + (t3 - 2 * t2 + t) * arcGentleStartSlope * arcGentleJoin
                + (-2 * t3 + 3 * t2) * g1
                + (t3 - t2) * m1 * arcGentleJoin
        } else {
            gentle = edge(arcGentlePlateau, arcGentleShelf, arcGentleMid, arcGentleSteep, 0)
        }
        let hard: CGFloat
        if D > 0 && D < arcHardJoin {
            let sig1 = 1 / (1 + exp((arcHardJoin - arcHardMid) / arcHardSteep))
            let h0 = arcHardShelf + (arcHardPlateau - arcHardShelf)
                / (1 + exp(-arcHardMid / arcHardSteep))
            let h1 = arcHardShelf + (arcHardPlateau - arcHardShelf) * sig1
            let m1 = -(arcHardPlateau - arcHardShelf) * sig1 * (1 - sig1) / arcHardSteep
            let t = D / arcHardJoin
            let t2 = t * t, t3 = t2 * t
            hard = (2 * t3 - 3 * t2 + 1) * h0
                + (t3 - 2 * t2 + t) * arcHardStartSlope * arcHardJoin
                + (-2 * t3 + 3 * t2) * h1
                + (t3 - t2) * m1 * arcHardJoin
        } else {
            hard = edge(arcHardPlateau, arcHardShelf, arcHardMid, arcHardSteep, arcHardEndHold)
        }
        return min(gentle + (hard - gentle) * flick, arcMaxOvershoot)
    }

    /// Slots past arcCutoffY only: a release this fast takes the direct
    /// continuous collapse (momentum fed into the spring's kick) instead of
    /// the standard one — the arc never plays there.
    static let fastFlickVelocity: CGFloat = 1200
    /// The commit flights' mask race: every dismissal flight closes the
    /// reveal on its own quick clock instead of the spring's. It crops the
    /// white chrome plate away in one condense beat, and leaves the landing
    /// spring ~zero mask delta so the spring's overshoot renders instead of
    /// being counter-clipped. A critically-damped spring from rest, over a
    /// duration scaled by how open the mask is at commit, so the condense
    /// reads at one consistent speed.
    static let maskRaceDuration: TimeInterval = 0.3
    /// The arc's return spring.
    /// throwSpringScale: relative stiffness of the metaphorical spring
    /// anchored at the destination. Lower = softer: the same flick carries
    /// deeper (÷√scale), the turnaround arrives later, and the pull home +
    /// settle slow by the same √scale — the whole gesture loosens
    /// coherently. Higher = tighter everything.
    /// throwSettleDuration: the baseline flight-settle length (also paces
    /// the commit: scene undim, shadow).
    /// throwBounceDamping: the landing's character — 1 bounce-free;
    /// overshoot fraction e^{−ζπ/√(1−ζ²)}.
    /// The collapse's spring is built in PHYSICAL units (mass 1, envelope
    /// rate ζω = 6.6/settle × √scale): UIKit's duration+dampingRatio
    /// initializer refits the curve and crushes the amplitude at lower
    /// ratios.
    static let throwSpringScale: CGFloat = 0.1
    static let throwSettleDuration: TimeInterval = 0.11
    static let throwBounceDamping: CGFloat = 1
    /// Effective settle after the spring scale (softer spring = longer).
    static var throwSettle: TimeInterval {
        throwSettleDuration / TimeInterval(max(throwSpringScale, 0.01).squareRoot())
    }
    /// Slow releases return home a touch quicker: the settle shortens
    /// smoothly toward (1 − trim) as the release velocity falls to zero;
    /// at/above the ceiling it is the standard throwSettle unchanged.
    static let arcSlowReturnTrim: CGFloat = 0.2
    static let arcSlowReturnCeil: CGFloat = 250
    /// Every release slower than this (a drag let go, not a flick) skips
    /// the arc machinery entirely and plays the calm continuous morph
    /// straight into place — above the slot, below it, or past the pivot
    /// alike. The dive and the deep-release climb are flick language.
    static let arcSlowMorphCeil: CGFloat = 250
    /// The slow morph's calmer clock: its own flight duration, with the
    /// mask race spanning arcSlowMorphRaceShare of the flight instead of
    /// the quick openness-scaled race. The share stays below the settle's
    /// target-crossing so the landing bounce is never counter-clipped.
    static let arcSlowMorphDuration: TimeInterval = 0.6
    static let arcSlowMorphRaceShare: TimeInterval = 0.6
    static func arcReturnSettle(velocity vy: CGFloat) -> TimeInterval {
        let f = min(max(vy / arcSlowReturnCeil, 0), 1)
        let s = f * f * (3 - 2 * f)
        return throwSettle * TimeInterval(1 - arcSlowReturnTrim * (1 - s))
    }
    /// Lower destinations dismiss progressively quicker (the rubber band's
    /// inverse makes deep targets superlinearly expensive in time): a
    /// smoothstep pace boost, ARC REGIME ONLY — applied to the dive launch
    /// and mildly (√boost) to the return settle. The ≥arcCutoffY morphs
    /// and the X button keep their standard tempo.
    static let arcTravelPace: CGFloat = 0.6
    static let arcTravelPaceStart: CGFloat = 200
    static let arcTravelPaceRamp: CGFloat = 300
    static func travelPaceBoost(destinationTop D: CGFloat) -> CGFloat {
        let t = min(max((D - arcTravelPaceStart) / arcTravelPaceRamp, 0), 1)
        return 1 + arcTravelPace * (t * t * (3 - 2 * t))
    }
    /// ── THE WIND DISMISS (`zoomTransition(windDismiss:)`) ──
    /// An opted-in source's flick release plays ONE continuous trajectory
    /// instead of the two-beat arc, in three C¹-spliced pieces:
    ///   DESCENT — an honest parabola: the card leaves at its release
    ///   speed (the band's crush partially released by the throw,
    ///   windFingerFollow) and rides it out over a bounded dive time, so
    ///   depth is the flick's own v·t/2 — every flick visibly carries in
    ///   its direction, harder genuinely deeper, stage-clamped only.
    ///   CLIMB — a gust with AIR DRAG from rest at the vertex: the wind
    ///   accelerates the card home but speed saturates at windTerminal,
    ///   so however deep the dive, the brake always receives a bounded,
    ///   familiar speed. (v1 solved the wind from a pinned total time,
    ///   which inflated it enormously for hard flicks — a slingshot climb
    ///   that had to be wall-braked. Device video, 2026-08-31.)
    ///   BRAKE — the bisected under-damped spring takes the last
    ///   windBrakeDistance, velocity-matched at speed, and carries the
    ///   card through the slot by the designed overshoot with one settle.
    ///   A slot BELOW the release plays the same story from its own
    ///   doorstep: a pre-roll crosses the gap ending velocity-matched at
    ///   the slot, then dive/climb/brake run verbatim from there
    ///   (windCross*; the no-room corner brakes the crossing instead).
    /// Two clocks render it: GEOMETRY (scale, x) completes BY ARRIVAL on
    /// the trajectory's own clock — the bounce must play at final size,
    /// or the leftover height visually swallows it and its smoothstep
    /// tail reads as an ooze — while ATMOSPHERE (scrim, recede, alphas)
    /// may keep a floor clock. Slow lets-go keep the calm continuous
    /// morph — the wind, like the arc, is flick language.
    /// The descent's ride time, lerped by the arc's flick fraction —
    /// depth follows as v·t/2. The hard end is long on purpose: a fast
    /// flick must visibly take the journey the finger threw it on
    /// (device feedback 2026-08-31: the short ride read as the card
    /// obeying ~30% of the flick; the first cut then overshot — trimmed
    /// 25% on the same feedback round).
    static let windDiveTimeGentle: TimeInterval = 0.10
    static let windDiveTimeHard: TimeInterval = 0.26
    /// The ride's rounding: the honest v·t/2 depth passes through the
    /// p-norm curve d/(1+(d/ceiling)^p)^(1/p). The high steepness keeps
    /// it WITHIN ~3% of honest below 150pt — the region Arthur approved
    /// as-is on the graph — then rounds visibly through ~200 and
    /// flattens toward the ceiling. The ride time re-derives from the
    /// rounded depth, so the launch stays velocity-matched.
    static let windRideCeiling: CGFloat = 260
    static let windRideSteepness: CGFloat = 4

    static func windRideCompress(_ d: CGFloat) -> CGFloat {
        guard d > 0 else { return 0 }
        let p = windRideSteepness
        return d / pow(1 + pow(d / windRideCeiling, p), 1 / p)
    }

    /// The dive's stage bound: at least this much of the card's TOP stays
    /// on screen at the vertex — the throw may carry the rest off the
    /// bottom edge, exactly as a deep finger drag already does. (The v2
    /// whole-card-on-stage bound was the other reason hard flicks barely
    /// carried.) Also bounds the carry's below-slot swing.
    static let windDiveVisibleBand: CGFloat = 64
    /// Deep dives keep the homecoming tempo: when the climb's required
    /// average speed exceeds the terminal, the terminal stretches to this
    /// factor above it — the ride down earns drama, the return stays
    /// snappy rather than lengthening with depth.
    static let windTerminalStretch: CGFloat = 1.2
    /// Brake distance per point/second of expected incoming speed: fast
    /// homecomings earn a proportionally longer brake, so the catch's
    /// deceleration stays a firm hold instead of scaling into a wall.
    static let windBrakeGrip: CGFloat = 0.055
    /// The climb's vertex→brake tempo target (harder flicks climb a
    /// touch quicker); the gust strength is solved for it, then clamped.
    static let windClimbTimeGentle: TimeInterval = 0.26
    static let windClimbTimeHard: TimeInterval = 0.19
    /// The climb's terminal velocity, pt/s — the drag's saturation point,
    /// and therefore the most the brake ever has to absorb.
    static let windTerminal: CGFloat = 1900
    /// Gust strength clamps on that solve; a bent tempo beats an
    /// unphysical wind. The cap is generous on purpose — the drag
    /// saturation, not the gust, is the speed regulator.
    static let windGustFloor: CGFloat = 900
    static let windGustCap: CGFloat = 30000
    /// How far below the slot the brake spring takes over (capped at a
    /// share of the climb so short climbs still ride the gust). Short:
    /// a long brake dissipates the punch and the solved bounce turns
    /// floaty-low-ω; 90pt keeps the crossing lively and the cycle tight.
    static let windBrakeDistance: CGFloat = 90
    /// How much of the band's velocity crush the throw releases: 0 keeps
    /// the card's banded on-screen speed exactly; 1 launches at the raw
    /// finger speed. Deep drags saturate the band hard, and an honest v0
    /// there reads as ignoring the flick.
    static let windFingerFollow: CGFloat = 0.3
    /// The landing's character: lower = livelier bounce-back. At 0.6 the
    /// SECOND oscillation is ~9.5% of the first (~1.1pt of the designed
    /// overshoot) — still reads as one bounce.
    static let windLandDamping: CGFloat = 0.6
    /// The dive↔carry routing threshold, pt — a ride ending deeper than
    /// this below the slot earns the dive; shallower, the carry's
    /// push-through (solved to this) takes over. Also the carry landing's
    /// bounce target.
    static let windOvershoot: CGFloat = 12
    /// The dive's landing brake is CHARACTER-first, bounce-emergent
    /// (windLandingSpring): stiffness = windBrakeRate · arrival speed /
    /// brake distance, so the catch always grips at one felt firmness —
    /// and the overshoot then falls out of the carried energy, soft
    /// arrivals barely bouncing, hard ones visibly, exactly as physics
    /// says. (A fixed designed overshoot required softening the brake
    /// against fast arrivals — a floaty bounce the fixed settle tail then
    /// truncated mid-motion: the felt snap. Device feel, 2026-08-31.)
    static let windBrakeRate: CGFloat = 1.0
    /// The emergent bounce's ceiling, pt — only the most violent arrivals
    /// meet it, via a one-sided stiffen.
    static let windBounceCap: CGFloat = 24
    /// The landing settle-pop: the card swells this fraction at a
    /// cap-sized bounce (proportionally less below), riding the landing
    /// spring's own overshoot — same clock, same decay, exact final size
    /// at rest. 0.02 was sub-perception under the positional bounce it
    /// rides; ~0.05 is where it tips into decoration.
    static let windLandScalePop: CGFloat = 0.04
    /// Stiffness clamps: the floor is the soft-arrival character; the cap
    /// bounds the ceiling-stiffen.
    static let windOmegaFloor: CGFloat = 14
    static let windOmegaCap: CGFloat = 120
    /// The toward-the-slot carry (no dive — the slot sits at/below the
    /// release): envelope base for the whole journey, ζω = 6.6/this. Its
    /// solver holds this envelope and bisects DAMPING instead — a long
    /// carry's overshoot barely responds to stiffness (windCarrySpring).
    static let windCarrySettle: TimeInterval = 0.32
    /// A low slot's crossing tempo (the pre-roll down to the slot),
    /// lerped by flick at the reference gap; the actual time scales with
    /// sqrt(gap/ref) so long drops pace up rather than crawl. Hot
    /// entries whose own coast beats the tempo just coast — the assist
    /// only ever tops a flick UP to tempo, meeting the coast
    /// continuously where the two agree.
    static let windCrossTimeGentle: TimeInterval = 0.26
    static let windCrossTimeHard: TimeInterval = 0.15
    static let windCrossRefGap: CGFloat = 211
    /// An assisted crossing arrives hotter than the finger threw it; the
    /// ride budget past the slot listens to the FELT flick — the release
    /// speed — opened toward the arrival speed by this share, so a
    /// whisked-home gentle flick dips gently, not like the gust that
    /// carried it.
    static let windAssistCarry: CGFloat = 0.5
    /// The low-slot ride and climb trims: the crossing already spent
    /// tempo, so the below-slot story plays a touch tighter — the ride
    /// takes this share of the same-speed top-row budget and the climb
    /// tempo this share of the top row's — keeping the whole flight in
    /// the top row's family (the arc's precedent: lower destinations
    /// pace up, never down). RAMPED in over windLowTrimRamp of gap: a
    /// release a hair above its slot is a top-row flight and must solve
    /// as one — a step at the u0 = 0 seam is a felt inconsistency, since
    /// ordinary top-row releases scatter across it.
    static let windLowRideTrim: CGFloat = 0.70
    static let windLowClimbTrim: CGFloat = 0.78
    static let windLowTrimRamp: CGFloat = 200
    /// Below-slot room under the floor (or a ride budget under the ride
    /// floor) and there is nowhere to spend the flick: the crossing
    /// brakes to a humane catch instead of diving.
    static let windLowRoomFloor: CGFloat = 44
    static let windLowRideFloor: CGFloat = 20
    /// The braked catch never slows the crossing below this — a crawl
    /// into the slot reads as a stall, not a catch.
    static let windCatchFloor: CGFloat = 500
    /// The ride's two factors, made explicit (Arthur 2026-08-31:
    /// "velocity tracking the finger as one factor, and where the final
    /// position is on the screen as the other"): the flick's VELOCITY
    /// sets the ride budget, and the slot's POSITION scales it — depth
    /// shrinks in proportion to the room below the slot once that room
    /// falls under this reference. Upper-half slots fly the full budget
    /// (gain 1 by construction — the approved top row is untouched);
    /// lower homes ride progressively shallower. Both dive branches.
    static let windRoomRef: CGFloat = 230
    /// The crossing dive's flick response: an exponent on the flick
    /// fraction for the ride budget. Both ends are fixed points of f^p,
    /// so a hard throw keeps its full journey while ordinary flicks ride
    /// more composed (111 → ~100pt at the second row). Higher = calmer
    /// ordinary dismissals; the hard end never moves.
    static let windLowRideResponse: CGFloat = 1.5
    /// MINIMUM post-arrival window before the hard commit — the real
    /// window is sized to the landing spring's actual bounce (runWind),
    /// so a big one is never truncated mid-settle. The settle gate
    /// commits at true rest; the window is only the backstop.
    static let windSettleTail: TimeInterval = 0.26
    /// Minimum pacing clock for scale/chrome/scrim/shadow — a violent
    /// trajectory may reach the slot sooner, but the dressing never snaps.
    static let windPaceFloor: TimeInterval = 0.25

    /// ── THE SQUEEZE LANDING (`zoomTransition(squeezeLanding:)`) ──
    /// An opted-in source's BUTTON close lands like a soft object thrown
    /// into its slot, in two C¹-spliced pieces (SqueezeFlightPlan):
    ///   FLIGHT — a short push off from rest, then nothing acts on the
    ///   card: its size falls at a LEVEL rate, so its edges cross the screen
    ///   at one speed and it reaches its slot with all of its momentum. The
    ///   page folds onto the photo on the same terms — its own edges level
    ///   too — so the whole screen collapses as one object. Position is
    ///   perspective-coupled to the size and eased in: the sideways travel
    ///   is spent by contact, and the card meets its slot head-on.
    ///   LANDING — from contact, one closed form to rest. The slot takes
    ///   the blow as a PAD (a critically damped brake: the dead weight of
    ///   the hit) and a RIPPLE (an under-damped spring: the dip, the swell
    ///   back past the slot, the settle), each struck with its share of the
    ///   arrival speed. The size's rate at contact is the flight's own and
    ///   never steps after it; nothing restarts from rest. The shares are
    ///   solved so the dip bottoms at squeezeDepth.
    /// Position is pinned to the slot from contact on: the whole landing
    /// plays in the size. A tap carries no momentum of its own; this flight
    /// supplies it.
    /// The flight's duration, push-off included.
    static let squeezeApproachDuration: TimeInterval = 0.26
    /// The push-off: the rate rises on a smoothstep, from rest up to the
    /// flight's speed. Brief enough to read as a launch, never as a slow
    /// start.
    static let squeezeLaunch: TimeInterval = 0.04
    /// The dip below the slot's size at the landing's bottom.
    static let squeezeDepth: CGFloat = 0.1
    /// The pad's rate, 1/s: it has taken its share of the blow 1/rate after
    /// contact, and let go of it by ~6/rate. Lower lands softer, and hands
    /// the ripple less.
    static let squeezePadRate: CGFloat = 90
    /// The ripple's spring. Its tempo sets the landing's length (the dip
    /// bottoms ~1/omega after contact, the swell peaks ~5/omega after it);
    /// its damping the swell past the slot — 16% of the dip at 0.5, the
    /// swing after that sub-pixel.
    static let squeezeRippleOmega: CGFloat = 25
    static let squeezeRippleDamping: CGFloat = 0.5
    /// Backstop from contact before a hard commit; the settle gate
    /// normally commits ~0.3s after it.
    static let squeezeSettleCap: TimeInterval = 0.6

    static func smoothstep(_ x: CGFloat) -> CGFloat {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }
    /// Scrim over home while a dismiss drag is live: slightly lighter than
    /// the presented 0.25, acknowledging the grab.
    static let dragScrimAlpha: CGFloat = 0.12
    /// Status-bar hand-off beat: the expanding sheet covers the bar within
    /// the open spring's first stretch, so the bar flips to the profile's
    /// style this long after flight start instead of waiting for the
    /// landing. A mid-open catch inside this beat skips the flip.
    static let statusBarHandOffDelay: TimeInterval = 0.12

    /// Asymptotic rubber band: tracks at ~response·d near zero, saturating at `limit`.
    static func rubberBand(_ d: CGFloat, limit: CGFloat, response: CGFloat) -> CGFloat {
        guard d != 0 else { return 0 }
        let m = abs(d) * response
        return (1 - 1 / (m / limit + 1)) * limit * (d < 0 ? -1 : 1)
    }

    /// Instantaneous slope of rubberBand at distance `d` — the fraction of
    /// the finger's speed the banded offset is actually moving at.
    static func rubberBandSlope(_ d: CGFloat, limit: CGFloat, response: CGFloat) -> CGFloat {
        let u = limit / (abs(d) * response + limit)
        return u * u * response
    }

    /// Distance a touch travelling at `velocity` pt/s would coast — the same
    /// projection behind SwiftUI's `predictedEndTranslation`.
    static func projectedTravel(_ velocity: CGFloat) -> CGFloat {
        velocity / 1000 * 0.998 / (1 - 0.998)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    static func lerp(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: lerp(a.minX, b.minX, t), y: lerp(a.minY, b.minY, t),
               width: lerp(a.width, b.width, t), height: lerp(a.height, b.height, t))
    }
}

// MARK: - The shared wind flight

/// Closed-form under-damped spring from splice conditions — the wind
/// dismissal's landing brake, evaluated analytically each tick. `u` is the
/// flying anchor's displacement below its slot, `du` its signed rate.
struct WindSpring {
    let zeta: CGFloat, omega: CGFloat, omegaD: CGFloat
    let A: CGFloat, B: CGFloat
    init(u0: CGFloat, du0: CGFloat, zeta z: CGFloat, omega w: CGFloat) {
        zeta = z
        omega = w
        omegaD = w * (max(1 - z * z, 0.0001)).squareRoot()
        A = u0
        B = (du0 + z * w * u0) / omegaD
    }
    func eval(_ t: CGFloat) -> (u: CGFloat, du: CGFloat) {
        let e = exp(-zeta * omega * t)
        let cw = cos(omegaD * t), sw = sin(omegaD * t)
        return (e * (A * cw + B * sw),
                e * ((omegaD * B - zeta * omega * A) * cw
                     - (omegaD * A + zeta * omega * B) * sw))
    }
}

/// The wind dismissal's complete 1D solve — the honest ride, the gust home,
/// the landing brake with its emergent bounce, and every clock. Internal,
/// not private, on the DragTuning precedent: the profile zoom's flick
/// dismissal (runWind) and the pending-invite card's (`.eventZoom`)
/// consume this SAME plan, so the two flights cannot drift. `u` is the
/// flying anchor's displacement below its slot, pt (positive = below);
/// clocks are flight seconds. See DragTuning's wind section for the design.
struct WindFlightPlan {
    // Pre-roll: a low slot's gap crossing — one constant-acceleration
    // piece from the release, ending velocity-matched at the slot's
    // doorstep (or at the braked catch's standoff). Hot entries coast
    // at their own speed (aPre 0), gentle ones ride a bounded assist,
    // the corner brakes. tCross 0 = no crossing (a top-row flight).
    var u0: CGFloat = 0, v0: CGFloat = 0
    var aPre: CGFloat = 0
    var tCross: TimeInterval = 0
    // Descent: the flick riding itself out against aDown, to tVertex —
    // from the release for a top-row dive (uD0 = u0, vD0 = v0), from
    // the slot for a low-slot dive after the pre-roll (0, vSlot).
    var uD0: CGFloat = 0, vD0: CGFloat = 0
    var aDown: CGFloat = 0
    var tVertex: TimeInterval = 0
    var uMax: CGFloat = 0
    // The gust: aUp against linear drag (rate lambda = aUp/terminal)
    // from rest at the vertex — speed saturates, so the brake's input
    // is bounded whatever the dive. Runs in APPROACH coordinates
    // (w = u·side, distance to the slot).
    var aUp: CGFloat = 0
    var lambda: CGFloat = 0
    var tHand: TimeInterval = 0     // gust→brake splice (0 = spring-only)
    var spring: WindSpring
    var tArrive: TimeInterval = 0   // the landing arrival (a low dive crosses the slot mid-flight; this is the RETURN)
    var tGeo: TimeInterval = 0      // geometry (size, x) completes by here
    var tPace: TimeInterval = 0     // atmosphere clock (backdrops, alphas)
    var tCondense: TimeInterval = 0 // condense/fold completes by here
    var tEnd: TimeInterval = 0      // hard landing commit
    var side: CGFloat = 1           // the approach side: sign of u entering the brake

    func state(at t: TimeInterval) -> (u: CGFloat, du: CGFloat) {
        if t < tCross {
            let tc = CGFloat(t)
            return (u0 + v0 * tc + aPre * tc * tc / 2, v0 + aPre * tc)
        }
        if t < tVertex {
            let tc = CGFloat(t - tCross)
            return (uD0 + vD0 * tc - aDown * tc * tc / 2, vD0 - aDown * tc)
        }
        if t < tHand, lambda > 0 {
            let tc = CGFloat(t - tVertex)
            let vT = aUp / lambda
            let e = exp(-lambda * tc)
            let w = uMax - vT * tc + vT / lambda * (1 - e)
            let dw = -vT * (1 - e)
            return (side * w, side * dw)
        }
        let s = spring.eval(CGFloat(t - tHand))
        return (side * s.u, side * s.du)
    }

    /// The landing settle-pop for the current state: the flying object
    /// swells with the very bounce it is riding — the spring's overshoot
    /// IS the pop's clock and decay — and relaxes to exact size with it.
    /// Gated to the BRAKE phase and keyed on the excursion past the slot
    /// on the approach side, clamped to the bounce cap: a low slot's
    /// whole crossing and ride live past-slot-side of the raw key (u
    /// deeply negative on approach, then below the slot on the ride),
    /// and either would swell the object from its first frame.
    func settlePop(u: CGFloat, at t: TimeInterval) -> CGFloat {
        guard t >= tHand else { return 1 }
        let past = min(max(0, -u * side), DragTuning.windBounceCap)
        return 1 + DragTuning.windLandScalePop * past / DragTuning.windBounceCap
    }

    /// True once the flight may commit: the hard stop, or true rest with
    /// the pace clock spent. Rest = SUB-DEVICE-PIXEL: the commit teleports
    /// whatever residual remains, so both exits bound it under one @3x
    /// pixel — a looser gate or a shorter tEnd IS the frame-visible snap.
    func shouldLand(elapsed: TimeInterval, u: CGFloat, du: CGFloat) -> Bool {
        elapsed >= tEnd
            || (elapsed >= tPace && elapsed > tArrive
                && abs(u) < 0.3 && abs(du) < 10)
    }

    /// The whole solve, from the release state. `u0`/`v0` are the flying
    /// anchor's displacement below the slot and its downward on-screen
    /// speed (the caller applies its own band slope + windFingerFollow);
    /// `fingerVy` drives the flick-fraction tempo lerps; `uCap` is the
    /// stage bound on u; `aboveScreenExtra` extends the climb for
    /// off-screen slots (DragTuning.aboveScreenTime at the caller).
    static func solve(u0: CGFloat, v0: CGFloat, fingerVy: CGFloat,
                      uCap: CGFloat, aboveScreenExtra: TimeInterval,
                      durationScale: Double) -> WindFlightPlan {
        let zeta = DragTuning.windLandDamping
        var plan = WindFlightPlan(spring: WindSpring(u0: 0, du0: 0, zeta: zeta, omega: 1))
        plan.u0 = u0
        plan.v0 = v0

        let f = DragTuning.smoothstep(
            (fingerVy - DragTuning.arcFlickFloor)
            / (DragTuning.arcFlickCeil - DragTuning.arcFlickFloor))

        // The ride the flick asks for from the release, through the
        // late-knee compressor — the at-or-above-slot dive's budget. A
        // below-the-release slot re-derives its own budget at the slot
        // (the hand-off branch): charging this one against the gap ate
        // the whole drama budget crossing to a low slot, which is why
        // the dive gate could never fire there.
        var tv = (DragTuning.windDiveTimeGentle
            + (DragTuning.windDiveTimeHard - DragTuning.windDiveTimeGentle)
            * TimeInterval(f)) * durationScale
        // The position factor: rides scale with the room below the SLOT
        // (windRoomRef) — 1 for upper-half slots, tapering as the home
        // sits lower, in both dive branches.
        let roomGain = min(max(uCap / DragTuning.windRoomRef, 0), 1)
        var depth = DragTuning.windRideCompress(v0 * CGFloat(tv) / 2) * roomGain
        if depth > 1 { tv = TimeInterval(2 * depth / v0) }
        // Routing: a ride ending meaningfully below the slot IS the story
        // (the dive); a slot below the release plays the SAME dive from
        // its own doorstep after the crossing; only the no-room corner
        // and the shallow residue fall to the springs.
        if u0 >= 0, v0 > 40, u0 + depth > DragTuning.windOvershoot, uCap - u0 > 24 {
            // Descent: the flick rides itself out — only the stage can
            // shorten it.
            plan.side = 1
            plan.uD0 = u0
            plan.vD0 = v0
            let room = uCap - u0
            if depth > room {
                depth = room
                tv = TimeInterval(2 * depth / v0)
            }
            plan.aDown = v0 / CGFloat(tv)
            plan.tVertex = tv
            plan.uMax = u0 + depth
            let climb = solveClimb(uMax: plan.uMax, f: f,
                                   aboveScreenExtra: aboveScreenExtra,
                                   durationScale: durationScale)
            plan.aUp = climb.aUp
            plan.lambda = climb.lambda
            plan.tHand = plan.tVertex + TimeInterval(climb.tc)
            plan.spring = landingSpring(u0: climb.splice.u,
                                        du0: min(climb.splice.du, -1))
        } else if u0 < 0 {
            // The slot hand-off: a low slot's flight is the top-row dive
            // played from ITS OWN doorstep. The pre-roll crosses the gap
            // ending at the slot velocity-matched — a hot entry coasts
            // at its own speed, a gentle one rides the assist up to the
            // crossing tempo, the two meeting continuously where the
            // coast makes the tempo — then the regular dive runs
            // verbatim on (0, vSlot): the compressor sizes the ride PAST
            // the slot, clamped by the room THIS slot has below it, the
            // from-rest gust climbs home in its designed regime, and the
            // brake's bounce stays emergent. (The v5 carry rode the
            // climb gust entered at launch speed instead: its terminal
            // is a speed FLOOR for a hot entry — drag pulls toward it,
            // never below — so every real flick crossed the gap at
            // ~1600pt/s however the tempo was solved: the second-row
            // dart, device video 2026-08-31. The energy must buy path
            // length; the ride past the slot is where it goes.)
            let g = -u0
            let ventry = max(v0, 1)
            let crossTempo = (DragTuning.windCrossTimeGentle
                + (DragTuning.windCrossTimeHard - DragTuning.windCrossTimeGentle)
                * TimeInterval(f)) * durationScale
                * TimeInterval(sqrt(max(g / DragTuning.windCrossRefGap, 0.2)))
            let coast = TimeInterval(g / ventry)
            var vSlot = ventry
            var tCross = coast
            var aPre: CGFloat = 0
            if coast > crossTempo {
                tCross = crossTempo
                aPre = 2 * (g - ventry * CGFloat(tCross)) / CGFloat(tCross * tCross)
                vSlot = ventry + aPre * CGFloat(tCross)
            }
            // The ride budget listens to the FELT flick — the release
            // speed, opened toward an assisted arrival by windAssistCarry,
            // through the progressive response (ordinary flicks composed,
            // the hard end untouched) — then the position factor scales
            // it, and the descent flies the honest kinematics of the
            // speed it actually has.
            let tv2 = (DragTuning.windDiveTimeGentle
                + (DragTuning.windDiveTimeHard - DragTuning.windDiveTimeGentle)
                * TimeInterval(pow(f, DragTuning.windLowRideResponse))) * durationScale
            let budget = max(ventry, vSlot * DragTuning.windAssistCarry)
            let trimIn = min(g / DragTuning.windLowTrimRamp, 1)
            let rideTrim = 1 + (DragTuning.windLowRideTrim - 1) * trimIn
            var past = DragTuning.windRideCompress(
                budget * CGFloat(tv2) / 2 * rideTrim) * roomGain
            past = min(past, uCap * 0.9)
            if past >= DragTuning.windLowRideFloor,
               uCap >= DragTuning.windLowRoomFloor {
                plan.side = 1
                plan.aPre = aPre
                plan.tCross = tCross
                plan.vD0 = vSlot
                let tDive = TimeInterval(2 * past / vSlot)
                plan.aDown = vSlot / CGFloat(tDive)
                plan.tVertex = tCross + tDive
                plan.uMax = past
                let climb = solveClimb(uMax: past, f: f,
                                       aboveScreenExtra: aboveScreenExtra,
                                       durationScale: durationScale,
                                       tempoScale: Double(
                                           1 + (DragTuning.windLowClimbTrim - 1) * trimIn))
                plan.aUp = climb.aUp
                plan.lambda = climb.lambda
                plan.tHand = plan.tVertex + TimeInterval(climb.tc)
                plan.spring = landingSpring(u0: climb.splice.u,
                                            du0: min(climb.splice.du, -1))
            } else {
                // The braked catch: nowhere to spend the flick below the
                // slot, so the crossing spends it — two-sided toward the
                // tempo (a hot entry brakes down to it, a gentle one is
                // assisted up, never below the catch floor), ending at
                // the brake's standoff, where the landing spring absorbs
                // the rest with its bounce clamped to the room that
                // exists.
                plan.side = -1
                let wBrake = min(DragTuning.windBrakeDistance, g * 0.4)
                let gGap = max(g - wBrake, 1)
                let tC = min(crossTempo,
                             TimeInterval(2 * gGap / (ventry + DragTuning.windCatchFloor)))
                plan.tCross = tC
                plan.aPre = 2 * (gGap - ventry * CGFloat(tC)) / CGFloat(tC * tC)
                let vCatch = ventry + plan.aPre * CGFloat(tC)
                plan.tVertex = tC
                plan.tHand = tC
                plan.spring = landingSpring(
                    u0: wBrake, du0: -vCatch,
                    cap: min(DragTuning.windBounceCap, max(uCap, 4) * 0.8))
            }
        } else {
            // No room to dive (the tight-headroom corner) or a hair past
            // the slot already: the envelope spring carries the residual,
            // its below-slot swing trimmed to the room the dive's uCap
            // clamp would have enforced.
            plan.side = 1
            var du0 = v0
            if u0 > 0, du0 > 0 {
                for _ in 0..<3 {
                    let probe = carrySpring(u0: u0, du0: du0, durationScale: durationScale)
                    let swing = self.swing(of: probe)
                    guard swing > uCap, swing > u0 + 1 else { break }
                    du0 *= max(uCap - u0, 0) / (swing - u0)
                }
            }
            plan.spring = carrySpring(u0: u0, du0: du0, durationScale: durationScale)
        }

        // Arrival: first slot reach, marched on the closed form from the
        // approach side (a heavily damped carry may only kiss the slot —
        // stop within 2pt of it then).
        let side = plan.side
        var probe = plan.tHand
        while probe < plan.tHand + 1.2 {
            if plan.state(at: probe).u * side <= 2 { break }
            probe += 0.004
        }
        plan.tArrive = probe
        // GEOMETRY finishes by the arrival: the bounce must play at final
        // size, pixel-exact against the slot — a scale outliving the
        // trajectory swallows the overshoot and oozes the landing. The
        // floor only bites near-slot rushes, whose bounce is too small
        // to mask.
        plan.tGeo = max(plan.tArrive * 0.92, 0.18 * durationScale)
        plan.tPace = max(plan.tArrive, DragTuning.windPaceFloor * durationScale)
        // The condense completes by the vertex — the landing overshoot is
        // never counter-clipped, and the climb flies a finished bare
        // card. Capped: a low slot's vertex lands late in a long flight,
        // and the fold must not stretch across the whole crossing.
        let vertexTime = plan.aDown > 0
            ? min(plan.tVertex, 0.28 * durationScale) : plan.tArrive * 0.55
        plan.tCondense = min(max(vertexTime, 0.12), max(plan.tArrive - 0.08, 0.1))
        // The hard stop sized to the spring's ACTUAL bounce — a quarter
        // cycle out plus the exponential ride down to a QUARTER POINT of
        // envelope, so even a tEnd exit commits sub-device-pixel. The
        // settle gate commits at true rest, usually before this.
        let springDu0 = plan.spring.omegaD * plan.spring.B
            - plan.spring.zeta * plan.spring.omega * plan.spring.A
        let bounce = excursion(u0: plan.spring.A, du0: springDu0,
                               zeta: plan.spring.zeta, omega: plan.spring.omega)
        let tail = TimeInterval(CGFloat.pi / (2 * plan.spring.omegaD)
            + log(max(bounce, 0.6) / 0.25) / (plan.spring.zeta * plan.spring.omega))
        plan.tEnd = max(plan.tArrive
            + min(max(tail, DragTuning.windSettleTail), 0.75) * durationScale,
            plan.tPace + 0.05)
        return plan
    }

    /// The trajectory's largest excursion past the slot for a candidate
    /// spring, sampled on the closed form — the solvers' shared probe.
    private static func excursion(u0: CGFloat, du0: CGFloat,
                                  zeta: CGFloat, omega: CGFloat) -> CGFloat {
        let side: CGFloat = u0 >= 0 ? 1 : -1
        let spring = WindSpring(u0: u0, du0: du0, zeta: zeta, omega: omega)
        var worst: CGFloat = 0
        var t: CGFloat = 0
        while t < 1.2 {
            worst = max(worst, -spring.eval(t).u * side)
            t += 0.004
        }
        return worst
    }

    /// The from-rest climb gust home over `uMax`: strength bisected for
    /// the tempo target, drag-saturated at the terminal so the brake's
    /// input stays bounded whatever the dive; the clamps bend the tempo
    /// rather than the physics. A deep dive keeps the tempo — the
    /// terminal stretches above the climb's required average speed, and
    /// the brake distance grows with the expected incoming speed so the
    /// catch's grip stays constant instead of scaling into a wall.
    /// Returns the solved gust with the MARCHED splice — exact even
    /// where a clamp bent the tempo (the nominal-uHand construction
    /// would pop the position a few points at the splice).
    private static func solveClimb(uMax: CGFloat, f: CGFloat,
                                   aboveScreenExtra: TimeInterval,
                                   durationScale: Double,
                                   tempoScale: Double = 1)
        -> (aUp: CGFloat, lambda: CGFloat, tc: CGFloat,
            splice: (u: CGFloat, du: CGFloat)) {
        let climbTime = CGFloat((DragTuning.windClimbTimeGentle
            + (DragTuning.windClimbTimeHard - DragTuning.windClimbTimeGentle)
            * TimeInterval(f)) * durationScale * tempoScale
            + aboveScreenExtra)
        let reqAvg = uMax * 0.85 / climbTime
        let uHand = min(max(DragTuning.windBrakeDistance,
                            reqAvg * DragTuning.windBrakeGrip),
                        uMax * 0.4)
        let cover = uMax - uHand
        let vT = max(DragTuning.windTerminal,
                     cover / climbTime * DragTuning.windTerminalStretch)
        // Distance the from-rest drag ballistic covers in tc under gust a.
        func covered(_ a: CGFloat, _ tc: CGFloat) -> CGFloat {
            let lam = a / vT
            return vT * tc - vT / lam * (1 - exp(-lam * tc))
        }
        var lo = DragTuning.windGustFloor
        var hi = DragTuning.windGustCap
        if covered(lo, climbTime) > cover {
            hi = lo // a short climb: the floor gust arrives early
        } else if covered(hi, climbTime) < cover {
            lo = hi // a huge climb: the cap gust arrives late
        } else {
            for _ in 0..<18 {
                let mid = (lo + hi) / 2
                if covered(mid, climbTime) < cover { lo = mid } else { hi = mid }
            }
        }
        let aUp = (lo + hi) / 2
        let lambda = aUp / vT
        func climb(_ tc: CGFloat) -> (u: CGFloat, du: CGFloat) {
            let e = exp(-lambda * tc)
            return (uMax - vT * tc + vT / lambda * (1 - e), -vT * (1 - e))
        }
        var tc: CGFloat = 0
        while tc < 1.5 {
            if climb(tc).u <= uHand { break }
            tc += 0.002
        }
        return (aUp, lambda, tc, climb(tc))
    }

    /// The dive's landing brake: stiffness from the arrival's own
    /// character (windBrakeRate · speed / distance, clamped), the bounce
    /// EMERGENT from the carried energy — soft arrivals barely bounce,
    /// hard ones visibly. Only a bounce past the cap is trimmed, by a
    /// one-sided stiffen (the braked catch narrows the cap to the room
    /// its slot actually has).
    private static func landingSpring(u0: CGFloat, du0: CGFloat,
                                      cap: CGFloat = DragTuning.windBounceCap) -> WindSpring {
        let zeta = DragTuning.windLandDamping
        let speed = max(-du0, 1)
        var omega = min(max(DragTuning.windBrakeRate * speed / max(u0, 24),
                            DragTuning.windOmegaFloor), DragTuning.windOmegaCap)
        if excursion(u0: u0, du0: du0, zeta: zeta, omega: omega) > cap {
            var lo = omega
            var hi = DragTuning.windOmegaCap
            for _ in 0..<14 {
                let mid = (lo + hi) / 2
                if excursion(u0: u0, du0: du0, zeta: zeta, omega: mid)
                    > cap { lo = mid } else { hi = mid }
            }
            omega = (lo + hi) / 2
        }
        return WindSpring(u0: u0, du0: du0, zeta: zeta, omega: omega)
    }

    /// Sizes the toward-the-slot carry (no dive): a long carry's
    /// overshoot barely responds to stiffness — the from-rest limit is a
    /// fixed FRACTION of the travel — so this holds the carry's envelope
    /// (ζω = 6.6/windCarrySettle, one felt tempo) and bisects DAMPING for
    /// the designed overshoot instead. Too little momentum to reach it at
    /// the liveliest damping just keeps that: smaller bounce, by physics.
    private static func carrySpring(u0: CGFloat, du0: CGFloat,
                                    durationScale: Double) -> WindSpring {
        let target = DragTuning.windOvershoot
        let envelope = 6.6 / CGFloat(DragTuning.windCarrySettle * durationScale)
        func overshoot(_ z: CGFloat) -> CGFloat {
            excursion(u0: u0, du0: du0, zeta: z, omega: envelope / z)
        }
        var lo = DragTuning.windLandDamping
        var hi: CGFloat = 0.99
        if overshoot(lo) < target {
            return WindSpring(u0: u0, du0: du0, zeta: lo, omega: envelope / lo)
        }
        for _ in 0..<16 {
            let mid = (lo + hi) / 2
            if overshoot(mid) > target { lo = mid } else { hi = mid }
        }
        let z = (lo + hi) / 2
        return WindSpring(u0: u0, du0: du0, zeta: z, omega: envelope / z)
    }

    /// The trajectory's largest same-side swing — how far a carry rides
    /// its launch beyond the release before the spring wins. The carry's
    /// stage clamp reads it to keep tight-headroom releases on screen.
    private static func swing(of spring: WindSpring) -> CGFloat {
        var worst: CGFloat = 0
        var t: CGFloat = 0
        while t < 1.2 {
            worst = max(worst, spring.eval(t).u)
            t += 0.004
        }
        return worst
    }
}

// MARK: - The squeeze landing

/// The squeeze landing's solve (see DragTuning's squeeze section). `k` is
/// the flying card's size relative to its slot — 1 is landed; clocks are
/// flight seconds. Pure math: the dismiss controller renders it.
struct SqueezeFlightPlan {
    let k0: CGFloat
    let tContact: TimeInterval  // the flight reaches the slot's size
    let tBottom: TimeInterval   // the dip bottoms out
    let tEnd: TimeInterval      // hard landing commit
    private let launch: CGFloat  // the launch's length
    private let cruise: CGFloat  // closing speed from the launch to contact, size/s
    private let ripple: WindSpring
    private let padKick: CGFloat // the pad's share of the arrival speed
    private let padRate: CGFloat
    private let restSpeed: CGFloat // the settle gate's bound, pt/s on this flight's clock

    init(k0 start: CGFloat, durationScale: Double) {
        let k0 = max(start, 1.0001)
        let scale = CGFloat(max(durationScale, 0.0001))
        let approach = CGFloat(DragTuning.squeezeApproachDuration) * scale
        let launch = min(CGFloat(DragTuning.squeezeLaunch) * scale, approach)
        // The launch covers cruise·launch/2, the cruise the rest.
        let cruise = (k0 - 1) / (approach - launch / 2)
        let omega = DragTuning.squeezeRippleOmega / scale
        let rate = DragTuning.squeezePadRate / scale
        // The ripple's share of the arrival is solved so the dip bottoms at
        // squeezeDepth: the dip only deepens with the share, from the pad's
        // own shallow one. An arrival too gentle for the depth gives the
        // ripple all of it and dips less; one too hard gives the pad all.
        var lo: CGFloat = 0, hi: CGFloat = 1
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            let dip = Self.dip(cruise: cruise, share: mid, omega: omega, rate: rate)
            if dip.depth < DragTuning.squeezeDepth { lo = mid } else { hi = mid }
        }
        let share = (lo + hi) / 2
        self.k0 = k0
        self.launch = launch
        self.cruise = cruise
        ripple = Self.ripple(cruise: cruise, share: share, omega: omega)
        padKick = (1 - share) * cruise
        padRate = rate
        restSpeed = 10 / scale
        tContact = TimeInterval(approach)
        tBottom = tContact + TimeInterval(
            Self.dip(cruise: cruise, share: share, omega: omega, rate: rate).t)
        tEnd = tContact + DragTuning.squeezeSettleCap * durationScale
    }

    private static func ripple(cruise: CGFloat, share: CGFloat, omega: CGFloat) -> WindSpring {
        WindSpring(u0: 0, du0: -share * cruise,
                   zeta: DragTuning.squeezeRippleDamping, omega: omega)
    }

    /// The landing `t` after contact, as the size's offset from the slot's
    /// and its rate: the ripple's spring plus the pad's critically damped
    /// brake, each struck with its share of the arrival speed.
    private static func landing(_ t: CGFloat, ripple: WindSpring,
                                kick: CGFloat, rate: CGFloat) -> (u: CGFloat, du: CGFloat) {
        let s = ripple.eval(t)
        let e = exp(-rate * t)
        return (s.u - kick * t * e, s.du - kick * (1 - rate * t) * e)
    }

    /// The dip's bottom: the rate's first zero, which the pad's own bottom
    /// (1/rate) and the ripple's (acos ζ / ω_d) bracket.
    private static func dip(cruise: CGFloat, share: CGFloat, omega: CGFloat,
                            rate: CGFloat) -> (t: CGFloat, depth: CGFloat) {
        let ripple = ripple(cruise: cruise, share: share, omega: omega)
        let kick = (1 - share) * cruise
        let pad = 1 / rate, spring = acos(ripple.zeta) / ripple.omegaD
        var lo = min(pad, spring), hi = max(pad, spring)
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if landing(mid, ripple: ripple, kick: kick, rate: rate).du < 0 { lo = mid } else { hi = mid }
        }
        let t = (lo + hi) / 2
        return (t, -landing(t, ripple: ripple, kick: kick, rate: rate).u)
    }

    /// The fold's share of the page, 1 from contact on. The renderer lerps
    /// the page onto the photo by it and THEN scales by the size, so the
    /// share that closes the page's edges at a level on-screen speed is the
    /// size's covered share x over the size itself: k·lerp(a, b, x/k) is
    /// k·a + x·(b − a), linear in time like the photo's own edges.
    func progress(at t: TimeInterval) -> CGFloat {
        guard t < tContact else { return 1 }
        let k = size(at: t).k
        return min(max((k0 - k) / ((k0 - 1) * k), 0), 1)
    }

    /// Size and its rate at flight time `t` — C¹ throughout: the launch's
    /// rate rises on a smoothstep, from rest to the cruise's speed with no
    /// corner at either end, and contact hands the landing that same speed.
    func size(at t: TimeInterval) -> (k: CGFloat, dk: CGFloat) {
        let t = CGFloat(max(t, 0)), contact = CGFloat(tContact)
        if t < launch {
            let x = t / launch, x2 = x * x
            return (k0 - cruise * launch * x2 * x * (1 - x / 2),
                    -cruise * x2 * (3 - 2 * x))
        }
        if t < contact {
            return (k0 - cruise * (t - launch / 2), -cruise)
        }
        let s = Self.landing(t - contact, ripple: ripple, kick: padKick, rate: padRate)
        return (1 + s.u, s.du)
    }

    /// The sideways travel still ahead, as a share of the launch offset.
    /// Perspective ties it to the size — (k − 1)/(k0 − 1) — and u²(2 − u)
    /// eases it in, so it leaves at the size's own pace and is spent, at
    /// zero speed, by contact. Nothing from contact on: the card meets its
    /// slot head-on, and the landing plays in the size alone.
    func travelLeft(k: CGFloat, at t: TimeInterval) -> CGFloat {
        guard t < tContact else { return 0 }
        let u = min(max((k - 1) / (k0 - 1), 0), 1)
        return u * u * (2 - u)
    }

    /// True once the flight may commit: the hard stop, or rest past the
    /// bottom at SUB-DEVICE-PIXEL on a card `extent` pt across — the commit
    /// teleports the residual (WindFlightPlan.shouldLand's bound, its speed
    /// on this flight's own clock: a stretched flight rests at the same
    /// point of its landing).
    func shouldLand(elapsed: TimeInterval, k: CGFloat, dk: CGFloat, extent: CGFloat) -> Bool {
        elapsed >= tEnd
            || (elapsed > tBottom && abs(k - 1) * extent < 0.3 && abs(dk) * extent < restSpeed)
    }
}

// MARK: - Host controller (the presenting side)

private extension UIView {
    ///The navigation bar of a stack hosted below this view, once it has one.
    var firstNavigationBar: UINavigationBar? {
        if let bar = self as? UINavigationBar { return bar }
        for view in subviews {
            if let bar = view.firstNavigationBar { return bar }
        }
        return nil
    }
}

final class ZoomHostController: UIViewController {

    /// The overlay container presentations run in (set by ZoomRootController).
    weak var rootController: ZoomRootController?

    private let contentHost: UIHostingController<AnyView>
    private let titleText: String?
    /// Registered `.zoomTransition` sources, in registration order.
    private var sources: [Weak<ZoomSourceMarkerView>] = []
    /// The source whose card the current presentation morphs around. The
    /// marker VIEW can be remounted by a covered-home re-render (the weak
    /// pointer dies), but the card's STATE object survives remounts — the
    /// accessor recovers the replacement by state IDENTITY (=== is exact),
    /// so setCardHidden/cardFrame/landing adoption never no-op against a
    /// dead pointer.
    private weak var activeSourceView: ZoomSourceMarkerView?
    private weak var activeSourceState: ZoomSourceState?
    var activeSource: ZoomSourceMarkerView? {
        get {
            if let v = activeSourceView { return v }
            guard let st = activeSourceState,
                  let revived = sources.compactMap(\.value).first(where: { $0.state === st })
            else { return nil }
            activeSourceView = revived
            return revived
        }
        set {
            activeSourceView = newValue
            activeSourceState = newValue?.state
        }
    }

    /// UIKit's `systemMinimumLayoutMargins` for a window-root controller on
    /// iPhone — the side margin a navigation bar's large title sits on.
    private static let systemSideMargin: CGFloat = 16

    /// A hosted stack draws its OWN navigation bar, and a bar takes the column
    /// its large title sits on from the layout margins it INHERITS, never from
    /// the screen. Inside a presented cover UIKit hands this controller's
    /// subtree a minimum of leading 0 / trailing 16 — sim-measured, and the
    /// asymmetry is the cover's own presentation geometry, frozen when the
    /// stack was hosted and never recomputed — so every view down to the bar
    /// arrives at 0 and the large title lays out flush on the screen edge. The
    /// same controller hosted in a tab inherits the full 16 and reads right,
    /// which is why only a presented stack shows it.
    ///
    /// The bar preserves its superview's margins, so restoring its own floor is
    /// enough. It is also the only rung of that chain we own — the two above it
    /// belong to SwiftUI's navigation representable, and the controller-level
    /// minimum is derived, not settable.
    private func pinNavigationBarMargins() {
        guard let bar = contentHost.view.firstNavigationBar else { return }
        var margins = bar.directionalLayoutMargins
        guard margins.leading < Self.systemSideMargin
                || margins.trailing < Self.systemSideMargin else { return }
        margins.leading = max(margins.leading, Self.systemSideMargin)
        margins.trailing = max(margins.trailing, Self.systemSideMargin)
        bar.directionalLayoutMargins = margins
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pinNavigationBarMargins()
    }

    init(root: AnyView, title: String?) {
        contentHost = UIHostingController(rootView: root)
        titleText = title
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The home's content, re-handed on every SwiftUI update. Structure is identical across
    /// updates, so SwiftUI diffs it and hosted @State survives — only the values change.
    func updateRoot(_ root: AnyView) {
        contentHost.rootView = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        // A real, fully system-managed large title: presentations never
        // touch the bar, so its scroll-collapse/blur behavior stays stock.
        if let titleText {
            navigationItem.title = titleText
            navigationItem.largeTitleDisplayMode = .always
        }

        addChild(contentHost)
        contentHost.view.backgroundColor = .clear
        contentHost.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentHost.view)
        NSLayoutConstraint.activate([
            contentHost.view.topAnchor.constraint(equalTo: view.topAnchor),
            contentHost.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            contentHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        contentHost.didMove(toParent: self)
    }

    // MARK: Source registry

    func register(_ marker: ZoomSourceMarkerView) {
        sources.removeAll { $0.value == nil || $0.value === marker }
        sources.append(Weak(marker))
    }

    func unregister(_ marker: ZoomSourceMarkerView) {
        sources.removeAll { $0.value == nil || $0.value === marker }
    }

    /// The tapped card's frame in `view` coordinates — the morph's start rect.
    var cardFrame: CGRect {
        guard let marker = activeSource else { return .zero }
        return marker.convert(marker.bounds, to: view)
    }

    /// The interactive dismiss hides the card for its whole duration so the
    /// dragged detail content is the only copy of it on screen. Unhiding
    /// bridges SwiftUI's async re-render with a UIKit landing overlay; the
    /// resting shadow swaps with the flight's rig in the same runloop turn —
    /// one CA transaction, no gap and no double-composite.
    func setCardHidden(_ hidden: Bool) {
        guard let marker = activeSource else { return }
        if !hidden { marker.showLandingOverlay() }
        marker.restingShadow.alpha = hidden ? 0 : 1
        marker.state?.isHidden = hidden
    }

    // MARK: Present (forwarded to the overlay root)

    func push(from marker: ZoomSourceMarkerView) {
        rootController?.present(from: marker)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        autoDriveIfRequested()
        #endif
    }

    #if DEBUG
    // Headless transition validation: the simulator offers no touch
    // injection, so launch arguments drive the morph instead.
    //   -morphSlowMotion  runs the window's layer clock at 1/10 speed so
    //                     `simctl io screenshot` bursts catch mid-flight frames
    //   -morphAutoOpen    taps the first registered card 1s after launch
    //   -morphAutoClose   then drives the Back-button pop
    //   -morphCancelDance deep-drag + cancel gesture before the pop
    //   -morphOpenCatchDance  seize the OPEN mid-flight, scrub, cancel
    //   -morphOpenCatchDismissDance  seize the open, then flick-dismiss
    //   -morphCatchDance  flick-dismiss, catch mid-air, cancel, then pop
    //   -morphFastFlickDance  hard-flick dismiss (the expansive fast path)
    //   -morphThrowCatchDance hard flick, catch mid-dive, cancel, then pop
    //   -morphScrollFirst  scroll home 400pt down before the auto-open
    //   -morphScrollY N    override the pre-scroll distance (default 400)
    //   -morphSourceIndex N  open the Nth registered card (default 0) —
    //                     low-slot flights need a card deeper in the scroll
    //   -morphFlickDragY N  fast-flick dance's pre-flick scrub (default 60)
    private var didArmAutoDrive = false

    private func autoDriveIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-morphSlowMotion") { view.window?.layer.speed = 0.1 }
        guard args.contains("-morphAutoOpen"), !didArmAutoDrive else { return }
        didArmAutoDrive = true
        if args.contains("-morphScrollFirst") {
            // Scroll the home down before opening, to validate the
            // inline-title/blur states through flights.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                func findScroll(_ v: UIView) -> UIScrollView? {
                    if let sv = v as? UIScrollView { return sv }
                    for sub in v.subviews { if let f = findScroll(sub) { return f } }
                    return nil
                }
                if let scroll = findScroll(view) {
                    // double(forKey:) coerces the launch-arg string; 0 = unset.
                    let override = UserDefaults.standard.double(forKey: "morphScrollY")
                    let dy = override != 0 ? override : 400
                    // Animated: runs the real scroll delivery path, so the
                    // nav bar's large-title tracking updates like a live drag.
                    scroll.setContentOffset(
                        CGPoint(x: 0, y: scroll.contentOffset.y + dy), animated: true)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            let index = UserDefaults.standard.integer(forKey: "morphSourceIndex")
            let list = sources.compactMap(\.value)
            guard let marker = list.indices.contains(index) ? list[index] : list.first
            else { return }
            push(from: marker)
        }
        if args.contains("-morphOpenCatchDance") || args.contains("-morphOpenCatchDismissDance") {
            // Push fires at +1s; with -morphSlowMotion the 0.4s open runs
            // ~4s wall — catch it ~40% in.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
                self?.rootController?.presentedDetail?.debugOpenCatchDance(
                    dismiss: args.contains("-morphOpenCatchDismissDance"))
            }
        }
        if args.contains("-morphCancelDance") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                self?.rootController?.presentedDetail?.debugCancelDance()
            }
        }
        if args.contains("-morphCatchDance") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                self?.rootController?.presentedDetail?.debugCatchDance()
            }
        }
        if args.contains("-morphFastFlickDance") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                self?.rootController?.presentedDetail?.debugFastFlickDance()
            }
        }
        if args.contains("-morphThrowCatchDance") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                self?.rootController?.presentedDetail?.debugThrowCatchDance()
            }
        }
        if args.contains("-morphAutoClose") {
            let closeDelay: TimeInterval = args.contains("-morphCatchDance") ? 16
                : args.contains("-morphThrowCatchDance") ? 16
                : args.contains("-morphFastFlickDance") ? 16 // after the dismissal lands (no-op pop)
                : args.contains("-morphCancelDance") ? 14 : 8
            DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay) { [weak self] in
                self?.rootController?.presentedDetail?.requestDismiss()
            }
        }
    }

    #endif
}

private struct Weak<T: AnyObject> {
    weak var value: T?
    init(_ value: T) { self.value = value }
}

// MARK: - Hero container

/// The UIKit-owned hero band that `ImageCarousel()` places inline in the
/// user's SwiftUI layout. SwiftUI always sees the RESTING crop size; the
/// flight crop is realized by the page images overflowing the container
/// downward (the crop's top edge stays put), so the crop morph animates on
/// the UIKit spring clock inside a layout SwiftUI never re-solves mid-flight.
final class ZoomHeroContainer: UIView {

    let carousel = UIScrollView()
    private(set) var pageImages: [UIImageView] = []
    private var flightConstraints: [NSLayoutConstraint] = []
    private var restingConstraints: [NSLayoutConstraint] = []
    /// Bottom-corner square-off bands, one per page — built only for a card
    /// that squares its own bottom (see the page loop). Empty otherwise, and
    /// every hero-radius write is then a no-op.
    private var bottomPatches: [UIView] = []
    /// Tall enough to clear the top radius's curvature (~1.53·r) and to hold
    /// its own corner pair without clamping.
    private static let bottomPatchHeight: CGFloat = 44

    private let aspect: CGFloat

    init(images: [UIImage], sourceAspect: CGFloat, cardBottomRadius: CGFloat) {
        aspect = sourceAspect
        super.init(frame: .zero)
        // Overflow must draw: nothing between the image views and the
        // hosting view may clip. The image views themselves DO clip — that
        // crop IS the hero crop.
        clipsToBounds = false
        carousel.clipsToBounds = false
        carousel.isPagingEnabled = true
        carousel.showsHorizontalScrollIndicator = false
        carousel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(carousel)

        let pages = UIStackView()
        pages.axis = .horizontal
        pages.spacing = 0
        pages.translatesAutoresizingMaskIntoConstraints = false
        carousel.addSubview(pages)

        NSLayoutConstraint.activate([
            carousel.topAnchor.constraint(equalTo: topAnchor),
            carousel.bottomAnchor.constraint(equalTo: bottomAnchor),
            carousel.leadingAnchor.constraint(equalTo: leadingAnchor),
            carousel.trailingAnchor.constraint(equalTo: trailingAnchor),

            pages.topAnchor.constraint(equalTo: carousel.contentLayoutGuide.topAnchor),
            pages.bottomAnchor.constraint(equalTo: carousel.contentLayoutGuide.bottomAnchor),
            pages.leadingAnchor.constraint(equalTo: carousel.contentLayoutGuide.leadingAnchor),
            pages.trailingAnchor.constraint(equalTo: carousel.contentLayoutGuide.trailingAnchor),
            pages.heightAnchor.constraint(equalTo: carousel.frameLayoutGuide.heightAnchor),
        ])

        for image in images {
            let page = UIView()
            page.clipsToBounds = false
            let iv = UIImageView(image: image)
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.layer.cornerRadius = ZoomStyle.cornerRadius
            iv.layer.cornerCurve = .continuous
            iv.translatesAutoresizingMaskIntoConstraints = false

            // The curtain: while the flight crop is active, sibling SwiftUI
            // content sits partially inside the crop band and would peek
            // below the image's edge as sliced text. This background-colored
            // strip covers the band; it fades with the flight springs.
            let curtain = UIView()
            curtain.backgroundColor = .systemBackground
            curtain.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(curtain)
            page.addSubview(iv)
            pages.addArrangedSubview(page) // must precede the cross-hierarchy width constraint

            let leading = iv.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: ZoomStyle.detailInset)
            let trailing = iv.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -ZoomStyle.detailInset)
            leadingInsets.append(leading)
            trailingInsets.append(trailing)
            NSLayoutConstraint.activate([
                leading, trailing,
                iv.topAnchor.constraint(equalTo: page.topAnchor),
                page.widthAnchor.constraint(equalTo: carousel.frameLayoutGuide.widthAnchor),

                curtain.topAnchor.constraint(equalTo: iv.bottomAnchor),
                curtain.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                curtain.trailingAnchor.constraint(equalTo: page.trailingAnchor),
                curtain.heightAnchor.constraint(equalToConstant: 1200),
            ])

            // A card that squares its own bottom needs the hero image to
            // square its own as it lands, or the reveal's new corners just
            // expose the image's old ones. A layer carries ONE radius, so the
            // square-off is ADDITIVE: this band republishes the image's
            // bottom strip at a radius of its own, over an inner copy pinned
            // to the image's exact frame (same size, same contentMode → the
            // same crop, pixel for pixel), and its own rounded top corners
            // sit under full-width image. Constraint-driven, so it rides the
            // crop morph for free — only the radius is ever animated.
            if cardBottomRadius != ZoomStyle.cornerRadius {
                let patch = UIView()
                patch.clipsToBounds = true
                patch.layer.cornerRadius = ZoomStyle.cornerRadius
                patch.layer.cornerCurve = .continuous
                patch.translatesAutoresizingMaskIntoConstraints = false
                let copy = UIImageView(image: image)
                copy.contentMode = iv.contentMode
                copy.translatesAutoresizingMaskIntoConstraints = false
                patch.addSubview(copy)
                page.addSubview(patch)
                NSLayoutConstraint.activate([
                    patch.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
                    patch.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
                    patch.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
                    patch.heightAnchor.constraint(equalToConstant: Self.bottomPatchHeight),

                    copy.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
                    copy.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
                    copy.topAnchor.constraint(equalTo: iv.topAnchor),
                    copy.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
                ])
                bottomPatches.append(patch)
            }
            // The crop, per state: resting fills the container; flight is the
            // source card's aspect, extending DOWNWARD past the container.
            restingConstraints.append(iv.bottomAnchor.constraint(equalTo: page.bottomAnchor))
            flightConstraints.append(iv.heightAnchor.constraint(
                equalTo: iv.widthAnchor, multiplier: sourceAspect))
            pageImages.append(iv)
            curtains.append(curtain)
        }
        // Born in flight crop; the animator swaps it mid-spring.
        NSLayoutConstraint.activate(flightConstraints)
        setProminent(true)
    }

    private var curtains: [UIView] = []
    private var leadingInsets: [NSLayoutConstraint] = []
    private var trailingInsets: [NSLayoutConstraint] = []

    /// Swaps the pixels a page shows while it is on screen — for a destination
    /// that EDITS its own hero (the photo editor replaces and crops the very
    /// image it flew in). Only the image changes: the page's frame, crop and
    /// every flight constraint are the geometry the morph is mid-way through,
    /// and are left untouched.
    func setImage(_ image: UIImage, at index: Int) {
        guard pageImages.indices.contains(index), pageImages[index].image !== image else { return }
        dissolve(out: pageImages[index])
        pageImages[index].image = image
        // The square-off band republishes the same strip, so it has to agree.
        if bottomPatches.indices.contains(index),
           let strip = bottomPatches[index].subviews.first as? UIImageView {
            dissolve(out: strip)
            strip.image = image
        }
    }

    /// Lays a view's outgoing pixels over it and fades them out, so the swap
    /// that follows is a dissolve and never a cut: it can land on the first
    /// frame of a collapse (an editor's Cancel hands its card's photo back),
    /// where a cut would read as a glitch in the flight. The cover is the
    /// view's own subview, so it rides the crop and the flight with it.
    private func dissolve(out view: UIImageView) {
        guard window != nil, let outgoing = view.image else { return }
        let cover = UIImageView(image: outgoing)
        cover.contentMode = view.contentMode
        cover.clipsToBounds = true
        cover.frame = view.bounds
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(cover)
        UIView.animate(withDuration: ZoomStyle.imageSwapDuration, delay: 0,
                       options: [.curveEaseOut, .allowUserInteraction]) {
            cover.alpha = 0
        } completion: { _ in
            cover.removeFromSuperview()
        }
    }

    /// Animatable: 1 while a flight crop owns the hero (content beneath is
    /// veiled), 0 at rest and through drags (the live screen shows normally).
    func setCurtainAlpha(_ alpha: CGFloat) {
        curtains.forEach { $0.alpha = alpha }
    }

    /// Animatable: the hero image's bottom radius — `ZoomStyle.cornerRadius`
    /// at rest, morphing to the card's own as a dismissal lands.
    func setBottomRadius(_ radius: CGFloat) {
        bottomPatches.forEach { $0.layer.cornerRadius = radius }
    }

    /// The live value (a folded flight writes its presentation value here).
    var bottomRadius: CGFloat {
        bottomPatches.first?.layer.cornerRadius ?? ZoomStyle.cornerRadius
    }

    /// Jumps to a page with no animation. The open calls this BEFORE the
    /// flight reads any geometry: the morph measures and flies whatever page
    /// is showing, so the card's page has to be in place first.
    func setPage(_ index: Int) {
        layoutIfNeeded() // the offset is in points; the page width must be real
        let width = carousel.bounds.width
        guard width > 0, pageImages.indices.contains(index) else { return }
        carousel.contentOffset.x = CGFloat(index) * width
    }

    /// Marks the page layout dirty so an ANIMATED layoutIfNeeded can carry
    /// a caught open's mid-crop frames back to the active constraint set
    /// (setCrop no-ops when the constraint set is already right, and a
    /// clean tree gives layoutIfNeeded nothing to re-solve).
    func setNeedsCropLayout() {
        pageImages.forEach { $0.superview?.setNeedsLayout() }
    }

    /// ImageCarousel's per-instance page padding (screen edge → image edge).
    func setHorizontalPadding(_ p: CGFloat) {
        leadingInsets.forEach { $0.constant = p }
        trailingInsets.forEach { $0.constant = -p }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var isFlightCrop: Bool { flightConstraints.first?.isActive == true }

    /// The hosting view: the prominence walk stops here (exclusive).
    weak var prominenceBoundary: UIView?
    private var prominent = false

    func setCrop(flight: Bool) {
        // A live crop SCRUB (the dive's clock) hands off here: clear it
        // and land directly on the requested constraint set.
        if !scrubConstraints.isEmpty {
            NSLayoutConstraint.deactivate(scrubConstraints)
            scrubConstraints.removeAll()
            NSLayoutConstraint.activate(flight ? flightConstraints : restingConstraints)
            if flight { setProminent(true) }
            return
        }
        guard isFlightCrop != flight else { return }
        NSLayoutConstraint.deactivate(flight ? restingConstraints : flightConstraints)
        NSLayoutConstraint.activate(flight ? flightConstraints : restingConstraints)
        if flight { setProminent(true) } // resting prominence is dropped at landing
    }

    private var scrubConstraints: [NSLayoutConstraint] = []

    /// Scrubs the crop morph on the DIVE'S OWN CLOCK — plain model writes
    /// each tick, no CA animation (a render-server crop interpolates one
    /// frame out of phase with the model writes; the card then isn't rigid
    /// frame-to-frame). fraction: 0 = resting crop, 1 = flight crop; any
    /// setCrop(flight:) call clears the scrub and takes over.
    func setCropScrub(_ fraction: CGFloat) {
        if scrubConstraints.isEmpty {
            NSLayoutConstraint.deactivate(flightConstraints)
            NSLayoutConstraint.deactivate(restingConstraints)
            scrubConstraints = pageImages.map {
                let c = $0.heightAnchor.constraint(equalToConstant: 0)
                c.isActive = true
                return c
            }
            setProminent(true) // the scrubbed crop overflows like the flight's
        }
        let resting = bounds.height
        for (i, c) in scrubConstraints.enumerated() {
            let flightHeight = pageImages[i].bounds.width * aspect
            c.constant = resting + (flightHeight - resting) * fraction
        }
        layoutIfNeeded()
    }

    /// While overflowing, the hero must draw ABOVE later SwiftUI siblings.
    /// zPosition only competes between siblings of one parent, so the
    /// elevation is applied along the WHOLE ancestor chain up to the
    /// hosting view: at whichever level the hero branch and the sibling
    /// content split, the hero side wins. At rest the elevation is dropped
    /// so user overlays stack naturally again.
    func setProminent(_ p: Bool) {
        prominent = p
        applyProminence()
    }

    /// Whether the flight crop actually hangs BELOW the resting slot.
    ///
    /// A source TALLER than the destination's resting crop overflows and has to
    /// draw over the screen's own content — that is what the elevation is for. A
    /// source SQUARER than the slot (a photo-grid cell landing in a 1.2 band)
    /// resolves entirely inside it and never overflows, so elevating it buys
    /// nothing and costs the destination its own on-image chrome: an `.overlay`
    /// on `ImageCarousel` overlaps the hero, so the elevation buries it for the
    /// whole flight and it only appears when the landing drops it again.
    ///
    /// Unmeasured (pre-layout) counts as overflowing: `layoutSubviews`
    /// re-asserts this the moment real bounds arrive, and the conservative
    /// answer keeps a tall source covered for those first frames.
    private var flightCropOverflows: Bool {
        let inset = leadingInsets.first?.constant ?? ZoomStyle.detailInset
        let imageWidth = bounds.width - 2 * inset
        guard imageWidth > 0, bounds.height > 0 else { return true }
        return imageWidth * aspect > bounds.height + 0.5 //Geometry: sub-point slack, not a real overhang
    }

    private func applyProminence() {
        let elevated = prominent && flightCropOverflows
        var v: UIView? = self
        while let cur = v, cur !== prominenceBoundary {
            cur.layer.zPosition = elevated ? 1 : 0
            v = cur.superview
        }
    }

    // The wrapper chain doesn't exist at init, and SwiftUI may rebuild
    // wrappers or reset layer state on its own passes — re-assert whenever
    // the hierarchy or layout changes.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyProminence()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyProminence()
    }
}

// MARK: - Detail controller (the presented screen)

final class ZoomDetailController: UIViewController {

    private let scrollView = UIScrollView()
    private let heroContainer: ZoomHeroContainer
    private var carousel: UIScrollView { heroContainer.carousel }
    private var pageImages: [UIImageView] { heroContainer.pageImages }

    let images: [UIImage]
    /// The source card's aspect, measured at push — the flight crop.
    let sourceAspect: CGFloat
    /// The source card's corner radii — the shape every flight lands on.
    let cardRadii: CardRadii
    private let detailHost: UIHostingController<AnyView>

    /// Drives the overlay presentation and its gesture dismissal.
    let dismissController = MorphDismissController()
    private let dismissPan = UIPanGestureRecognizer()

    // Drag state machine.
    private enum Axis { case vertical, horizontal }
    private var dragAxis: Axis?
    private var dragging = false
    private var landed = false // Only a landed screen is grabbable
    /// The screen's own view of its flight (`zoomFlight`): the dismiss
    /// controller marks it closing at every commit.
    let flight = ZoomFlightState()

    init(images: [UIImage], sourceAspect: CGFloat, cardRadii: CardRadii,
         detailContent: AnyView) {
        self.images = images
        self.sourceAspect = sourceAspect
        self.cardRadii = cardRadii
        let hero = ZoomHeroContainer(images: images, sourceAspect: sourceAspect,
                                     cardBottomRadius: cardRadii.heroBottom)
        heroContainer = hero
        detailHost = UIHostingController(rootView: AnyView(EmptyView()))
        super.init(nibName: nil, bundle: nil)
        // The user's builder IS the screen; ImageCarousel() inside it resolves
        // to this controller's hero container, and zoomDismiss runs the same
        // morph pop the Back button drives (or the squeeze landing).
        detailHost.rootView = AnyView(
            detailContent
                .environment(\.zoomHeroContainer, hero)
                .environment(\.zoomDismiss, ZoomDismissAction(
                    run: { [weak self] in self?.programmaticDismiss() },
                    isReady: { [weak self] in self?.takesDismiss ?? false }))
                .environment(\.zoomFlight, flight))
    }

    /// Whether a programmatic dismissal would be taken up right now.
    private var takesDismiss: Bool { landed && !dismissController.isInteracting }

    /// Programmatic dismissal (the X button / zoomDismiss). Ignored while a
    /// flight or drag already owns the screen, or before the open has landed.
    private func programmaticDismiss() {
        guard takesDismiss else { return }
        dismissController.dismissProgrammatically()
    }

    /// Internal entry for the DEBUG harness.
    func requestDismiss() { programmaticDismiss() }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The profile's top is systemBackground: .default re-adapts the bar
    /// the moment the profile takes status-bar authority
    /// (ZoomRootController.childForStatusBarStyle).
    override var preferredStatusBarStyle: UIStatusBarStyle { .default }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        dismissController.detail = self
        dismissPan.addTarget(self, action: #selector(handleDismissPan))
        dismissPan.delegate = self
        view.addGestureRecognizer(dismissPan)

        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        // The detail bar is invisible chrome, but automatic adjustment would
        // still reserve its height — content pins to the top SAFE AREA
        // instead (applyTopInset); bar chrome floats over content.
        scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(scrollView)

        addChild(detailHost)
        heroContainer.prominenceBoundary = detailHost.view
        detailHost.view.backgroundColor = .clear
        detailHost.sizingOptions = .intrinsicContentSize
        // The library owns the top clearance (applyTopInset). Without this,
        // the hosting view ALSO pads the content by its own propagated safe
        // area — doubling the gap.
        detailHost.safeAreaRegions = []
        detailHost.view.translatesAutoresizingMaskIntoConstraints = false
        // The hero's flight-crop overflow must not be clipped by the hosting
        // view or the scroll container.
        detailHost.view.clipsToBounds = false
        scrollView.clipsToBounds = false
        scrollView.addSubview(detailHost.view)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            detailHost.view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            detailHost.view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            detailHost.view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            detailHost.view.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            detailHost.view.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])
        detailHost.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyTopInset()
    }

    /// Status-bar-only clearance: the WINDOW's safe area top, not the view's
    /// (which includes the invisible navigation bar).
    private var didPinInitialOffset = false
    private func applyTopInset() {
        let top = view.window?.safeAreaInsets.top ?? view.safeAreaInsets.top
        guard scrollView.contentInset.top != top else { return }
        scrollView.contentInset.top = top
        scrollView.verticalScrollIndicatorInsets.top = top
        // Pin to the top only on FIRST layout: later safe-area changes
        // must not teleport a scrolled reader.
        if !didPinInitialOffset {
            didPinInitialOffset = true
            scrollView.contentOffset.y = -top
        }
    }

    /// The `landed` interactivity latch, driven explicitly by the flight
    /// completions — as an overlay child there are no navigation appearance
    /// callbacks to ride. Settles the hero to its resting state.
    func markLanded() {
        setHeroCrop(flight: false)
        setHeroCurtain(0)
        // At rest the hero no longer overflows, so it rejoins normal
        // sibling stacking.
        heroContainer.setProminent(false)
        landed = true
    }

    /// A dismissal owns the screen: only a catch may re-grab it.
    func markInFlight() { landed = false }

    /// Whether the open has landed and the screen is at interactive rest.
    var isLanded: Bool { landed }

    /// Whether the vertical scroll sits at (or within a hair of) its top.
    var isScrolledToTop: Bool {
        scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 2
    }

    /// Animated glide to the top, for programmatic dismissals from depth —
    /// the morph anchors on the hero, which must be back on screen.
    func glideToTop(then completion: @escaping () -> Void) {
        let top = CGPoint(x: 0, y: -scrollView.adjustedContentInset.top)
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.scrollView.contentOffset = top
        } completion: { _ in completion() }
    }

    // MARK: Morph hooks (used by the present morph and the dismissal flights)

    /// Positions the hero on the card's page (ZoomHeroContainer.setPage).
    func setHeroPage(_ index: Int) {
        heroContainer.setPage(index)
    }

    /// The hero image's RESTING height — valid under either active crop,
    /// without forcing a layout pass that would defeat the animated crop swap.
    var heroRestingHeight: CGFloat { heroContainer.bounds.height }

    /// The image on the currently visible carousel page — the one that flies
    /// home on an interactive dismiss.
    var currentPageImageView: UIImageView { pageImages[currentPageIndex()] }

    /// A page's image — what a close from a DIFFERENT page fades into
    /// mid-flight, so the landing matches the card underneath.
    func pageContent(_ index: Int) -> UIImage? {
        images.indices.contains(index) ? images[index] : nil
    }

    func currentPageIndex() -> Int {
        let width = max(carousel.bounds.width, 1)
        return min(max(Int(round(carousel.contentOffset.x / width)), 0), pageImages.count - 1)
    }

    /// The current page image's frame in `view` coordinates (resting crop).
    func currentHeroFrame() -> CGRect {
        view.layoutIfNeeded()
        let iv = currentPageImageView
        return iv.convert(iv.bounds, to: view)
    }

    /// Swaps the hero's active crop constraints. Call inside an animation
    /// block (followed by `layoutIfNeeded`) to animate the crop morph.
    func setHeroCrop(flight: Bool) {
        heroContainer.setCrop(flight: flight)
    }

    /// Animatable curtain over sibling content beneath the hero's crop band.
    func setHeroCurtain(_ alpha: CGFloat) {
        heroContainer.setCurtainAlpha(alpha)
    }

    /// Animatable: the hero image's own bottom radius, morphing to the card's
    /// alongside the reveal mask's (ZoomHeroContainer.setBottomRadius).
    func setHeroBottomRadius(_ radius: CGFloat) {
        heroContainer.setBottomRadius(radius)
    }
    var heroBottomRadius: CGFloat { heroContainer.bottomRadius }

    /// See ZoomHeroContainer.setNeedsCropLayout — the caught-open arm uses
    /// this so the grab beat's animated layout re-solves the folded crop.
    func setHeroNeedsCropLayout() {
        heroContainer.setNeedsCropLayout()
    }

    /// Per-tick crop scrub on the dive's clock (ZoomHeroContainer.setCropScrub).
    func setHeroCropScrub(_ fraction: CGFloat) {
        heroContainer.setCropScrub(fraction)
    }

    /// Deadens the destination content's touches for the open flight: the
    /// catchable open must not deliver mid-flight taps to controls
    /// hit-tested at their final full-screen geometry. The dismiss pan
    /// lives on the controller's root view, so catching stays live.
    func setContentTouchesEnabled(_ enabled: Bool) {
        detailHost.view.isUserInteractionEnabled = enabled
    }

    // MARK: Dismiss drag

    @objc private func handleDismissPan(_ pan: UIPanGestureRecognizer) {
        // Translation/velocity are read in WINDOW space (in: nil): the detail
        // view is the view being scaled by the drag, so measuring in it would
        // inflate the reported travel by 1/scale as the drag deepens.
        switch pan.state {
        case .changed:
            let t = pan.translation(in: nil)
            if dragAxis == nil {
                let vertical = abs(t.y) >= abs(t.x)
                let atTop = scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 1
                let canBegin = landed && !dragging && t.y > 0 && atTop

                if vertical, dismissController.catchFlight() {
                    // A flight in progress is catchable: seize it and
                    // continue as a live drag from the caught pose. Bypasses
                    // canBegin — `landed` is false mid-pop, and the scroll
                    // gates don't apply to a card that is already flying.
                    dragAxis = .vertical
                    dragging = true
                    // Zero the pan's ~10pt recognition slop so the pose
                    // departs from the caught frame under the finger — the
                    // regrab blend starts at exactly w = 0.
                    pan.setTranslation(.zero, in: nil)
                    return
                } else if vertical && canBegin {
                    dragAxis = .vertical
                    beginDrag()
                    // Same slop-zeroing on a fresh grab: the card departs
                    // from rest instead of popping the slop down in a frame.
                    pan.setTranslation(.zero, in: nil)
                    return
                } else {
                    dragAxis = .horizontal // Voided: horizontal belongs to the pager
                }
            }
            guard dragAxis == .vertical, dragging else { return }
            dismissController.updateDrag(translation: t)
        case .ended, .cancelled, .failed:
            let owned = dragAxis == .vertical && dragging
            dragAxis = nil
            guard owned else { return }
            // A pan the SYSTEM took away (Control Center, app switcher,
            // lock, incoming call) is not a release — never dismiss on it.
            endDrag(translation: pan.translation(in: nil),
                    velocity: pan.velocity(in: nil),
                    systemCancelled: pan.state != .ended)
        default:
            break
        }
    }

    private func beginDrag() {
        dragging = true
        prepareForCollapse()
        dismissController.beginDrag()
    }

    /// Settle the geometry the collapse flies from: pin the vertical scroll
    /// to its exact top (a grab or Back tap can land mid-bounce) and
    /// snap+freeze the carousel on its current page. Shared by the drag and
    /// the Back-button pop. Idempotent.
    func prepareForCollapse() {
        scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: false)
        // Freeze the vertical scroll for the rest of the touch, not just its
        // offset: its pan tracks simultaneously with the dismiss drag, and a
        // release flick would hand it deceleration that outlives the pinned
        // flight. Disabling mid-touch cancels the tracking; endDrag
        // re-enables on cancel.
        scrollView.isScrollEnabled = false
        let page = currentPageIndex()
        carousel.setContentOffset(CGPoint(x: CGFloat(page) * carousel.bounds.width, y: 0), animated: false)
        carousel.isScrollEnabled = false
    }

    /// Re-enables the scrolls prepareForCollapse froze — the open landing's
    /// counterpart to the drag-cancel completion's re-enable.
    func unfreezeScrolls() {
        scrollView.isScrollEnabled = true
        carousel.isScrollEnabled = true
    }

    #if DEBUG
    /// Replays the mid-air catch headlessly: flick-dismiss, seize the commit
    /// flight partway (catchFlight), scrub briefly, release below threshold —
    /// the caught pop must cancel cleanly back to fully presented.
    func debugCatchDance() {
        beginDrag()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            dismissController.updateDrag(translation: CGPoint(x: 0, y: 80))
            // Below fastFlickVelocity: this dance catches the STANDARD
            // collapse; debugThrowCatchDance covers the fast path's carry.
            endDrag(translation: CGPoint(x: 0, y: 80),
                    velocity: CGPoint(x: 0, y: 1000), systemCancelled: false)
            // With -morphSlowMotion the commit flight runs ~4.5s; catch at ~1/3.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
                guard dismissController.catchFlight() else { return }
                dragging = true
                dismissController.updateDrag(translation: CGPoint(x: 0, y: 30))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                    endDrag(translation: CGPoint(x: 0, y: 30),
                            velocity: .zero, systemCancelled: false)
                }
            }
        }
    }

    /// Replays the bug-report gesture headlessly: grab, scrub deep, scrub
    /// back up, release below threshold — a cancelled dismiss. Scrubs are
    /// instant transform writes; only the cancel spring is affected by
    /// -morphSlowMotion.
    func debugCancelDance() {
        beginDrag()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            dismissController.updateDrag(translation: CGPoint(x: 0, y: 260))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
                dismissController.updateDrag(translation: CGPoint(x: 0, y: 40))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                    endDrag(translation: CGPoint(x: 0, y: 40), velocity: .zero, systemCancelled: false)
                }
            }
        }
    }

    /// Replays a hard downward flick headlessly: shallow grab, release above
    /// fastFlickVelocity — must take the fast path.
    func debugFastFlickDance() {
        beginDrag()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            // -morphFlickDragY N scrubs deeper before the flick (default 60);
            // -morphFlickVelocity N overrides the release speed (default
            // 2200) — the arc's depth band is velocity-modulated, so the
            // harness must drive both edges. double(forKey:) coerces the
            // launch-arg string; 0 = unset.
            let override = UserDefaults.standard.double(forKey: "morphFlickDragY")
            let y = override != 0 ? override : 60
            let vOverride = UserDefaults.standard.double(forKey: "morphFlickVelocity")
            let vy = vOverride != 0 ? vOverride : 2200
            dismissController.updateDrag(translation: CGPoint(x: 0, y: y))
            endDrag(translation: CGPoint(x: 0, y: y),
                    velocity: CGPoint(x: 0, y: vy), systemCancelled: false)
        }
    }

    /// Catches the OPEN morph mid-flight, scrubs briefly, then releases —
    /// below threshold (the caught open must resolve as a cancelled
    /// dismissal, finishing the presentation) or, with `dismiss`, as a
    /// hard flick (the caught open must fly home and land pixel-exact).
    func debugOpenCatchDance(dismiss: Bool) {
        guard dismissController.catchFlight() else { return }
        dragging = true
        dismissController.updateDrag(translation: CGPoint(x: 0, y: 40))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            endDrag(translation: CGPoint(x: 0, y: 40),
                    velocity: dismiss ? CGPoint(x: 0, y: 2200) : .zero,
                    systemCancelled: false)
        }
    }

    /// Catches the fast path mid-DIVE (the ride-down beat), scrubs, and
    /// releases below threshold — must cancel back to fully presented, the
    /// same contract as catching the collapse (debugCatchDance).
    func debugThrowCatchDance() {
        beginDrag()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            dismissController.updateDrag(translation: CGPoint(x: 0, y: 60))
            endDrag(translation: CGPoint(x: 0, y: 60),
                    velocity: CGPoint(x: 0, y: 2200), systemCancelled: false)
            // With -morphSlowMotion the throw dive runs ~1.2s; catch inside it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                guard dismissController.catchFlight() else { return }
                dragging = true
                dismissController.updateDrag(translation: CGPoint(x: 0, y: 30))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                    endDrag(translation: CGPoint(x: 0, y: 30),
                            velocity: .zero, systemCancelled: false)
                }
            }
        }
    }
    #endif

    private func endDrag(translation t: CGPoint, velocity v: CGPoint, systemCancelled: Bool) {
        let progress = min(max(t.y / DragTuning.collapseDistance, 0), 1)
        // flick = the distance the touch would coast from its release velocity.
        let flick = DragTuning.projectedTravel(v.y)
        if !systemCancelled, progress > DragTuning.dismissThreshold || (t.y > 20 && flick > 90) {
            dragging = false
            dismissController.finishDismiss(translation: t, velocity: v)
        } else {
            dismissController.cancelDismiss(velocity: v) { [weak self] in
                guard let self else { return }
                dragging = false
                scrollView.isScrollEnabled = true
                carousel.isScrollEnabled = true
            }
        }
    }
}

extension ZoomDetailController: UIGestureRecognizerDelegate {
    // The dismiss pan observes alongside the scroll views' own pans; the
    // axis lock and scroll-top gate decide who owns any given drag.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

extension ZoomDetailController: UIScrollViewDelegate {
    // While a dismiss drag or its release flight owns the screen, the
    // vertical scroll stays pinned to its top so the screen moves as one
    // piece — isInteracting outlives `dragging` through the close flight.
    func scrollViewDidScroll(_ sv: UIScrollView) {
        guard sv === scrollView, dragging || dismissController.isInteracting else { return }
        let top = -sv.adjustedContentInset.top
        if sv.contentOffset.y != top { sv.contentOffset = CGPoint(x: 0, y: top) }
    }
}

// MARK: - Display corner estimate

/// Public-API estimate of the physical display's corner radius, which UIKit
/// does not expose. The reveal's corners animate to this value so they land
/// concentric with the screen's own — making the mask's removal at
/// completion invisible. Safe-area extents identify the hardware class;
/// unknown future rounded devices fall back to the modern 55pt. The lens
/// cover (LensCover.swift) lands its window on the same value.
func estimatedDisplayCornerRadius(around view: UIView) -> CGFloat {
    let insets = view.window?.safeAreaInsets ?? view.safeAreaInsets
    guard insets.bottom > 0 else { return 0 } // home-button device: square display
    // iPads: modern home-indicator models use ~18pt display corners; the
    // iPhone edge-class table below would misread them as 55.
    if UIDevice.current.userInterfaceIdiom == .pad { return 18 }
    let edge = max(insets.top, insets.left, insets.right)
    switch edge {
    case 62...: return 62       // 16 Pro / 17 class
    case 59..<62: return 55     // Dynamic Island / 14 Pro–16 class
    case 47..<59: return 47.33  // notch class (12–14)
    case 44..<47: return 39     // X / XS / 11 Pro class
    default: return 55
    }
}

// MARK: - Interactive dismiss

/// Owns the overlay presentation scene and drives every flight in it: the
/// open morph, the gesture-following dismissal (manipulated frame-by-frame
/// from the drag — not a percent scrub), release/cancel springs from
/// wherever the finger let go, and the programmatic (X-button) collapse.
/// The scene — scrim over the WHOLE nav view (bar included), receded home
/// plane, shadow host wrapping the masked detail — is built once at
/// presentation and persists until a dismissal lands, so dismissals arm
/// instantly. The open, cancel and collapse run on property animators, so a
/// new touch can seize the open or cancel mid-air (catchFlight); the dive,
/// wind and squeeze run on the `diveLink` display link, and every committed
/// dismissal refuses the grab. No UIKit transition machinery is
/// involved: the navigation bar is never told anything happened.
final class MorphDismissController: NSObject {

    weak var detail: ZoomDetailController?
    /// True from dismissal-begin (drag or programmatic) until it lands or
    /// cancels back to presented.
    private(set) var isInteracting = false

    private weak var root: ZoomRootController?
    private weak var home: ZoomHostController?
    /// The receding plane: the whole navigation controller's view, BAR
    /// INCLUDED — scaling it keeps the real title pinned to the home.
    private weak var homeView: UIView?
    private weak var detailView: UIView?
    private var scrim: UIView?
    private var shadowHost: UIView?
    private var maskView: SplitCornerView?
    /// The card's corner radii — the shape every flight lands on. Read from
    /// the detail (which took them from the marker at push).
    private var cardRadii: CardRadii { detail?.cardRadii ?? .uniform(ZoomStyle.cornerRadius) }
    private var sourceRect = CGRect.zero  // home card, root coords
    private var presentSourceRect = CGRect.zero // landing fallback if the card unmounts
    /// Opt-in (`zoomTransition(continuousCollapse:)`): releases fly the
    /// arc-less collapse wherever the card sits — see `finishDismiss`.
    var continuousCollapse = false
    /// Opt-in (`zoomTransition(windDismiss:)`): flick releases fly the
    /// one-piece wind trajectory — see `runWind`.
    var windDismiss = false
    /// Opt-in (`zoomTransition(squeezeLanding:)`): the button close lands
    /// with a squeeze — see `runSqueeze`.
    var squeezeLanding = false
    /// Opt-in (`zoomTransition(dismissDurationScale:)`): stretches every
    /// dismissal clock this scene runs — see `runCollapse`.
    var dismissDurationScale: Double = 1
    /// The hero's RESTING frame in detail coords, recorded at present time:
    /// a caught open arms the drag rule from this without forcing a layout
    /// pass mid-grab.
    private var presentRestingHeroRect = CGRect.zero
    /// The home scroll's offset at presentation: scaling the nav plane can
    /// drift its adjusted insets — re-pinned at rest and before landing
    /// measurement so the home's scroll position is provably preserved.
    private weak var homeScroll: UIScrollView?
    private var homeOffset = CGPoint.zero

    /// The recede, top-pinned: a plain center-anchored scale would move the
    /// nav plane's top edge down in window space, re-slicing the safe area
    /// (bar metrics and home scroll insets then drift by that amount).
    /// The compensating upward translation keeps the top edge glued to the
    /// screen top, so the bar's geometry is invariant through every recede.
    private func recedeTransform(_ k: CGFloat) -> CGAffineTransform {
        let h = homeView?.bounds.height ?? 0
        return CGAffineTransform(translationX: 0, y: -h * (1 - k) / 2)
            .scaledBy(x: k, y: k)
    }

    /// The top-pinned recede vacates height×(1−0.94) at the plane's bottom
    /// edge; growing the canvas to height/0.94 for the whole presentation
    /// lets it render that strip, so no content is cut off there. Only call
    /// with the transform at identity — setting frame under a live
    /// transform is undefined.
    private func setHomeCanvas(grown: Bool) {
        guard let root, let homeView else { return }
        let bounds = root.view.bounds
        let target = grown
            ? CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height / 0.94)
            : bounds
        guard homeView.frame != target else { return }
        homeView.frame = target
        homeView.layoutIfNeeded()
    }

    /// Re-fits the persistent scene after a container size change while at
    /// presented REST. Flights measure at arm time; mid-flight size changes
    /// are explicitly unsupported.
    private var lastRestSize = CGSize.zero
    func refreshRestGeometry() {
        guard let root, scrim != nil, !isInteracting,
              detail?.isLanded == true, let homeView else { return }
        let size = root.view.bounds.size
        guard size != lastRestSize else { return }
        lastRestSize = size
        homeView.transform = .identity
        setHomeCanvas(grown: true)
        homeView.transform = recedeTransform(0.94)
        pinHomeOffset()
    }

    private func pinHomeOffset() {
        guard let homeScroll, homeScroll.contentOffset != homeOffset else { return }
        homeScroll.setContentOffset(homeOffset, animated: false)
        homeScroll.layoutIfNeeded()
    }
    private var heroRect = CGRect.zero    // current page image, detail coords, resting crop
    private var anchor = CGPoint.zero     // drag scaling anchor: the image's center
    private var displayRadius: CGFloat = 0 // mask corners at full-screen

    // The card's overlay chrome, hosted ABOVE the flying detail at the
    // card's resting slot: alpha 0 through the drag, fading in with the
    // collapse spring, back out on cancel/catch.
    private var sceneOverlayHost: UIHostingController<AnyView>?
    // The LANDING shadow rig: the resting-shadow stack RIDING THE FLYING
    // CARD through commit flights. Slot-anchored fades ring the still-empty
    // slot (a phantom "card background"); anchored to the card there is
    // nothing to ring, by construction. Same class as the marker's
    // instance, so the landed rendering is identical and the completion
    // swaps rig → marker in ONE CA transaction. Deliberately cheap:
    // transform-driven against fixed shadowPaths — the spring animates it
    // inside the card's own animator (matched endpoints, same curve →
    // exact tracking), and the dive adds one transform write per tick.
    private var landingShadowRig: CardRestingShadowView?

    /// Installs the landing chrome copy and shadow rig at the card's
    /// resting slot geometry, above the flying detail. Alpha 0 through the
    /// drag; a commit seeds their shared transform on the flying window and
    /// they ride the card home (updateLandingRigs), fading in across the
    /// whole flight; cancel/catch retreat the alpha; the landing adopts the
    /// chrome as a bridge. Shared by the dismissal arm and the caught-open
    /// arm.
    private func installCardChrome() {
        guard let root, let marker = home?.activeSource else { return }
        // A shadow-less source builds no rig at all: every landingShadowRig
        // touch downstream is optional, so the whole flight simply carries
        // no card shadow — matching the marker it lands on.
        if marker.showsCardShadow {
            let rig = CardRestingShadowView(frame: sourceRect)
            rig.alpha = 0
            if let shadowHost {
                root.overlayContainer.insertSubview(rig, belowSubview: shadowHost)
            } else {
                root.overlayContainer.addSubview(rig)
            }
            landingShadowRig = rig
        }

        let overlay = UIHostingController(rootView: marker.cardOverlay())
        overlay.view.backgroundColor = .clear
        overlay.safeAreaRegions = []
        overlay.view.isUserInteractionEnabled = false
        overlay.view.frame = sourceRect
        overlay.view.alpha = 0
        root.overlayContainer.addSubview(overlay.view)
        sceneOverlayHost = overlay
    }

    // Catchable-flight machinery. The flight springs live on a property
    // animator; the landing commits only in the animator's .end completion,
    // so stopping the animator mid-air leaves the dismissal undecided and
    // the finger back in charge.
    private var flightAnimator: UIViewPropertyAnimator?
    /// The commit flights' racing mask (maskRaceDuration) — its own animator
    /// so a mid-race catch can fold the mask's on-screen pose into the
    /// model the same way the main flight folds.
    private var maskRaceAnimator: UIViewPropertyAnimator?
    /// The OPEN morph's animator — deliberately separate from
    /// flightAnimator (whose catch branch assumes an armed dismissal): a
    /// caught open must first build the drag rule's world
    /// (armFromCaughtOpen) before the shared catch tail runs.
    private var openAnimator: UIViewPropertyAnimator?
    /// Foreground force-lander for a backgrounding-stalled open (present).
    private var openForegroundObserver: NSObjectProtocol?

    private func retireOpenObserver() {
        if let obs = openForegroundObserver {
            NotificationCenter.default.removeObserver(obs)
            openForegroundObserver = nil
        }
    }
    private var coverFade: UIImageView? // mid-commit page-N cover, undone on catch
    private var regrabTransform: CGAffineTransform? // caught pose blend baseline
    private var regrabMaskFrame = CGRect.zero
    private var regrabMaskRadii = CardRadii.uniform(0)
    private var regrabHeroBottom = ZoomStyle.cornerRadius

    // MARK: Present (the open morph; builds the persistent scene)

    /// Builds the overlay scene in the root and flies the detail out of its
    /// card. Scrim, shadow host, and the receded home plane persist for the
    /// whole presentation; the mask is dropped at landing and re-created
    /// when a dismissal arms.
    func present(root: ZoomRootController, home: ZoomHostController,
                 detail: ZoomDetailController) {
        self.root = root
        self.home = home
        self.detail = detail
        // The scene is built in the ROOT plane (above the tab bar), while the
        // home keeps receding in its own — hence two containers from here on.
        let container = root.overlayContainer
        let navView = root.homePlane.view!
        homeView = navView

        let scrim = UIView(frame: container.bounds)
        scrim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrim.backgroundColor = .black
        scrim.alpha = 0
        container.addSubview(scrim)
        self.scrim = scrim

        // Shadow host: the reveal shadow cannot live on detailView itself
        // (its mask would clip it), so an unmasked parent carries it. With
        // no shadowPath the shadow derives from the rendered alpha — the
        // masked, transformed detail — hugging the reveal by construction.
        let shadowHost = UIView(frame: container.bounds)
        shadowHost.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shadowHost.layer.shadowColor = UIColor.black.cgColor
        shadowHost.layer.shadowRadius = ZoomStyle.flightShadowRadius
        shadowHost.layer.shadowOffset = ZoomStyle.flightShadowOffset
        container.addSubview(shadowHost)
        self.shadowHost = shadowHost

        // Record the home's scroll geometry before anything moves.
        func findScroll(_ v: UIView) -> UIScrollView? {
            if let sv = v as? UIScrollView { return sv }
            for sub in v.subviews { if let f = findScroll(sub) { return f } }
            return nil
        }
        homeScroll = home.view.flatMap(findScroll)
        // Grow the home canvas BEFORE recording or measuring anything: the
        // card's frame is top-anchored so it doesn't move, and growing
        // shifts the bottom adjusted inset — record the offset after it
        // settles.
        setHomeCanvas(grown: true)
        homeOffset = homeScroll?.contentOffset ?? .zero

        let detailView = detail.view!
        self.detailView = detailView
        shadowHost.addSubview(detailView)
        detailView.frame = shadowHost.bounds
        detailView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        detailView.layoutIfNeeded() // flight crop: hero matches the card's aspect
        // Open on the card's OWN page: everything below measures and flies
        // whatever page the hero is showing, so it has to be in place first.
        detail.setHeroPage(home.activeSource?.pageIndex ?? 0)

        // Start and end rects of the flight, both in root coordinates.
        sourceRect = container.convert(home.cardFrame, from: home.view)
        // The landing fallback must be the RESTING slot: a tap-to-open
        // measures the card mid-press (scale < 1, center-anchored), and a
        // dismissal landing on a pressed rect would snap up by the press
        // delta at teardown. Same center, unscaled size.
        let restingSize = home.activeSource?.bounds.size ?? sourceRect.size
        presentSourceRect = CGRect(
            x: sourceRect.midX - restingSize.width / 2,
            y: sourceRect.midY - restingSize.height / 2,
            width: restingSize.width, height: restingSize.height)
        #if DEBUG
        // Press-to-open seam: a pressed card should measure its SHRUNKEN
        // frame here (scale ~pressScale), so the morph launches from it.
        print(String(format: "PRESENT sourceRect=(%.1f, %.1f, %.1f, %.1f)",
                     sourceRect.minX, sourceRect.minY,
                     sourceRect.width, sourceRect.height))
        #endif
        let heroRect = detail.currentHeroFrame()
        displayRadius = estimatedDisplayCornerRadius(around: container)

        guard heroRect.width > 0, sourceRect.width > 0 else {
            // No usable hero geometry (content without an ImageCarousel, or
            // a zero-sized card): a morph would build a singular transform.
            // Present statically instead — same end state, no flight.
            detail.setHeroCrop(flight: false)
            detail.setHeroCurtain(0)
            home.setCardHidden(true)
            navView.transform = recedeTransform(0.94)
            scrim.alpha = 0.25
            shadowHost.layer.shadowOpacity = 0
            detail.markLanded()
            root.detailDidTakeStatusBar()
            return
        }

        // A uniform scale maps the flight-crop hero exactly onto the card
        // (identical aspect), so the first frame is pixel-identical to what
        // was already on screen — the swap is invisible.
        let s = sourceRect.width / heroRect.width
        let viewCenter = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let heroCenter = CGPoint(x: heroRect.midX, y: heroRect.midY)
        detailView.transform = CGAffineTransform(
            translationX: sourceRect.midX - viewCenter.x - s * (heroCenter.x - viewCenter.x),
            y: sourceRect.midY - viewCenter.y - s * (heroCenter.y - viewCenter.y)
        ).scaledBy(x: s, y: s)

        // Everything outside the hero image is masked away at t = 0; the
        // mask growing to full bounds IS the screen expanding outward from
        // the moving image (mask coords are pre-transform: radius / s).
        // Layered so the young sheet can be translucent without ever fading
        // the hero: the root only shapes the reveal, `surround` is the
        // expanding sheet, and `heroPatch` rides exactly over the hero
        // image at full alpha. Both patch endpoints animate in the same
        // spring block as the root, so it tracks the hero exactly.
        // A source that handed over four corners leaves from them, as the
        // card wears them at this instant: a pressed card's corners are
        // pressed with it, so they scale by the card's RESTING width, not
        // the measured one. Every other source leaves from the library's
        // radius.
        let launchRadii = home.activeSource?.opensOnCardRadii == true
            ? detail.cardRadii.scaled(by: restingSize.width / heroRect.width)
            : CardRadii.uniform(ZoomStyle.cornerRadius / s)
        let mask = CornerClipView(frame: heroRect, radii: launchRadii)
        let surround = UIView(frame: mask.content.bounds)
        surround.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surround.backgroundColor = .black
        surround.alpha = 0.55
        mask.content.addSubview(surround)
        let heroPatch = UIView(frame: CGRect(origin: .zero, size: heroRect.size))
        heroPatch.backgroundColor = .black
        mask.content.addSubview(heroPatch)
        detailView.mask = mask

        detail.setHeroCrop(flight: false) // crop morph animates with the spring
        home.setCardHidden(true) // never a duplicate card beneath the flight

        // The shadow fades in quickly at lift-off (a layer property
        // UIView.animate cannot drive); at landing the reveal covers the
        // screen so the shadow sits entirely offscreen.
        let lift = CABasicAnimation(keyPath: "shadowOpacity")
        lift.fromValue = 0
        lift.toValue = ZoomStyle.flightShadowOpacity
        lift.duration = 0.18
        shadowHost.layer.shadowOpacity = ZoomStyle.flightShadowOpacity
        shadowHost.layer.add(lift, forKey: "shadowLift")

        // The sheet turns solid on its own quick clock, well before the
        // spring settles: translucent at lift-off, opaque by mid-flight.
        UIView.animate(withDuration: 0.15, delay: 0, options: [.curveEaseOut]) {
            surround.alpha = 1
        }

        // The hero's resting frame, recorded for the patch's endpoint and
        // for arming a caught open without forcing layout mid-grab.
        let restingHero = CGRect(x: heroRect.minX, y: heroRect.minY,
                                 width: heroRect.width,
                                 height: detail.heroRestingHeight)
        presentRestingHeroRect = restingHero
        // The property animator leaves the animated subtree's touches live
        // (that is what makes the open catchable) — freeze the scrolls AND
        // deaden the content's own touches for the flight; only the dismiss
        // pan (on the controller's root view) stays live. The landing
        // completion (and a catch) re-enables.
        detail.prepareForCollapse()
        detail.setContentTouchesEnabled(false)

        // The open flies on a property animator (0.4s/0.9 spring) so a
        // touch can seize the card mid-open (catchFlight's open branch).
        let spring = UISpringTimingParameters(dampingRatio: 0.9,
                                              initialVelocity: .zero)
        let animator = UIViewPropertyAnimator(duration: 0.4, timingParameters: spring)
        animator.addAnimations {
            detailView.transform = .identity
            detail.setHeroCurtain(0) // content beneath fades in with the expansion
            detailView.layoutIfNeeded()
            mask.frame = detailView.bounds
            // The patch's frame in mask coords is (hero − mask.origin),
            // with its height following the crop morph to the RESTING crop:
            // every animated term is linear in the same spring progress, so
            // the patch covers the image's animated frame exactly at every
            // tick.
            heroPatch.frame = restingHero
            // Corners grow from the card's radius to the display's own,
            // staying concentric with the screen.
            mask.setRadii(.uniform(self.displayRadius))
            navView.transform = self.recedeTransform(0.94)
            scrim.alpha = 0.25
        }
        animator.addCompletion { [weak self] position in
            // .current = the open was caught mid-flight: the drag owns the
            // card now; nothing lands and nothing retires.
            guard let self, position == .end else { return }
            openAnimator = nil
            retireOpenObserver()
            detail.unfreezeScrolls()
            detail.setContentTouchesEnabled(true)
            // Presented rest state: scrim + recede HOLD (the held plane);
            // only the mask retires until a dismissal arms.
            detailView.mask = nil
            shadowHost.layer.shadowOpacity = 0
            // The recede's safe-area reprojection can drift the home
            // scroll's adjusted insets — re-pin the original offset.
            self.pinHomeOffset()
            #if DEBUG
            if let sv = self.homeScroll {
                print(String(format: "PRESENTED homeOffset=%.1f pinned=%.1f inset=%.1f",
                             sv.contentOffset.y, self.homeOffset.y,
                             sv.adjustedContentInset.top))
            }
            #endif
            detail.markLanded()
            self.root?.detailDidTakeStatusBar()
        }
        openAnimator = animator
        animator.startAnimation()
        // Early status-bar hand-off (statusBarHandOffDelay): the sheet
        // covers the bar well before the spring settles. Guarded so a catch
        // inside the beat leaves the bar with the home until the caught
        // gesture settles.
        let barClock = Double(detailView.window?.layer.speed ?? 1)
        DispatchQueue.main.asyncAfter(
            deadline: .now() + DragTuning.statusBarHandOffDelay / max(barClock, 0.001)
        ) { [weak self] in
            guard let self, openAnimator === animator,
                  animator.state == .active else { return }
            root.detailDidTakeStatusBar()
        }
        // Backgrounding mid-open strips the CA animations and stalls the
        // animator (.active, completion never firing) — force-land the
        // stalled open the moment the app foregrounds.
        openForegroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main) { [weak self] _ in
            guard let self, openAnimator === animator,
                  animator.state == .active else { return }
            animator.stopAnimation(false)
            animator.finishAnimation(at: .end)
        }
        // FAIL-SAFE twin of armWatchdog for the open: if the completion
        // never fires, the presentation would never mark landed — force-
        // land the same animator. A caught open nils openAnimator,
        // disarming this; the margin runs on the wall clock, scaled by the
        // debug slow-motion.
        let clock = Double(detailView.window?.layer.speed ?? 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4 / max(clock, 0.001)) { [weak self] in
            guard let self, openAnimator === animator,
                  animator.state == .active else { return }
            animator.stopAnimation(false)
            animator.finishAnimation(at: .end)
        }
    }

    /// True while the live flight is a COMMIT (an actual dismissal, any
    /// path); false for the cancel spring. Committed dismissals are
    /// deliberately un-catchable — only the open and the cancel spring can
    /// be seized.
    private var flightIsDismissal = false

    // MARK: Dismissal arming

    /// Re-arms the persistent scene for a dismissal: settles the detail's
    /// scroll geometry, measures the flight's endpoints, and installs the
    /// closing mask and the landing chrome copy. Idempotent per dismissal.
    /// Hands the card the page the destination is on, at ARM time — the card
    /// is hidden from the open until the landing, so SwiftUI has the whole
    /// flight to settle its carousel there and the reveal is already right.
    /// The page cannot change after this: an armed dismissal owns the screen
    /// and the hero's scroll is frozen. Unbound sources hold a `.constant`,
    /// where this writes nothing.
    private func handCardItsPage() {
        guard let marker = home?.activeSource, let detail else { return }
        let page = detail.currentPageIndex()
        guard marker.page.wrappedValue != page else { return }
        marker.page.wrappedValue = page
    }

    private func armDismissal() {
        guard let detail, let detailView, let root else { return }
        // The scene stays in its current plane through the whole interactive
        // phase: the drag reveals the tab bar BEHIND the shrinking screen,
        // fading in with the receded home as the scrim clears. Everything
        // measured and installed below stays valid if a commit later drops
        // the scene behind the bar (dropBehindBarIfLandingNeedsIt) — the
        // swap re-anchors each scene view to its exact screen rect, and the
        // flight math is relative to those anchors.
        detail.prepareForCollapse()
        detail.markInFlight()
        handCardItsPage()
        // Measure the landing target AS IF the home plane were at identity:
        // the scene holds the 0.94 recede while presented, but the collapse
        // spring expands the plane back to identity in the same flight — a
        // target measured through the held scale would snap at reveal.
        pinHomeOffset() // land on the geometry the user left, drift-free
        let held = homeView?.transform ?? .identity
        homeView?.transform = .identity
        sourceRect = root.overlayContainer.convert(home?.cardFrame ?? .zero, from: home?.view)
        homeView?.transform = held
        // A covered home may re-render and unmount the source card (weak
        // marker dies) — collapse toward where the card WAS rather than
        // into a zero rect at the origin.
        if sourceRect.width < 1 {
            sourceRect = presentSourceRect
            #if DEBUG
            print("ARMFALLBACK marker dead, using presentSourceRect")
            #endif
        }
        #if DEBUG
        print(String(format: "ARM minY=%.2f", sourceRect.minY))
        #endif
        heroRect = detail.currentHeroFrame()
        anchor = CGPoint(x: heroRect.midX, y: heroRect.midY)

        let mask = SplitCornerView(card: cardRadii)
        mask.apply(frame: detailView.bounds, radii: .uniform(displayRadius))
        detailView.mask = mask
        maskView = mask

        // Card overlay chrome copy at the card's resting slot, invisible
        // until a commit spring raises it (the resting shadow needs no
        // copy — the marker's own instance rides the same springs).
        installCardChrome()
    }

    /// A live drag grabbed the card: arm the scene and play the grab beat
    /// (shadow up, scrim lightened a touch; both then hold for the drag).
    func beginDrag() {
        guard !isInteracting else { return }
        isInteracting = true
        armDismissal()
        liftShadow(over: 0.15)
        UIView.animate(withDuration: 0.15) {
            self.scrim?.alpha = DragTuning.dragScrimAlpha
        }
    }

    /// The X button / zoomDismiss: the same collapse, self-driven — a tap
    /// carries no momentum, so no bounce is earned (buttonDamping). A
    /// `squeezeLanding` source supplies its own and lands with a squeeze.
    func dismissProgrammatically() {
        guard !isInteracting else { return }
        isInteracting = true
        detail?.markInFlight() // no drags may start during the glide below
        detail?.flight.isClosing = true // committed: the screen retires its own chrome now, not at the landing
        let collapse = { [weak self] in
            guard let self else { return }
            armDismissal()
            flightIsDismissal = true
            shadowHost?.layer.shadowOpacity = ZoomStyle.flightShadowOpacity
            if squeezeLanding {
                runSqueeze()
            } else {
                runCollapse(velocity: .zero,
                            duration: DragTuning.buttonFlightDuration,
                            damping: DragTuning.buttonDamping)
            }
        }
        // A bar-band landing drops behind the bar a turn EARLY. The swap
        // re-parents a hosted SwiftUI screen, which costs a layout pass,
        // and on THIS path — a tap launching a clock-driven flight from
        // rest — paying it in the spring's own turn was measured to read as
        // a jump. A gesture release pays the same cost at finishDismiss
        // instead and gets away with it: the spring's animations only begin
        // at that turn's commit, after the layout pass, so the cost holds
        // the finger's just-released pose a beat rather than skipping into
        // the curve — and no earlier seam exists there, since a swap before
        // the commit would show the bar mid-drag, the exact look this
        // policy removes. runCollapse's own swap then finds the scene
        // already there. The slot is measured with a pinned home offset
        // through an identity home plane — the same two-part normalization
        // armDismissal bakes into sourceRect, so the two band decisions
        // cannot disagree.
        if let root, let home {
            pinHomeOffset()
            let held = homeView?.transform ?? .identity
            homeView?.transform = .identity
            let slot = root.overlayContainer.convert(home.cardFrame, from: home.view)
            homeView?.transform = held
            dropBehindBarIfLandingNeedsIt(
                slot: slot.width < 1 ? presentSourceRect : slot)
        }
        // A scrolled detail must return to its top before the morph (the
        // hero is the flight's anchor) — glide there instead of teleporting.
        if detail?.isScrolledToTop == false {
            detail?.glideToTop(then: collapse) // already a turn away
        } else {
            DispatchQueue.main.async(execute: collapse)
        }
    }

    func updateDrag(translation t: CGPoint) {
        guard let pose = dragPose(for: t) else { return }
        detailView?.transform = pose.transform
        maskView?.apply(frame: pose.maskFrame, radii: pose.maskRadii)
        detail?.setHeroBottomRadius(pose.heroBottom)
        // System-zoom behavior: the underlying home plane HOLDS its
        // presented recede (0.94) and dim for the entire interactive phase —
        // releasing them is the commit's job; a cancel leaves a plane that
        // never moved.
    }

    /// The collapse's landing geometry: the current hero projected to the
    /// flight crop (the crop extends DOWNWARD; the top edge stays put) and
    /// the uniform scale that maps it onto the home card. Shared by the
    /// dive's racing mask and the collapse spring so the two can never
    /// diverge.
    private func flightTarget() -> (hero: CGRect, scale: CGFloat)? {
        guard let detail, heroRect.width > 0 else { return nil }
        let hero = CGRect(x: heroRect.minX, y: heroRect.minY,
                          width: heroRect.width,
                          height: heroRect.width * detail.sourceAspect)
        return (hero, sourceRect.width / hero.width)
    }

    /// The on-screen rect of a detail-coordinate rect under a (uniform
    /// scale + translation) view transform — the flying window's screen
    /// frame. Pure model math: no layout, no presentation reads.
    private func screenWindow(of rect: CGRect, under tr: CGAffineTransform,
                              in detailView: UIView) -> CGRect {
        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let mid = CGPoint(x: c.x + tr.a * (rect.midX - c.x) + tr.tx,
                          y: c.y + tr.d * (rect.midY - c.y) + tr.ty)
        return CGRect(x: mid.x - rect.width * tr.a / 2,
                      y: mid.y - rect.height * tr.d / 2,
                      width: rect.width * tr.a, height: rect.height * tr.d)
    }

    /// Landing on a DIFFERENT page than the one flying: the flying page
    /// fades into the card's own image mid-flight; geometry is unaffected.
    /// A card whose page follows the destination (zoomTransition(page:))
    /// never takes this path — it lands on the very page in the air.
    /// Shared by the collapse flights and the wind flight; nil when the
    /// pages already agree.
    private func installCoverFade() -> UIImageView? {
        guard let detail, let home else { return nil }
        let landingPage = home.activeSource?.pageIndex ?? 0
        guard detail.currentPageIndex() != landingPage,
              let landing = detail.pageContent(landingPage) else { return nil }
        let page = detail.currentPageImageView
        let fade = UIImageView(image: landing)
        fade.contentMode = .scaleAspectFill
        fade.clipsToBounds = true
        fade.layer.cornerRadius = page.layer.cornerRadius
        fade.layer.cornerCurve = .continuous
        fade.frame = page.bounds
        fade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fade.alpha = 0
        page.addSubview(fade)
        return fade
    }

    /// Points the landing rigs — shadow AND card-chrome copy — at a window:
    /// one transform each against their SHARED fixed sourceRect geometry,
    /// so shadowPaths never mutate mid-flight.
    private func updateLandingRigs(window: CGRect) {
        let k = window.width / max(sourceRect.width, 1)
        let tr = CGAffineTransform(
            translationX: window.midX - sourceRect.midX,
            y: window.midY - sourceRect.midY).scaledBy(x: k, y: k)
        landingShadowRig?.transform = tr
        sceneOverlayHost?.view.transform = tr
    }

    /// The drag rule as a pure pose: transform + mask for a given finger
    /// translation, including any live regrab blend. Shared by the live
    /// drag (updateDrag) and the throw's ghost finger (diveTick), which
    /// replays this same rule along the momentum's decay — a fast dive is
    /// pixel-equivalent to a slow drag at every height.
    private func dragPose(for t: CGPoint)
        -> (transform: CGAffineTransform, maskFrame: CGRect,
            maskRadii: CardRadii, heroBottom: CGFloat)? {
        guard let detailView else { return nil }
        let progress = min(max(t.y / DragTuning.collapseDistance, 0), 1)
        let offset = CGSize(
            width: DragTuning.rubberBand(t.x, limit: 160, response: 0.8),
            height: t.y >= 0
                ? DragTuning.rubberBand(t.y, limit: 700, response: 1)
                : DragTuning.rubberBand(t.y, limit: 80, response: 0.9)) // upward fights back hard
        // Shrink toward minDragScale with progress, anchored at the image
        // center, plus the rubber-banded finger offset.
        let k = 1 - (1 - DragTuning.minDragScale) * progress
        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        var transform = CGAffineTransform(
            translationX: (anchor.x - c.x) * (1 - k) + offset.width,
            y: (anchor.y - c.y) * (1 - k) + offset.height
        ).scaledBy(x: k, y: k)
        // The mask closes linearly from full-screen onto the image's frame
        // (cropping the chrome away), corners easing from the display's
        // radius to the image's. Progress is clamped, so dragging past
        // collapseDistance never shrinks the reveal below the image.
        var maskFrame = DragTuning.lerp(detailView.bounds, heroRect, progress)
        var maskRadii = CardRadii.lerp(.uniform(displayRadius), cardRadii, progress)
        // The image's own bottom corners square off on the same progress —
        // the reveal alone would only expose the round ones underneath.
        var heroBottom = DragTuning.lerp(ZoomStyle.cornerRadius, cardRadii.heroBottom, progress)
        // A caught flight re-enters the drag from wherever the card was
        // seized: blend from the caught pose onto the drag rule over the
        // first ~120pt of new finger travel — no jump at the catch instant.
        // (Transforms here are uniform scale + translation, so component
        // lerp is well-defined.)
        if let base = regrabTransform {
            let w = min(1, (abs(t.x) + abs(t.y)) / 120)
            transform = CGAffineTransform(
                a: DragTuning.lerp(base.a, transform.a, w), b: 0, c: 0,
                d: DragTuning.lerp(base.d, transform.d, w),
                tx: DragTuning.lerp(base.tx, transform.tx, w),
                ty: DragTuning.lerp(base.ty, transform.ty, w))
            maskFrame = DragTuning.lerp(regrabMaskFrame, maskFrame, w)
            maskRadii = CardRadii.lerp(regrabMaskRadii, maskRadii, w)
            heroBottom = DragTuning.lerp(regrabHeroBottom, heroBottom, w)
            if w >= 1 { regrabTransform = nil }
        }
        return (transform, maskFrame, maskRadii, heroBottom)
    }

    #if DEBUG
    // ── Frame-pacing probe (-morphPerfProbe): measures UI-thread frame
    // delivery through a dismissal at FULL speed — the ground truth for
    // "jitter". Prints per-hitch timing relative to the release, plus
    // the dive tick's own worst-case cost. ──
    private var perfLink: CADisplayLink?
    private var perfStamps: [CFTimeInterval] = []
    private var perfMarks: [(String, CFTimeInterval)] = []
    var perfWorstTickCost: Double = 0

    private var perfProbeEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-morphPerfProbe")
    }

    func perfMark(_ label: String) {
        guard perfLink != nil else { return }
        perfMarks.append((label, CACurrentMediaTime()))
    }

    private func perfBegin() {
        guard perfProbeEnabled, perfLink == nil else { return }
        perfStamps.removeAll(keepingCapacity: true)
        perfWorstTickCost = 0
        perfMarks = [("release", CACurrentMediaTime())]
        let link = CADisplayLink(target: self, selector: #selector(perfTick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        perfLink = link
    }

    @objc private func perfTick(_ link: CADisplayLink) {
        perfStamps.append(link.timestamp)
    }

    private func perfEnd() {
        guard let link = perfLink else { return }
        link.invalidate()
        perfLink = nil
        guard perfStamps.count > 4 else { return }
        let deltas = zip(perfStamps.dropFirst(), perfStamps).map { $0 - $1 }
        let nominal = deltas.sorted()[deltas.count / 2]
        let t0 = perfMarks.first?.1 ?? perfStamps[0]
        print(String(format: "PERF frames=%d span=%.0fms nominal=%.1fms diveTickWorst=%.2fms",
                     deltas.count, (perfStamps.last! - perfStamps[0]) * 1000,
                     nominal * 1000, perfWorstTickCost * 1000))
        for (label, t) in perfMarks.dropFirst() {
            print(String(format: "PERF mark %@ +%.0fms", label, (t - t0) * 1000))
        }
        var hitches = 0
        for (i, d) in deltas.enumerated() where d > nominal * 1.55 {
            hitches += 1
            print(String(format: "PERF hitch at +%.0fms: %.1fms (%.1fx nominal)",
                         (perfStamps[i] - t0) * 1000, d * 1000, d / nominal))
        }
        let mean = deltas.reduce(0, +) / Double(deltas.count)
        print(String(format: "PERF hitches=%d worst=%.1fms mean=%.1fms",
                     hitches, (deltas.max() ?? 0) * 1000, mean * 1000))
    }
    #endif

    /// Drag-release: collapse into the card. The landing is deferred to
    /// the flight animator's completion, so a mid-air catch could hand the
    /// card back to the finger. Every gesture release toward a slot above
    /// arcCutoffY plays the TWO-BEAT ARC (runArc); at and below the line
    /// the overshoot is zero by formula and the release flies the
    /// continuous collapse — the same family, arc-less, with a hard flick
    /// still feeding the direct collapse's kick. A `windDismiss` source
    /// flies the one-piece wind trajectory instead (runWind).
    func finishDismiss(translation: CGPoint, velocity: CGPoint) {
        #if DEBUG
        perfBegin()
        print(String(format: "RELEASE minY=%.1f vy=%.0f overshoot=%.1f",
                     sourceRect.minY, velocity.y,
                     DragTuning.arcOvershoot(destinationTop: sourceRect.minY,
                                             velocity: velocity.y)))
        #endif
        flightIsDismissal = true
        detail?.flight.isClosing = true // committed: a drag past its threshold closes as surely as a button
        // The plane decision lands HERE, on the release pose — static and
        // finger-authored, so the swap's layout pass holds a frame the user
        // is already looking at, and a band-bound arc's whole dive plays
        // beneath the bar (see dropBehindBarIfLandingNeedsIt).
        dropBehindBarIfLandingNeedsIt()
        // A `windDismiss` source flies the one-piece wind trajectory for
        // every flick, wherever its slot sits (runWind routes slow lets-go
        // to the calm continuous morph itself).
        if windDismiss {
            runWind(translation: translation, velocity: velocity)
            return
        }
        // A `continuousCollapse` source takes the AT-AND-BELOW-THE-LINE branch
        // whatever its slot's height: no dive, no second beat — the shrink
        // rides the travel home as one motion. Nothing else changes, so an
        // ordinary card's release is bit-identical to before this existed.
        if !continuousCollapse, sourceRect.minY < DragTuning.arcCutoffY {
            runArc(translation: translation, velocity: velocity)
        } else if velocity.y >= DragTuning.fastFlickVelocity {
            runDirectCollapse(translation: translation, velocity: velocity)
        } else {
            runCollapse(velocity: velocity,
                        duration: DragTuning.closeFlightDuration,
                        damping: DragTuning.bounceDamping)
        }
    }

    /// The direct flight — a fast flick's one-piece collapse into the card.
    /// It carries the finger's REAL on-screen speed into the spring (the
    /// velocity through the rubber band's slope, signed toward the slot by
    /// runCollapse) and races the mask closed so the landing keeps its
    /// spring character.
    private func runDirectCollapse(translation t: CGPoint, velocity: CGPoint) {
        runCollapse(velocity: velocity,
                    duration: DragTuning.closeFlightDuration,
                    damping: DragTuning.bounceDamping,
                    descentSpeed: velocity.y * DragTuning.rubberBandSlope(
                        t.y, limit: 700, response: 1),
                    signedDescent: true)
    }

    // Ghost-finger dive state (the arc's first beat): see runArc.
    private var diveLink: CADisplayLink?
    private var diveStart: CFTimeInterval = 0
    private var diveClock: Double = 1
    private var diveOrigin = CGPoint.zero    // release translation, finger space
    private var diveVelocity = CGPoint.zero  // dive launch velocity (finger space)
    private var diveOmega: Double = 0        // impulse-response stiffness
    private var diveDuration: TimeInterval = 0
    private var diveSettle: TimeInterval = DragTuning.throwSettle // this arc's return beat
    private var diveScrimStart: CGFloat = 0  // scrim's presented dim at release

    /// Inverts the drag rule: the ghost-finger travel whose pose puts the
    /// flying image's TOP at `screenTop`. In the saturated regime (progress
    /// pinned at 1) only the rubber band varies — closed form; shallow
    /// targets bisect the exact pose expression. Pure model math.
    private func virtualTravel(forImageTop screenTop: CGFloat,
                               in detailView: UIView) -> CGFloat {
        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        func poseTop(_ y: CGFloat) -> CGFloat {
            let p = min(max(y / DragTuning.collapseDistance, 0), 1)
            let k = 1 - (1 - DragTuning.minDragScale) * p
            return c.y + k * (heroRect.minY - c.y)
                + (anchor.y - c.y) * (1 - k)
                + DragTuning.rubberBand(y, limit: 700, response: 1)
        }
        let k = DragTuning.minDragScale
        let deepBase = c.y + k * (heroRect.minY - c.y) + (anchor.y - c.y) * (1 - k)
        let bandNeeded = min(screenTop - deepBase, 660) // band saturates at 700
        let bandAtSaturation = DragTuning.rubberBand(
            DragTuning.collapseDistance, limit: 700, response: 1)
        if bandNeeded >= bandAtSaturation {
            return min(700 * bandNeeded / (700 - bandNeeded), 2400)
        }
        var lo: CGFloat = 0, hi = DragTuning.collapseDistance
        guard poseTop(hi) > screenTop else { return hi }
        for _ in 0..<20 {
            let mid = (lo + hi) / 2
            if poseTop(mid) < screenTop { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// The TWO-BEAT ARC's first beat: a ghost finger extends the DRAG RULE
    /// along a critically-damped impulse, T(t) = release + launch·t·e^{−ωt},
    /// driving dragPose each frame — every mid-dive pose is a valid drag
    /// pose, so the mask, crop, curtain, and shadow rig behave identically
    /// to a live drag. The impulse's peak is aimed at the PIVOT — the
    /// screen height where the image's top sits overshoot points below its
    /// slot (virtualTravel inverts the rule) — and the exit at the top
    /// (1/ω, velocity ~zero) hands the PHYSICAL spring a from-rest start
    /// at full displacement: the second beat's clean single rise.
    private func runArc(translation t: CGPoint, velocity: CGPoint) {
        guard let detailView, let container = root?.overlayContainer, heroRect.width > 0
        else {
            runCollapse(velocity: velocity,
                        duration: DragTuning.closeFlightDuration,
                        damping: DragTuning.bounceDamping)
            return
        }
        // Slow releases morph straight in: the two-beat dive and the deep-
        // release climb are flick language — a drag simply let go morphs
        // into place from wherever the finger leaves it, on the calm
        // slow-morph clock with the shrink riding the motion. Everything
        // at/above arcSlowMorphCeil keeps its existing beat.
        if velocity.y < DragTuning.arcSlowMorphCeil {
            runCollapse(velocity: velocity,
                        duration: DragTuning.arcSlowMorphDuration,
                        damping: DragTuning.bounceDamping,
                        raceDuration: DragTuning.arcSlowMorphDuration
                            * DragTuning.arcSlowMorphRaceShare)
            return
        }
        // The formula's depth, clamped by the stage: the fully-collapsed
        // card's bottom stays on screen at the pivot (deep-pose scale).
        let overshootRaw = DragTuning.arcOvershoot(
            destinationTop: sourceRect.minY, velocity: velocity.y)
        let pivotHeight = heroRect.width * (detail?.sourceAspect ?? 1)
            * DragTuning.minDragScale
        // The pivot anchors to the destination ON SCREEN: an above-screen
        // slot (negative minY) would put it above the release pose and rob
        // the arc of its descent — clamping the anchor to the screen top
        // gives those slots the SAME down-then-up arc (continuous at 0),
        // the climb then carrying on to the off-screen slot on its
        // extended settle.
        let pivotAnchor = max(sourceRect.minY, 0)
        // No safety margin: the hard edge's 60pt minimum near the cutoff
        // needs the full stage, and a dive whose card bottom kisses the
        // screen edge at the extreme is fine (it never exceeds it).
        let room = container.bounds.height - pivotAnchor - pivotHeight
        let overshoot = min(overshootRaw, max(room, 0))
        let pivotTop = pivotAnchor + overshoot
        let targetVirtual = virtualTravel(forImageTop: pivotTop, in: detailView)
        let delta = targetVirtual - t.y
        // The return beat, per release: slow flicks spring home a touch
        // quicker (arcReturnSettle); lower slots additionally quicken by
        // √(travel pace boost).
        let pace = DragTuning.travelPaceBoost(destinationTop: sourceRect.minY)
        diveSettle = DragTuning.arcReturnSettle(velocity: velocity.y)
            / TimeInterval(pace.squareRoot())
        guard overshoot > 1, delta > 1 else {
            // Deep release: the finger already sits at/past the pivot — the
            // second beat plays alone, the downward residual feeding the
            // spring's away-kick (velocity stays continuous). The STANDARD
            // settle, deliberately untrimmed (the slow-return trim is sized
            // for the post-dive short hop; on a long climb it read as a
            // snap), extended for above-screen slots whose climb leaves the
            // stage entirely.
            let deepSettle = DragTuning.throwSettle
                + DragTuning.aboveScreenTime(destinationTop: sourceRect.minY)
            let residualKick = max(velocity.y, 0) * DragTuning.rubberBandSlope(
                t.y, limit: 700, response: 1)
            // The climb launches immediately; runCollapse's universal mask
            // race closes any remaining reveal CONCURRENTLY at the standard
            // openness-scaled speed, so the screen visibly shrinks into the
            // card over the climb's first stretch.
            runCollapse(velocity: .zero,
                        duration: deepSettle,
                        descentSpeed: residualKick,
                        physicalSpring: true, physicalSettle: deepSettle)
            return
        }
        diveOrigin = t
        // The dive launches at the finger's pace mapped into the converged
        // band (rule space — the band's slope maps it on-screen by the
        // chain rule); the x-axis keeps the finger's actual drift.
        let launch = min(max(velocity.y * DragTuning.arcPaceScale,
                             DragTuning.arcMinLaunch), DragTuning.arcMaxLaunch)
            * pace // lower slots dive their longer journey quicker
        diveVelocity = CGPoint(x: velocity.x, y: launch)
        // Stiffness from the pivot: T(t) = launch·t·e^{−ωt} tops out at
        // launch/(eω) — so ω = launch/(e·Δ) soft-hovers exactly at the
        // pivot's finger-space depth. Braking grows with depth, not time.
        diveOmega = Double(launch) / (M_E * Double(delta))
        // Exit exactly AT the top (1/ω, velocity zero): the spring then
        // leaves from rest at full displacement. arcMaxDiveTime bounds a
        // pathological crawl; that exit carries a real residual, which the
        // hand-over math absorbs.
        diveDuration = min(1.0 / diveOmega, DragTuning.arcMaxDiveTime)
        // Consistent total: rescale BOTH beats onto the depth-mapped target
        // (proportional split, floored at arcMinDiveShare); the impulse
        // re-derives ω and its launch so the peak still lands exactly at Δ.
        // The above-screen extension joins AFTER the split, settle-only.
        let base = DragTuning.arcTimeMin
            + (DragTuning.arcTimeMax - DragTuning.arcTimeMin)
            * TimeInterval(min(overshoot / DragTuning.arcMaxOvershoot, 1))
        let natural = diveDuration + diveSettle
        if natural > 0.01 {
            let dive = max(diveDuration * (base / natural),
                           base * DragTuning.arcMinDiveShare)
            diveDuration = dive
            diveSettle = (base - dive)
                + DragTuning.aboveScreenTime(destinationTop: sourceRect.minY)
            diveOmega = 1.0 / diveDuration
            diveVelocity.y = CGFloat(M_E * Double(delta) * diveOmega)
        }
        // Flick fade: the settle-only extension (arcFlickFadeExtra), added
        // after the split so the dive is untouched; every consumer below
        // inherits it through diveSettle.
        diveSettle += DragTuning.arcFlickFadeTime(velocity: velocity.y)
        // The commit is visible from the FIRST frame: the shadow starts
        // resolving over the whole flight's span (diveTick eases scrim and
        // home the same way).
        dropShadow(over: diveDuration + diveSettle)
        // The collapse COMPLETES ON THE DIVE: the hero's crop morph rides
        // the descent, finishing just ahead of the racing mask — any
        // transient band under the image is image content, never the white
        // curtain — so the pivot presents the FINISHED bare card and the
        // ascent spring is a pure transform flight. Scrubbed on the dive's
        // own clock (setCropScrub — plain model writes), so it shares the
        // exact frame phase of the transform/mask/rig writes.
        detail?.setHeroCropScrub(0)
        // The grab beat's scrim lighten was created inside the interactive
        // transition start, so UIKit paces it against the reported
        // transition progress — which the throw holds during the dive.
        // Fold the presented value into the model (no visible step) and
        // clear it; the ghost scrubs the model from here.
        if let scrim {
            scrim.alpha = CGFloat(scrim.layer.presentation()?.opacity ?? Float(scrim.alpha))
            scrim.layer.removeAllAnimations()
            diveScrimStart = scrim.alpha
        }
        // The link ticks on the wall clock; scale elapsed time by the
        // window's layer speed so the debug slow-motion harness sees the
        // dive at the animations' rate (speed is 1 in production).
        diveClock = Double(detailView.window?.layer.speed ?? 1)
        diveStart = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(diveTick))
        // ProMotion: without an explicit range, iOS schedules display links
        // at 60Hz even on 120Hz panels — the dive would update at half the
        // rate the CA-driven ascent renders at, a felt texture change.
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        diveLink = link
    }

    @objc private func diveTick(_ link: CADisplayLink) {
        #if DEBUG
        let perfT0 = CACurrentMediaTime()
        defer { perfWorstTickCost = max(perfWorstTickCost, CACurrentMediaTime() - perfT0) }
        #endif
        let elapsed = (link.timestamp - diveStart) * diveClock
        let t = min(elapsed, diveDuration)
        // Critically-damped impulse response: rises at the finger's speed,
        // brakes into a soft hover at the peak, eases back.
        let impulse = CGFloat(t * exp(-diveOmega * t))
        let virtual = CGPoint(x: diveOrigin.x + diveVelocity.x * impulse,
                              y: diveOrigin.y + diveVelocity.y * impulse)
        if let pose = dragPose(for: virtual), let detail {
            detailView?.transform = pose.transform
            // The MASK races ahead of the height rule, fully closed onto
            // the flight crop by the impulse's peak (the rule is a floor,
            // not a ceiling). This leaves the collapse spring ~zero mask
            // delta, so the spring's overshoot cannot be counter-clipped.
            let (flightHero, s) = flightTarget() ?? (pose.maskFrame, 1)
            let f = CGFloat(min(t / max(diveDuration, 0.001), 1))
            // Soft-attack smoothstep: the collapse builds, peaks mid-dive,
            // and eases onto the closed crop exactly at the pivot.
            let closing = f * f * (3 - 2 * f)
            let raced = DragTuning.lerp(pose.maskFrame, flightHero, closing)
            maskView?.apply(frame: raced, radii: CardRadii.lerp(
                pose.maskRadii, cardRadii.scaled(by: s), closing))
            detail.setHeroBottomRadius(DragTuning.lerp(
                pose.heroBottom, cardRadii.heroBottom, closing))
            // The crop morph rides the dive ahead of this racing mask, so
            // the band between them is image, not curtain — the curtain
            // still guards any residual sliver beneath.
            detail.setHeroCurtain(closing)
            // Crop scrub — same clock as every other dive write; eased
            // in-out, complete by 0.8·dive so it stays ahead of the mask.
            let cf = CGFloat(min(t / max(diveDuration * 0.8, 0.001), 1))
            detail.setHeroCropScrub(cf * cf * (3 - 2 * cf))
            // The landing rig rides the dive too — one transform write per
            // tick, fading on the same whole-flight clock as scrim/home.
            if let dv = detailView {
                updateLandingRigs(window: screenWindow(
                    of: raced, under: pose.transform, in: dv))
            }
            let rigAlpha = CGFloat(min(
                elapsed / (diveDuration + diveSettle), 1))
            landingShadowRig?.alpha = rigAlpha
            // The chrome copy is card-aspect but the dive's window is the
            // RACING mask, so the two only align as `closing` → 1: weight
            // the chrome's fade by closing² so full-bleed chrome (image or
            // scrim copies) never shows a visibly misaligned edge mid-dive.
            // The commit spring then carries the alpha to 1 from wherever
            // the dive leaves it.
            sceneOverlayHost?.view.alpha = rigAlpha * closing * closing
        }
        // The underlying plane resolves CONTINUOUSLY from the first moving
        // frame — scrim and home ease toward their landed state across the
        // whole flight's span; the collapse spring carries each from
        // wherever the dive leaves it.
        let flightFraction = CGFloat(min(
            elapsed / (diveDuration + diveSettle), 1))
        scrim?.alpha = diveScrimStart * (1 - flightFraction)
        homeView?.transform = recedeTransform(0.94 + 0.06 * flightFraction)
        // The dive ends at the impulse's top (1/ω), where the pose sits at
        // the designed pivot — the arc's dives deliberately ride far past
        // collapseDistance (the pose's scale saturates there but the
        // banded descent keeps moving the card, which IS the plunge).
        guard elapsed >= diveDuration else { return }
        // Hand over with the ghost's actual signed speed: T'(t) =
        // v·e^{−ωt}(1−ωt) — negative past the peak. The band's slope
        // converts it to on-screen speed; the spring absorbs a downward
        // residual or rides a toward-target one.
        let slope = exp(-diveOmega * t) * (1 - diveOmega * t)
        let residual = diveVelocity.y * CGFloat(slope)
            * DragTuning.rubberBandSlope(virtual.y, limit: 700, response: 1)
        stopDive()
        #if DEBUG
        perfMark("pivot-handover")
        print(String(format: "HANDOVER t=%.3f residual=%.1f", t, residual))
        #endif
        runCollapse(velocity: .zero,
                    duration: diveSettle,
                    descentSpeed: residual, physicalSpring: true,
                    physicalSettle: diveSettle)
    }

    private func stopDive() {
        diveLink?.invalidate()
        diveLink = nil
        windFlight = nil
        squeezeFlight = nil
    }

    // MARK: The wind dismiss (one-piece flick trajectory)

    /// The zoom flight's rendering companion to the shared WindFlightPlan:
    /// the plan owns the trajectory and every clock (and is consumed
    /// verbatim by the pending card's `.eventZoom` dismissal too); this struct
    /// carries only the scene-specific endpoints the ticks render with.
    private struct WindFlight {
        var plan: WindFlightPlan
        var target = CGAffineTransform.identity
        var flightHero = CGRect.zero
        var s: CGFloat = 1          // landing scale
        var yT: CGFloat = 0         // slot top — u = 0
        var k0: CGFloat = 1, kT: CGFloat = 1
        var x0: CGFloat = 0, xT: CGFloat = 0, vx0: CGFloat = 0
        var maskStart = CGRect.zero
        var maskRadiiStart = CardRadii.uniform(0)
        var heroBottomStart: CGFloat = 0

        func state(at t: TimeInterval) -> (u: CGFloat, du: CGFloat) { plan.state(at: t) }
        var tGeo: TimeInterval { plan.tGeo }
        var tPace: TimeInterval { plan.tPace }
        var tCondense: TimeInterval { plan.tCondense }
        var tEnd: TimeInterval { plan.tEnd }
    }

    private var windFlight: WindFlight?
    private var windCondenseDone = false
    #if DEBUG
    private var windTickedOnce = false
    #endif

    /// The WIND flight (`zoomTransition(windDismiss:)`): one continuous
    /// trajectory from the release to the landed card — see DragTuning's
    /// wind section for the design. The whole flight — pose, mask
    /// condense, crop scrub, rigs, scrim, recede — runs on one
    /// display-link clock (windTick); the link lives in `diveLink`, so
    /// every existing guard (catch refusal, abort, teardown) covers it.
    private func runWind(translation t: CGPoint, velocity: CGPoint) {
        guard let detail, let detailView, let container = root?.overlayContainer,
              let (flightHero, s) = flightTarget() else {
            runCollapse(velocity: velocity,
                        duration: DragTuning.closeFlightDuration,
                        damping: DragTuning.bounceDamping)
            return
        }
        // Slow lets-go keep the calm continuous morph — the wind, like the
        // arc's dive, is flick language.
        if velocity.y < DragTuning.arcSlowMorphCeil {
            runCollapse(velocity: velocity,
                        duration: DragTuning.arcSlowMorphDuration,
                        damping: DragTuning.bounceDamping,
                        raceDuration: DragTuning.arcSlowMorphDuration
                            * DragTuning.arcSlowMorphRaceShare)
            return
        }

        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let heroCenter = CGPoint(x: flightHero.midX, y: flightHero.midY)
        let tr = detailView.transform
        let yT = sourceRect.minY

        // Release state, read from the pose actually on screen, so the
        // flight departs from exactly what the finger left. The throw
        // releases part of the band's crush (windFingerFollow): a deep
        // drag's banded speed is a fraction of the finger's, and a
        // strictly honest v0 there reads as ignoring the flick.
        let u0 = c.y + tr.a * (flightHero.minY - c.y) + tr.ty - yT
        let bandSlope = DragTuning.rubberBandSlope(t.y, limit: 700, response: 1)
        let v0 = velocity.y * DragTuning.lerp(bandSlope, 1, DragTuning.windFingerFollow)
        // The stage bound: the card's TOP keeps windDiveVisibleBand on
        // screen at the vertex — the rest may ride off the bottom edge,
        // exactly as it already does under a deep finger drag.
        let uCap = container.bounds.height - DragTuning.windDiveVisibleBand
            - max(yT, 0)
        let plan = WindFlightPlan.solve(
            u0: u0, v0: v0, fingerVy: velocity.y, uCap: uCap,
            aboveScreenExtra: DragTuning.aboveScreenTime(destinationTop: yT),
            durationScale: dismissDurationScale)

        var wind = WindFlight(plan: plan)
        wind.flightHero = flightHero
        wind.s = s
        wind.yT = yT
        wind.target = CGAffineTransform(
            translationX: sourceRect.midX - c.x - s * (heroCenter.x - c.x),
            y: sourceRect.midY - c.y - s * (heroCenter.y - c.y)
        ).scaledBy(x: s, y: s)
        wind.k0 = tr.a
        wind.kT = s
        wind.x0 = c.x + tr.a * (flightHero.midX - c.x) + tr.tx
        wind.xT = sourceRect.midX
        // The finger's sideways pace through its band's slope, gently
        // capped — the x Hermite bleeds it off over the geometry clock.
        wind.vx0 = min(max(velocity.x * DragTuning.rubberBandSlope(
            t.x, limit: 160, response: 0.8), -900), 900)

        #if DEBUG
        print(String(format: "WIND u0=%.1f v0=%.0f cross=%.3f aPre=%.0f vD0=%.0f uMax=%.1f aDown=%.0f aUp=%.0f tHand=%.3f w=%.1f tArrive=%.3f tEnd=%.3f",
                     plan.u0, plan.v0, plan.tCross, plan.aPre, plan.vD0,
                     plan.uMax, plan.aDown, plan.aUp, plan.tHand,
                     plan.spring.omega, plan.tArrive, plan.tEnd))
        #endif

        // The commit is visible from the first frame — atmosphere paces
        // on the arrival clock; a page cover (if any) is the card's face
        // and rides the geometry clock instead.
        coverFade = installCoverFade()
        dropShadow(over: wind.tPace)
        detail.setHeroCropScrub(0)
        // Fold the grab beat's scrim lighten into the model (it was paced
        // against the held transition progress) — the tick scrubs it.
        if let scrim {
            scrim.alpha = CGFloat(scrim.layer.presentation()?.opacity ?? Float(scrim.alpha))
            scrim.layer.removeAllAnimations()
            diveScrimStart = scrim.alpha
        }
        wind.maskStart = maskView?.frame ?? detailView.bounds
        wind.maskRadiiStart = maskView?.radii ?? .uniform(displayRadius)
        wind.heroBottomStart = detail.heroBottomRadius
        windFlight = wind
        windCondenseDone = false
        #if DEBUG
        windTickedOnce = false
        #endif

        diveClock = Double(detailView.window?.layer.speed ?? 1)
        diveStart = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(windTick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        diveLink = link // the shared slot: catch refusal + every stop path

        // FAIL-SAFE twin of armWatchdog: if the link ever stalls
        // unresolved, commit the landing rather than freeze the UI.
        DispatchQueue.main.asyncAfter(
            deadline: .now() + (wind.tEnd + 3) / max(diveClock, 0.001)
        ) { [weak self] in
            guard let self, diveLink === link, isInteracting else { return }
            finishWind()
        }
    }

    @objc private func windTick(_ link: CADisplayLink) {
        #if DEBUG
        let perfT0 = CACurrentMediaTime()
        defer { perfWorstTickCost = max(perfWorstTickCost, CACurrentMediaTime() - perfT0) }
        if !windTickedOnce {
            windTickedOnce = true
            print(String(format: "WINDTICK first t=%.3f", (link.timestamp - diveStart) * diveClock))
        }
        #endif
        guard let wind = windFlight, let detail, let detailView else {
            // The scene fell apart mid-flight (weak views died) — resolve
            // rather than leave the overlay stuck (see runCollapse).
            stopDive()
            if isInteracting { teardown(completed: true) }
            return
        }
        let elapsed = (link.timestamp - diveStart) * diveClock
        let (u, du) = wind.state(at: elapsed)
        if wind.plan.shouldLand(elapsed: elapsed, u: u, du: du) {
            finishWind()
            return
        }
        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        // Two clocks: GEOMETRY (scale, x) completes by the arrival so the
        // bounce plays at final size; ATMOSPHERE keeps its floor clock.
        let geo = CGFloat(min(max(elapsed / wind.tGeo, 0), 1))
        let pace = CGFloat(min(max(elapsed / wind.tPace, 0), 1))
        // Pose: the trajectory owns y; scale and x flow through the
        // turnaround on the geometry clock.
        let kBase = wind.k0 + (wind.kT - wind.k0) * DragTuning.smoothstep(geo)
        // The landing settle-pop (plan.settlePop): center-anchored — the
        // y term below re-centers — so it breathes around the slot
        // instead of pushing the top edge.
        let pop = wind.plan.settlePop(u: u, at: elapsed)
        let k = kBase * pop
        let t2 = geo * geo, t3 = t2 * geo
        let x = (2 * t3 - 3 * t2 + 1) * wind.x0
            + (t3 - 2 * t2 + geo) * wind.vx0 * CGFloat(wind.tGeo)
            + (-2 * t3 + 3 * t2) * wind.xT
        let transform = CGAffineTransform(
            translationX: x - c.x - k * (wind.flightHero.midX - c.x),
            y: wind.yT + u - (k - kBase) * wind.flightHero.height / 2
                - c.y - k * (wind.flightHero.minY - c.y)
        ).scaledBy(x: k, y: k)
        detailView.transform = transform
        // The condense: mask, crop, curtain and the image's own bottom
        // corners close together by the vertex, then hold — the climb and
        // the landing bounce fly a finished bare card.
        var raced = wind.flightHero
        if !windCondenseDone {
            let closing = DragTuning.smoothstep(CGFloat(elapsed / wind.tCondense))
            raced = DragTuning.lerp(wind.maskStart, wind.flightHero, closing)
            maskView?.apply(frame: raced, radii: CardRadii.lerp(
                wind.maskRadiiStart, cardRadii.scaled(by: wind.s), closing))
            detail.setHeroBottomRadius(DragTuning.lerp(
                wind.heroBottomStart, cardRadii.heroBottom, closing))
            detail.setHeroCurtain(closing)
            let cf = DragTuning.smoothstep(CGFloat(elapsed / (wind.tCondense * 0.8)))
            detail.setHeroCropScrub(cf)
            // The chrome copy only aligns with the closing window — weight
            // its fade so no misaligned edge shows early (see diveTick).
            sceneOverlayHost?.view.alpha = pace * closing * closing
            if closing >= 1 {
                windCondenseDone = true
                detail.setHeroCrop(flight: true) // clears the scrub; same geometry
                detailView.layoutIfNeeded()
                #if DEBUG
                perfMark("wind-condensed")
                #endif
            }
        } else {
            sceneOverlayHost?.view.alpha = pace
        }
        // The rigs ride the flying window; plane and shadow resolve on the
        // same arrival clock as the dressing.
        updateLandingRigs(window: screenWindow(of: raced, under: transform, in: detailView))
        landingShadowRig?.alpha = pace
        coverFade?.alpha = DragTuning.smoothstep(geo) // the card's face is geometry
        scrim?.alpha = diveScrimStart * (1 - pace)
        homeView?.transform = recedeTransform(0.94 + 0.06 * pace)
    }

    private func finishWind() {
        guard let wind = windFlight else { return }
        stopDive()
        landFlight(target: wind.target, flightHero: wind.flightHero, s: wind.s,
                   condensed: windCondenseDone)
    }

    /// Commits a display-link landing (wind or squeeze): the exact target
    /// pose and every landed value in one transaction, then the shared
    /// completed teardown — the mirror of the collapse animator's .end
    /// completion.
    private func landFlight(target: CGAffineTransform, flightHero: CGRect,
                            s: CGFloat, condensed: Bool) {
        guard let detailView, let home else {
            teardown(completed: true)
            return
        }
        detailView.transform = target
        maskView?.apply(frame: flightHero, radii: cardRadii.scaled(by: s))
        detail?.setHeroBottomRadius(cardRadii.heroBottom)
        detail?.setHeroCurtain(1)
        if !condensed {
            detail?.setHeroCrop(flight: true)
            detailView.layoutIfNeeded()
        }
        scrim?.alpha = 0
        homeView?.transform = .identity
        coverFade?.alpha = 1
        sceneOverlayHost?.view.alpha = 1
        sceneOverlayHost?.view.transform = .identity
        landingShadowRig?.transform = .identity
        landingShadowRig?.alpha = 1
        // Unhide first — the landed image and the card are pixel-identical,
        // and both changes commit in the same transaction (no flash).
        home.setCardHidden(false)
        teardown(completed: true)
    }

    // MARK: The squeeze landing (a button close with weight)

    /// The squeeze flight's scene endpoints; its plan owns the size.
    private struct SqueezeFlight {
        var plan: SqueezeFlightPlan
        var target = CGAffineTransform.identity
        var flightHero = CGRect.zero
        var s: CGFloat = 1             // landing scale
        var travel = CGVector.zero     // the hero center's launch offset from the slot's
        var maskStart = CGRect.zero
        var maskRadiiStart = CardRadii.uniform(0)
        var heroBottomStart: CGFloat = 0
    }

    private var squeezeFlight: SqueezeFlight?
    private var squeezeCondenseDone = false

    /// The SQUEEZE flight (`zoomTransition(squeezeLanding:)`): the button
    /// close as one display-link trajectory — see DragTuning's squeeze
    /// section. It shares the wind's clock slot (`diveLink`), so catch
    /// refusal, abort and teardown cover it unchanged.
    private func runSqueeze() {
        // A card near the hero's own size has too little fall to land with
        // weight: it would reach its slot too gently for the landing to read.
        guard let detail, let detailView, let (flightHero, s) = flightTarget(),
              detailView.transform.a / s > 1.8
        else {
            runCollapse(velocity: .zero,
                        duration: DragTuning.buttonFlightDuration,
                        damping: DragTuning.buttonDamping)
            return
        }
        dropBehindBarIfLandingNeedsIt() // backstop: the programmatic path pre-paid it

        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let tr = detailView.transform
        var flight = SqueezeFlight(plan: SqueezeFlightPlan(
            k0: tr.a / s, durationScale: dismissDurationScale))
        flight.flightHero = flightHero
        flight.s = s
        flight.target = CGAffineTransform(
            translationX: sourceRect.midX - c.x - s * (flightHero.midX - c.x),
            y: sourceRect.midY - c.y - s * (flightHero.midY - c.y)
        ).scaledBy(x: s, y: s)
        flight.travel = CGVector(
            dx: c.x + tr.a * (flightHero.midX - c.x) + tr.tx - sourceRect.midX,
            dy: c.y + tr.d * (flightHero.midY - c.y) + tr.ty - sourceRect.midY)

        // Atmosphere resolves by contact: the home is still, undimmed and
        // full size when the card lands in it.
        coverFade = installCoverFade()
        dropShadow(over: flight.plan.tContact)
        detail.setHeroCropScrub(0)
        if let scrim {
            scrim.alpha = CGFloat(scrim.layer.presentation()?.opacity ?? Float(scrim.alpha))
            scrim.layer.removeAllAnimations()
            diveScrimStart = scrim.alpha
        }
        flight.maskStart = maskView?.frame ?? detailView.bounds
        flight.maskRadiiStart = maskView?.radii ?? .uniform(displayRadius)
        flight.heroBottomStart = detail.heroBottomRadius
        squeezeFlight = flight
        squeezeCondenseDone = false

        diveClock = Double(detailView.window?.layer.speed ?? 1)
        // Stamped by the first tick, not now: this turn's commit still pays
        // for the arm (the chrome copy's first render, a Save's cell swap),
        // and a clock started here would open the flight partway in.
        diveStart = 0
        let link = CADisplayLink(target: self, selector: #selector(squeezeTick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        diveLink = link

        // FAIL-SAFE twin of the wind's: a stalled link still lands.
        DispatchQueue.main.asyncAfter(
            deadline: .now() + (flight.plan.tEnd + 3) / max(diveClock, 0.001)
        ) { [weak self] in
            guard let self, diveLink === link, isInteracting else { return }
            finishSqueeze()
        }
    }

    @objc private func squeezeTick(_ link: CADisplayLink) {
        guard let flight = squeezeFlight, let detail, let detailView else {
            // The scene fell apart mid-flight — resolve (see runCollapse).
            stopDive()
            if isInteracting { teardown(completed: true) }
            return
        }
        let plan = flight.plan
        if diveStart == 0 { diveStart = link.timestamp } // the first frame is t = 0
        let elapsed = (link.timestamp - diveStart) * diveClock
        let (k, dk) = plan.size(at: elapsed)
        if plan.shouldLand(elapsed: elapsed, k: k, dk: dk,
                           extent: max(sourceRect.width, sourceRect.height)) {
            finishSqueeze()
            return
        }
        // Pose: the plan's size about the hero's center, which rides the
        // plan's sideways share home and stays pinned to the slot after.
        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let left = plan.travelLeft(k: k, at: elapsed)
        let a = flight.s * k
        let transform = CGAffineTransform(
            translationX: sourceRect.midX + flight.travel.dx * left
                - c.x - a * (flight.flightHero.midX - c.x),
            y: sourceRect.midY + flight.travel.dy * left
                - c.y - a * (flight.flightHero.midY - c.y)
        ).scaledBy(x: a, y: a)
        detailView.transform = transform
        let pace = CGFloat(min(max(elapsed / plan.tContact, 0), 1))
        // The condense rides the plan's fold share — page, corners, curtain
        // and the photo's crop alike — so every edge of the collapsing
        // screen keeps a level on-screen speed: an eased clock of its own
        // would stall one of them mid-flight. The page's last sliver folds
        // away AT contact, into the landing.
        var raced = flight.flightHero
        if !squeezeCondenseDone {
            let closing = plan.progress(at: elapsed)
            raced = DragTuning.lerp(flight.maskStart, flight.flightHero, closing)
            maskView?.apply(frame: raced, radii: CardRadii.lerp(
                flight.maskRadiiStart, cardRadii.scaled(by: flight.s), closing))
            detail.setHeroBottomRadius(DragTuning.lerp(
                flight.heroBottomStart, cardRadii.heroBottom, closing))
            detail.setHeroCurtain(closing)
            detail.setHeroCropScrub(closing)
            sceneOverlayHost?.view.alpha = pace * closing * closing
            if closing >= 1 {
                squeezeCondenseDone = true
                detail.setHeroCrop(flight: true) // clears the scrub; same geometry
                detailView.layoutIfNeeded()
            }
        } else {
            sceneOverlayHost?.view.alpha = pace
        }
        updateLandingRigs(window: screenWindow(of: raced, under: transform, in: detailView))
        landingShadowRig?.alpha = pace
        coverFade?.alpha = DragTuning.smoothstep(pace)
        scrim?.alpha = diveScrimStart * (1 - pace)
        // Eased out, so the grid is at rest by the time the card hits it.
        let settle = 1 - (1 - pace) * (1 - pace)
        homeView?.transform = recedeTransform(0.94 + 0.06 * settle)
    }

    private func finishSqueeze() {
        guard let flight = squeezeFlight else { return }
        stopDive()
        landFlight(target: flight.target, flightHero: flight.flightHero, s: flight.s,
                   condensed: squeezeCondenseDone)
    }

    /// The committed collapse's plane decision: only a landing slot that
    /// reaches into the tab bar's band (landingNeedsBarInFront) drops the
    /// scene behind the bar — that card lands under the bar, so the bar must
    /// be in front of the flight it slides beneath. Every other dismissal
    /// stays above the bar for its whole flight: the bar is revealed behind
    /// the collapsing screen with the rest of the home content, and the
    /// landing sits clear of it, so the teardown swap is z-invisible.
    /// Fires at finishDismiss — the RELEASE, every gesture commit's one
    /// static, finger-authored pose — so a band-bound arc dives already
    /// beneath the bar instead of plunging over it and z-flipping at the
    /// pivot, the flight's deepest and slowest frame. (moveScene folds any
    /// live grab-beat layers itself.) Idempotent — the programmatic path
    /// pre-pays it a turn early, and runCollapse's entry call backstops the
    /// fail-safe entries that skip finishDismiss.
    private func dropBehindBarIfLandingNeedsIt(slot: CGRect? = nil) {
        guard let root, root.landingNeedsBarInFront(of: slot ?? sourceRect)
        else { return }
        root.moveSceneBehindTabBar()
    }

    /// Collapse the visible page into the home card — the shared shrink-to-
    /// card motion, driven from a released drag (underdamped: the flick
    /// earns the bounce), a throw hand-over (physical spring), or the Back
    /// button (near-critical: a tap earns none). `damping` only shapes the
    /// duration-fitted spring; the physical path derives its own.
    private func runCollapse(velocity: CGPoint, duration rawDuration: TimeInterval,
                             damping: CGFloat = 1,
                             descentSpeed: CGFloat = 0, physicalSpring: Bool = false,
                             physicalSettle rawSettle: TimeInterval = DragTuning.throwSettle,
                             signedDescent: Bool = false,
                             raceDuration: TimeInterval? = nil) {
        // The collapse runs on ONE paced clock: travel, the mask's condense
        // race and the settle stretch together. Stretching only the travel
        // would let the shape finish early and read as a shrink followed by a
        // drift — the very split `continuousCollapse` exists to avoid.
        // The scale is 1 for every source but an opted-in one, and ×1 is exact.
        let duration = rawDuration * dismissDurationScale
        let physicalSettle = rawSettle * dismissDurationScale
        guard let detail, let detailView, let home, let homeView else {
            // FAIL-SAFE: a silent return here mid-dismissal would leave the
            // overlay stuck on screen forever. If the scene has fallen
            // apart (weak views died mid-gesture), tear it down.
            if isInteracting { teardown(completed: true) }
            return
        }

        // Flight target: the current hero projected to the flight crop
        // (the crop change extends downward; the top edge stays put).
        guard let (flightHero, s) = flightTarget() else {
            if isInteracting { teardown(completed: true) }
            return
        }

        // Plane-decision BACKSTOP: gesture commits swap at finishDismiss
        // (the release seam) and the programmatic path a turn early, so
        // this normally finds the decision already made. It stands for the
        // fail-safe entries that reach here without either — still ahead of
        // any flight animator, the swap's one hard requirement.
        dropBehindBarIfLandingNeedsIt()

        let c = CGPoint(x: detailView.bounds.midX, y: detailView.bounds.midY)
        let heroCenter = CGPoint(x: flightHero.midX, y: flightHero.midY)
        let target = CGAffineTransform(
            translationX: sourceRect.midX - c.x - s * (heroCenter.x - c.x),
            y: sourceRect.midY - c.y - s * (heroCenter.y - c.y)
        ).scaledBy(x: s, y: s)

        let cover = installCoverFade()
        coverFade = cover

        dropShadow(over: duration)
        detail.setHeroCrop(flight: true)
        // A throw hand-over arrives with the ghost's SIGNED speed (in the
        // spring's toward-target units, normalized by this flight's own
        // travel): positive descentSpeed = still moving down = away-kick;
        // negative = easing back up = toward-target kick. Either way
        // velocity stays continuous across the hand-over; the clamp only
        // guards absurd ratios. Every other path passes descentSpeed 0 and
        // keeps the standard kick.
        var dy: CGFloat = descentSpeed != 0
            ? -max(min(descentSpeed / max(abs(target.ty - detailView.transform.ty), 1), 4), -4)
            : normalized(velocity, over: DragTuning.collapseDistance)
        // signedDescent (the low-slot direct flight): descentSpeed is the
        // finger's on-screen DOWNWARD speed, and the slot usually sits
        // BELOW the release pose — downward is then TOWARD the target,
        // the opposite of the throw hand-over's fixed away convention.
        // Flip by the actual geometry; a deep drag released past a
        // mid-height slot keeps the away-kick, so the spring lets the
        // descent finish its arc instead of snapping it into reverse.
        if signedDescent, target.ty > detailView.transform.ty { dy = -dy }
        // The throw's flight uses the PHYSICAL spring: the duration-fitted
        // dampingRatio initializer refits the curve and crushes the
        // oscillation amplitude at lower ratios, so the kept landing
        // bounce needs real physics. Every other path keeps the
        // duration-fitted spring.
        let zw = 6.6 / CGFloat(physicalSettle)
        let spring = physicalSpring
            ? UISpringTimingParameters(
                mass: 1, stiffness: pow(zw / DragTuning.throwBounceDamping, 2),
                damping: 2 * zw,
                initialVelocity: CGVector(dx: 0, dy: dy))
            : UISpringTimingParameters(
                dampingRatio: damping,
                initialVelocity: CGVector(dx: 0, dy: dy))
        // The racing mask — every commit flight (see
        // DragTuning.maskRaceDuration): a separate animator so a mid-race
        // catch can fold the mask's on-screen pose into the model exactly
        // like the main flight. A throw hand-over arrives with the mask
        // already raced closed by the dive — a no-op delta.
        if let maskView {
            // Openness at commit: 1 = full-screen reveal, 0 = already on
            // the flight crop. Scales the race so the condense moves at
            // one consistent speed regardless of how deep the drag was.
            let openness = min(max(
                (maskView.frame.height - flightHero.height)
                    / max(detailView.bounds.height - flightHero.height, 1), 0), 1)
            let race = UIViewPropertyAnimator(
                duration: (raceDuration
                    ?? DragTuning.maskRaceDuration * max(TimeInterval(openness), 0.2))
                    * dismissDurationScale,
                timingParameters: UISpringTimingParameters(
                    dampingRatio: 1, initialVelocity: .zero))
            race.addAnimations {
                maskView.apply(frame: flightHero, radii: self.cardRadii.scaled(by: s))
                // The image's own bottom corners square off on this same
                // clock: they are what the reveal's new corners expose.
                detail.setHeroBottomRadius(self.cardRadii.heroBottom)
                detail.setHeroCurtain(1) // curtain rides the racing crop
                // The crop's dirty constraints resolve HERE, on the race
                // clock: mask bottom and image bottom animate in the SAME
                // animator, in lockstep — the band between them is always
                // image content, never the white curtain. The spring's
                // later layoutIfNeeded then finds a clean tree and no-ops.
                detailView.layoutIfNeeded()
            }
            maskRaceAnimator = race
            race.startAnimation()
        }

        // Seed the landing rigs on the current flying window; the SAME
        // spring then carries card and rigs home — matched endpoints on one
        // timing curve track exactly, so no display link and no per-frame
        // machinery. Card-anchored, the fade safely spans the whole flight:
        // there is no empty-slot ring for an early fade to expose. The
        // marker's own shadow stays hidden until the completion's
        // one-transaction swap.
        updateLandingRigs(window: screenWindow(
            of: flightHero, under: detailView.transform, in: detailView))

        #if DEBUG
        perfMark("collapse-spring-start")
        #endif
        let animator = UIViewPropertyAnimator(duration: duration, timingParameters: spring)
        animator.addAnimations {
            detailView.transform = target
            detailView.layoutIfNeeded()
            self.scrim?.alpha = 0
            homeView.transform = .identity
            cover?.alpha = 1
            self.sceneOverlayHost?.view.alpha = 1 // card chrome returns with the landing
            self.sceneOverlayHost?.view.transform = .identity // riding the card home
            self.landingShadowRig?.transform = .identity // rides the same spring home
            self.landingShadowRig?.alpha = 1 // the card's shadow arrives with it
        }
        animator.addCompletion { [weak self] position in
            // .current means the flight was caught (catchFlight) — the pop
            // stays undecided and the finger owns the card again.
            guard let self, position == .end else { return }
            // Unhide first: the landed image and the card are pixel-identical,
            // and both changes commit in the same transaction — no flash.
            home.setCardHidden(false)
            teardown(completed: true)
        }
        flightAnimator = animator
        animator.startAnimation()
        armWatchdog(for: animator, duration: duration, in: detailView)
    }

    /// FAIL-SAFE watchdog: if a flight animator's completion never fires
    /// (e.g. its CA animations were stripped while the app backgrounded
    /// mid-flight), the DEFERRED finish/cancel never runs and the pop stays
    /// undecided — a frozen UI. Force-land the SAME animator if it is still
    /// the live flight well past its natural duration. A caught flight nils
    /// flightAnimator, and a landed one tears down, so either legitimately
    /// disarms this; the margin runs on the wall clock, scaled by the debug
    /// slow-motion.
    private func armWatchdog(for animator: UIViewPropertyAnimator,
                             duration: TimeInterval, in view: UIView) {
        let clock = Double(view.window?.layer.speed ?? 1)
        let wall = (duration + 3) / max(clock, 0.001)
        DispatchQueue.main.asyncAfter(deadline: .now() + wall) { [weak self] in
            guard let self, flightAnimator === animator, isInteracting else { return }
            animator.stopAnimation(false)
            animator.finishAnimation(at: .end)
        }
    }

    /// Spring back to fully presented (openFlight). The interactive cancel
    /// is DEFERRED to the spring's landing (same as finishDismiss), so a
    /// catch can seize the return flight — and still commit the pop.
    func cancelDismiss(velocity: CGPoint, completion: @escaping () -> Void) {
        #if DEBUG
        print(String(format: "CANCEL vy=%.0f", velocity.y))
        #endif
        flightIsDismissal = false
        // Insurance: the interactive phase never leaves the root plane (the
        // swap waits for a commit, and committed flights refuse the catch),
        // but any path that somehow cancels from behind the bar must grow
        // back OVER it — presented rest covers the bar.
        root?.moveSceneAboveTabBar()
        guard let detailView, let homeView else {
            // FAIL-SAFE (see runCollapse): a broken scene must still resolve
            // or the overlay stays stuck; return to the presented rest.
            teardown(completed: false)
            completion()
            return
        }
        // The elevation shadow HOLDS through the cancel (fading it mid-air
        // read as de-elevation while the card was still visibly airborne):
        // at the full-screen destination the shadow sits entirely offscreen,
        // and teardown's instant zero lands invisibly under the sheet.
        // This flight's target sits ABOVE the released card, so toward-
        // target — the sign initialSpringVelocity expects — is an UPWARD
        // flick: -velocity.y, the opposite convention from normalized()'s
        // collapse direction. UIKit's unit is remaining animation distance
        // per second, so divide by the view's own displacement back to
        // identity. A downward release floors to 0: the spring starts from
        // rest rather than taking a wrong-signed kick toward the target.
        let returnTravel = max(abs(detailView.transform.ty), 1)
        let v0 = min(max(-velocity.y, 0) / returnTravel, 8)
        let spring = UISpringTimingParameters(
            dampingRatio: DragTuning.bounceDamping,
            initialVelocity: CGVector(dx: 0, dy: v0))
        let animator = UIViewPropertyAnimator(
            duration: DragTuning.openFlightDuration, timingParameters: spring)
        animator.addAnimations {
            detailView.transform = .identity
            self.maskView?.apply(frame: detailView.bounds,
                                 radii: .uniform(self.displayRadius))
            self.detail?.setHeroBottomRadius(ZoomStyle.cornerRadius)
            self.scrim?.alpha = 0.25
            homeView.transform = self.recedeTransform(0.94)
            self.sceneOverlayHost?.view.alpha = 0 // chrome retreats with the cancel
            self.landingShadowRig?.alpha = 0
        }
        animator.addCompletion { [weak self] position in
            guard let self, position == .end else { return } // .current = caught
            teardown(completed: false)
            completion()
        }
        flightAnimator = animator
        animator.startAnimation()
        armWatchdog(for: animator, duration: DragTuning.openFlightDuration, in: detailView)
    }

    /// Seizes an in-flight OPEN morph or cancel spring and hands the card
    /// back to the finger — the system-zoom mid-air re-grab. The deferred
    /// finish/cancel never fires (the animator ends at .current, which the
    /// completions ignore), so the caught drag is free to commit or cancel
    /// as if the release had never happened. False when nothing is in
    /// flight — and for every COMMITTED dismissal (dive or collapse), which
    /// deliberately refuses the grab and flies home.
    func catchFlight() -> Bool {
        guard let detail, let detailView else { return false }
        if diveLink != nil { return false }
        if let animator = flightAnimator, animator.state == .active,
           flightIsDismissal { return false }
        if let animator = flightAnimator, animator.state == .active {
            #if DEBUG
            print("CATCH cancel-spring")
            #endif
            animator.stopAnimation(false)
            animator.finishAnimation(at: .current) // on-screen pose becomes the model
            flightAnimator = nil
        } else if let open = openAnimator, open.state == .active {
            #if DEBUG
            print("CATCH open")
            #endif
            // Mid-OPEN grab (the system zoom's both-ways catchability):
            // fold the open at its on-screen pose, then build the drag
            // rule's world — the open never armed a dismissal.
            open.stopAnimation(false)
            open.finishAnimation(at: .current)
            openAnimator = nil
            retireOpenObserver()
            armFromCaughtOpen()
        } else {
            return false
        }
        // A direct flight's racing mask folds to its on-screen pose too,
        // so the regrab baseline below reads presentation truth.
        if let race = maskRaceAnimator, race.state == .active {
            race.stopAnimation(false)
            race.finishAnimation(at: .current)
        }
        maskRaceAnimator = nil
        // Every catch resumes an interactive DISMISSAL drag, and the
        // interactive phase lives above the bar — the only catchable flights
        // (the open, the cancel spring) never left the root plane, so there
        // is nothing to move here.
        // Blend baseline: updateDrag morphs from the caught pose onto the
        // drag rule over the first stretch of new finger travel.
        regrabTransform = detailView.transform
        regrabMaskFrame = maskView?.frame ?? .zero
        regrabMaskRadii = maskView?.radii ?? .uniform(0)
        regrabHeroBottom = detail.heroBottomRadius
        // Re-establish the held-drag scene in one grab beat: shadow back up,
        // scrim/home to their hold values, the resting hero crop, and any
        // mid-commit page-N cover fade undone.
        liftShadow(over: 0.15)
        // Capture the RETIRING cover locally: a quick re-release within
        // these 0.15s starts a new collapse that assigns a NEW coverFade —
        // a completion reading the property at fire time would remove the
        // new flight's cover and land page-N pixels over a page-1 card.
        let retiringCover = coverFade
        UIView.animate(withDuration: 0.15) {
            self.scrim?.alpha = DragTuning.dragScrimAlpha
            self.homeView?.transform = self.recedeTransform(0.94)
            detail.setHeroCrop(flight: false)
            detail.setHeroCurtain(0) // the live screen returns beneath the caught card
            self.sceneOverlayHost?.view.alpha = 0 // chrome retreats with the catch
            self.landingShadowRig?.alpha = 0 // the caught card sheds its landing shadow
            detailView.layoutIfNeeded()
            retiringCover?.alpha = 0
        } completion: { _ in
            retiringCover?.removeFromSuperview()
            if self.coverFade === retiringCover { self.coverFade = nil }
        }
        return true
    }

    /// A grab seized the OPEN morph: the presentation never armed a
    /// dismissal, so build the drag rule's world from the pose the fold
    /// left on screen. The open's layered mask becomes a standard dismissal
    /// mask at its caught geometry; the rule's rects come from the geometry
    /// present() recorded (no forced layout pass mid-grab). The landing
    /// target is re-measured from the live marker — but a catch necessarily
    /// happens inside the card's press-release spring, so keep the measured
    /// CENTER (the press is center-anchored) and take the SIZE from the
    /// marker's untransformed bounds, the same normalization present()
    /// bakes into presentSourceRect (which remains the dead-marker
    /// fallback).
    private func armFromCaughtOpen() {
        guard let detail, let detailView, let root else { return }
        // Same seam as armDismissal: the caught open becomes an interactive
        // dismissal drag, which lives above the bar — a commit's own swap
        // decides the plane later (dropBehindBarIfLandingNeedsIt), and the
        // measurements below stay valid across it.
        isInteracting = true
        detail.prepareForCollapse() // idempotent; scrolls already frozen
        detail.markInFlight()
        handCardItsPage()
        // A caught drag is a live dismissal drag — content touches return
        // to their normal-drag state (the finger owns the screen anyway).
        detail.setContentTouchesEnabled(true)
        // The fold wrote mid-morph frames into a CLEAN resting-constraint
        // tree: the shared tail's setHeroCrop(flight: false) is a guard
        // no-op here, so dirty the page layout explicitly — the tail's
        // ANIMATED layoutIfNeeded then carries the caught crop home.
        detail.setHeroNeedsCropLayout()
        pinHomeOffset() // match armDismissal: settle on drift-free geometry
        let held = homeView?.transform ?? .identity
        homeView?.transform = .identity
        let live = root.overlayContainer.convert(home?.cardFrame ?? .zero, from: home?.view)
        homeView?.transform = held
        if live.width >= 1 {
            let restingSize = home?.activeSource?.bounds.size ?? live.size
            sourceRect = CGRect(
                x: live.midX - restingSize.width / 2,
                y: live.midY - restingSize.height / 2,
                width: restingSize.width, height: restingSize.height)
        } else {
            sourceRect = presentSourceRect
        }
        // The dismissal mask that replaces the open's layered one takes its
        // caught corners, each its own: they are blends of the card and the
        // display, the family this card's mask draws (the hero's own bottom
        // corners are still at rest — the open never moves them).
        let caught = detailView.mask as? CornerClipView
        let mask = SplitCornerView(card: cardRadii)
        mask.apply(frame: caught?.frame ?? detailView.bounds,
                   radii: caught?.radii ?? .uniform(displayRadius))
        detailView.mask = mask
        maskView = mask
        heroRect = presentRestingHeroRect
        anchor = CGPoint(x: heroRect.midX, y: heroRect.midY)
        installCardChrome()
    }

    // Lift and drop each retire the opposing animation: they are
    // non-additive on one property, so a stale sibling under the other key
    // would re-expose when the newer one auto-removes.
    private func liftShadow(over duration: TimeInterval) {
        guard let layer = shadowHost?.layer else { return }
        let lift = CABasicAnimation(keyPath: "shadowOpacity")
        lift.fromValue = layer.presentation()?.shadowOpacity ?? layer.shadowOpacity
        lift.toValue = ZoomStyle.flightShadowOpacity
        lift.duration = duration
        layer.removeAnimation(forKey: "shadowDrop")
        layer.shadowOpacity = ZoomStyle.flightShadowOpacity
        layer.add(lift, forKey: "shadowLift")
    }

    private func dropShadow(over duration: TimeInterval) {
        guard let layer = shadowHost?.layer else { return }
        let drop = CABasicAnimation(keyPath: "shadowOpacity")
        drop.fromValue = layer.presentation()?.shadowOpacity ?? layer.shadowOpacity
        drop.toValue = 0
        drop.duration = duration
        layer.removeAnimation(forKey: "shadowLift")
        layer.shadowOpacity = 0
        layer.add(drop, forKey: "shadowDrop")
    }

    private func normalized(_ velocity: CGPoint, over distance: CGFloat) -> CGFloat {
        min(max(velocity.y / max(distance, 1), 0), 4)
    }

    /// Fail-safe dismantle, no flight: the home left the window (a programmatic
    /// tab switch), so the root-hosted scene has nothing left to collapse into
    /// and must not outlive it. Every live animator is killed first — teardown
    /// assumes the flight already resolved, and a running one would keep
    /// writing frames into a dismantled scene — then the completed path unhides
    /// the card and hands the home plane back its untransformed canvas.
    func abort() {
        guard scrim != nil || shadowHost != nil else { return }
        for animator in [flightAnimator, maskRaceAnimator, openAnimator] {
            guard let animator, animator.state == .active else { continue }
            animator.stopAnimation(true)
        }
        stopDive()
        detailView?.layer.removeAllAnimations()
        scrim?.layer.removeAllAnimations()
        homeView?.layer.removeAllAnimations()
        homeView?.transform = .identity
        teardown(completed: true)
    }

    /// Resolves a dismissal. `completed` dismantles the whole presentation
    /// (the card landed home); `!completed` returns the persistent scene to
    /// its presented rest state (the cancel's spring already restored the
    /// scrim/recede — only the dismissal-armed extras retire).
    private func teardown(completed: Bool) {
        #if DEBUG
        print("TEARDOWN completed=\(completed)")
        perfMark(completed ? "landed" : "cancelled")
        perfEnd()
        if completed, let root, let home {
            let marker = root.overlayContainer.convert(home.cardFrame, from: home.view)
            let flown = detailView.map { root.overlayContainer.convert(heroRect, from: $0) }
            print(String(format: "LANDCHK arm=%.2f flown=%.2f marker=%.2f off=%.2f inset=%.2f",
                         sourceRect.minY, flown?.minY ?? -999, marker.minY,
                         homeScroll?.contentOffset.y ?? -999,
                         homeScroll?.adjustedContentInset.top ?? -999))
        }
        #endif
        detailView?.mask = nil
        maskView = nil
        // Completed: the landed chrome copy bridges the SwiftUI card's
        // re-render (same trick as the image landing overlay). Cancelled:
        // it just leaves with the arming.
        if let overlayView = sceneOverlayHost?.view {
            if completed, let marker = home?.activeSource {
                // Adoption assigns frame — undefined on a transformed view,
                // and fail-safe teardowns can arrive with the rig transform
                // still mid-flight.
                overlayView.transform = .identity
                marker.adoptLandingOverlay(overlayView)
            } else {
                overlayView.removeFromSuperview()
            }
        }
        sceneOverlayHost = nil
        isInteracting = false
        flightIsDismissal = false
        stopDive()
        flightAnimator = nil
        if let race = maskRaceAnimator, race.state == .active {
            race.stopAnimation(false)
            race.finishAnimation(at: .current)
        }
        maskRaceAnimator = nil
        // The rig leaves in the SAME transaction as the completed path's
        // setCardHidden(false) raised the marker's identical shadow — an
        // atomic swap, never a double-composite and never a gap.
        landingShadowRig?.removeFromSuperview()
        landingShadowRig = nil
        if let open = openAnimator, open.state == .active {
            open.stopAnimation(false)
            open.finishAnimation(at: .current)
        }
        openAnimator = nil
        retireOpenObserver()
        regrabTransform = nil
        coverFade = nil
        if completed {
            // Fail-safe paths reach here without the animator completion's
            // unhide — never leave the home card permanently invisible.
            if home?.activeSource?.state?.isHidden == true {
                home?.setCardHidden(false)
            }
            // The collapse spring already flew the home plane back to
            // identity and the scrim to clear; dismantle the presentation.
            shadowHost?.removeFromSuperview()
            scrim?.removeFromSuperview()
            shadowHost = nil
            scrim = nil
            homeView?.transform = .identity
            // Hand the plane back its window-sized canvas. Content is
            // top-anchored, so the restore is invisible.
            setHomeCanvas(grown: false)
            // The un-recede reprojects safe areas one last time, which can
            // nudge the home scroll's insets and drift its offset AFTER a
            // pixel-exact landing — pin now, after the hierarchy settles,
            // and once more on the next runloop pass.
            pinHomeOffset()
            root?.presentationDidEnd()
            pinHomeOffset()
            DispatchQueue.main.async { [weak self] in
                self?.pinHomeOffset()
                self?.homeScroll = nil
            }
        } else {
            // Back to presented rest: scene persists, ready to re-arm.
            shadowHost?.layer.shadowOpacity = 0
            detail?.markLanded()
            // A caught-then-cancelled OPEN settles here without ever
            // landing the open animator — the bar hand-off happens now
            // (no-op when the open already landed it).
            root?.detailDidTakeStatusBar()
        }
    }
}
