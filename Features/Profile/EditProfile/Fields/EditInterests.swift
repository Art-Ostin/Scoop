//
//  EditInterests.swift
//  Scoop
//
//  Created by Art Ostin on 12/07/2025.
//

import SwiftUI
import SwiftUIFlowLayout

struct OnboardingInterests: View {
    //Injected
    let vm: OnboardingViewModel

    //Local view state
    @State private var selected: [String] = []
    

    var body: some View {
        GenericInterests(selected: $selected)
            .nextButton(isValid: selected.count >= 6, padding: 120) {
                vm.saveAndNextStep(kp: \.interests, to: selected)
            }
            .onAppear {
                if let draft = vm.draftProfile {
                    if !draft.interests.isEmpty {
                        selected = draft.interests
                    }
                }
            }
    }
}

struct EditInterests: View {
    //Injected
    let vm: EditProfileViewModel

    //Local view state
    @State private var selected: [String]
    @State private var showEmptyAlert = false

    init(vm: EditProfileViewModel) {
        self.vm = vm
        _selected = .init(wrappedValue: vm.draft.interests)
    }

    //Committed at the back tap, not on disappear: `onDisappear` lands a whole transition late, so the
    //list behind renders its old interests for the length of the slide and then snaps to these
    private func commit() {
        guard selected != vm.draft.interests else { return }
        vm.set(.interests, \.interests, to: selected)
    }
    
    var body: some View {
        GenericInterests(selected: $selected)
            .checkBeforePop(invalid: selected.count < 6, triggerAlert: $showEmptyAlert) { commit() } //At the TAP: the list behind is current before the pop starts
            .onDisappear { commit() } //A net for exits that skip the back button; a second call writes nothing
            .customAlertCard(
                isPresented: $showEmptyAlert,
                title: "Error",
                message: "Please select at least 6 interests",
                onOK: {showEmptyAlert.toggle()}
            )
    }
}

struct GenericInterests: View {
    
    //Injected
    @Binding var selected: [String]

    //Local view state
    @State private var currentScroll: Int? = 0
    @State private var selectedScrollPos = ScrollPosition()
    @State private var openSections: Set<Int> = [] //Empty: every section starts folded to its first three rows
    @State private var ledger = InterestsScrollLedger()
    @State private var reservedRoom: CGFloat = 0 //Page length lent at the instant a section opens: all it is about to gain…
    @State private var releasedRoom: CGFloat = 0 //…and taken back as its rows unfold. Only their difference is ever laid out
    @Namespace private var tabNamespace

    private let maxCount = 10

    //One heading over its blocks of chips. Music keeps its three groups under the one heading, and folds as one section
    var sections: [(title: String, image: String, blocks: [[String]])] {
        let i = Interests.instance
        return [
            ("Social", "figure.socialdance", [i.social]),
            ("Interests", "BookIcon", [i.passions]),
            ("Sports", "tennisball", [i.sports]),
            ("Music", "MyCustomMic", [i.music1, i.music2, i.music3])
        ]
    }
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollTitle(selectedCount: selected.count, totalCount: maxCount, title: "Passions")
                .padding(.top, Spacing.md)
            selectedInterestsView
            interestsSections
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.appCanvas.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            scrollToSection
        }
    }
}

extension GenericInterests {
    
    private var selectedInterestsView: some View {
            ScrollView(.horizontal) {
                HStack(alignment: .top) {
                    ForEach(selected, id: \.self) { selection in
                        OptionCell(text: selection, isCapsule: true, selection: $selected, style: .outlined)
                    }
                }
                .padding(.top, Spacing.xs) //Geometry: headroom for the xmark badge, which overhangs its chip by 6
                .frame(minHeight: 48, alignment: .top) //holds the row open while nothing is selected
                .instantPressDelivery()
            }
            .contentMargins(.all, EdgeInsets(top: 0, leading: Spacing.md, bottom: 0, trailing: Spacing.xl), for: .scrollContent)
            .scrollPosition($selectedScrollPos)
            .onChange(of: selected.count) { oldValue, newValue in
                if newValue > oldValue {
                    Task {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        withAnimation(.move) { selectedScrollPos.scrollTo(edge: .trailing) }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.vertical, Spacing.md)
        }

    @ViewBuilder
    private var interestsSections: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(sections.indices, id: \.self) { idx in
                        let section = sections[idx]
                        InterestSection(title: section.title, image: section.image, blocks: section.blocks,
                                        selected: $selected, maxCount: maxCount,
                                        isOpen: openSections.contains(idx), isLast: idx == sections.count - 1) { change in
                            toggle(idx, change, proxy: proxy)
                        }
                        .id(idx) //The proxy's handle on the section: the same value as its ForEach id, which the scroll position reads
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(InterestsFoldSpec.gridSpace)).minY } action: { ledger.sectionTops[idx] = $0 }
                    }
                }
                .scrollTargetLayout()
                .coordinateSpace(.named(InterestsFoldSpec.gridSpace))
                //A fold lays the grid out afresh on every frame. The scroll's own .move, below, fires whenever the bar's section changes, mid-fold
                //included, and would ease that one frame's step over its 0.4s: the sections under the fold trailing behind it. Kept out of the
                //grid unless the transaction is the fold's own; the scroll itself still takes it
                .transaction { if !$0.isInterestsFold, $0.animation == Animation.move { $0.animation = nil } }
                .padding(.bottom, Spacing.clearance)
                //An opening section's heading scrolls to the top, and the scroll picks that target before a row has unfolded: under the
                //last section the folded page ends too soon to reach it. So the page is its final length from the tap. Two paddings,
                //not one: a single value set and animated home in the same turn would never leave zero
                .padding(.bottom, reservedRoom)
                .padding(.bottom, -releasedRoom)
            }
            .contentMargins(.top, 36, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .scrollPosition(id: $currentScroll, anchor: .leading)
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in ledger.geometry = geometry }
            .padding(.horizontal)
            .animation(.move, value: currentScroll)
            .customScrollFade(height: 50, showFade: true)
        }
    }
    
    private var scrollToSection: some View {
        CustomScrollTab(height: 20)  {
            HStack {
                let scroll = min(currentScroll ?? 0, 3)
                ForEach(0...3, id: \.self) { idx in
                    let section = sections[idx]
                    let isSelected = scroll == idx
                    Text(section.title)
                        .shrinkPress {
                            withAnimation(.toggle) {
                                currentScroll = idx
                            }
                        }
                        .foregroundStyle(isSelected ? .accent : .black)
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: CornerRadius.md)
                                    .frame(width: idx == 1 ? 65 : 50, height: 3)
                                    .foregroundStyle(Color.accent)
                                    .offset(y: 12)
                                    .matchedGeometryEffect(id: "tabUnderline", in: tabNamespace)
                            }
                        }
                    if idx != 3 {
                        Spacer()
                    }
                }
            }
            .animation(.toggle, value: currentScroll)
        }
        .padding(.bottom, Spacing.sm)
        .padding(.horizontal)
    }
}


// MARK: - Folding a section
extension GenericInterests {

    //One transaction for the fold and for whatever the page does about it, so the two move as one. Opening always
    //brings the section's heading to the top margin, where the first one rests when the screen opens
    private func toggle(_ index: Int, _ change: InterestsFoldChange, proxy: ScrollViewProxy) {
        let isOpening = !openSections.contains(index)
        let move = isOpening ? FoldedPageMove.toHeading : pageMove(closing: index, losing: change.height)

        if isOpening { //In one frame, ahead of the fold: the room the heading's scroll needs is there before it is asked for
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { reservedRoom += change.height }
        }

        var transaction = Transaction(animation: change.animation)
        transaction.isInterestsFold = true
        if move == .held { transaction.scrollContentOffsetAdjustmentBehavior = .disabled } //In place: the scroll makes no move of its own
        withTransaction(transaction) {
            if isOpening {
                openSections.insert(index)
                releasedRoom += change.height //On the fold's own curve, so the page never runs shorter than it will end
            } else {
                openSections.remove(index)
            }
            if move == .toHeading { proxy.scrollTo(index, anchor: .top) }
        }
    }

    //What the page does as a section closes. Closed from the label at its foot, its heading can be far above the screen
    private func pageMove(closing index: Int, losing lost: CGFloat) -> FoldedPageMove {
        guard let geometry = ledger.geometry, let top = ledger.sectionTops[index] else { return .carried }
        let offset = geometry.contentOffset.y
        let parked = top - geometry.contentInsets.top //The offset that rests the heading on the top margin
        let furthest = geometry.contentSize.height - lost - geometry.containerSize.height + geometry.contentInsets.bottom //As far as the shorter page scrolls

        if offset > parked + 1 { //Geometry: 1pt float-jitter tolerance. Past it, the heading is above the margin
            return parked <= furthest ? .toHeading : .carried
        }
        return offset <= furthest ? .held : .carried
    }
}

//What the page does while a section opens or closes
private enum FoldedPageMove {
    case held      //Nothing: the heading is on screen and the shorter page still reaches this far
    case toHeading //Scrolls the heading onto the top margin: every opening, and a closing whose heading is above it
    case carried   //Left to the scroll view: the shorter page ends above this offset, and the scroll follows its content up
}

///Marks a fold's own transaction, so the grid can tell it from the scroll's
private struct InterestsFoldTransactionKey: TransactionKey {
    static let defaultValue = false
}

extension Transaction {
    fileprivate var isInterestsFold: Bool {
        get { self[InterestsFoldTransactionKey.self] }
        set { self[InterestsFoldTransactionKey.self] = newValue }
    }
}

///Where the scroll and its sections are, for the moment a section closes. A class, and not observable: it is written on
///every scroll frame and read only at a tap, so as state it would redraw the grid each frame
private final class InterestsScrollLedger {
    var geometry: ScrollGeometry?
    var sectionTops: [Int: CGFloat] = [:] //By section, in the scroll's content
}


struct InterestSection: View {

    //Injected
    let title: String
    let image: String
    let blocks: [[String]] //One flow of chips each. Only Music has more than one
    @Binding var selected: [String]
    let maxCount: Int
    let isOpen: Bool
    let isLast: Bool
    let onToggle: (InterestsFoldChange) -> Void

    //Local view state
    @State private var optionsHeight: CGFloat = 0 //The options' own height, before any clamp. Here, not in the fold: the heading folds from it too
    @State private var pitch = InterestsFoldSpec.estimatedPitch //One row and the gap under it

    var body: some View {
        VStack(alignment: .leading) {
            heading
                .padding(.horizontal, Spacing.xxs)
                .padding(.bottom, Spacing.md)

            options
                .modifier(InterestsFold(progress: isOpen ? 1 : 0, isOpen: isOpen, title: title,
                                        fullHeight: $optionsHeight, pitch: $pitch, onToggle: onToggle))
                .offset(x: -Spacing.xxs) //Keeps the chips aligned with the section header
        }
        .padding(.bottom, isLast ? 0 : Spacing.xl) //Section → section, measured from the label that now ends each one
    }
}


extension InterestSection {

    //How many of the section's options are picked. It sits by the title, as a folded section keeps most of them out of sight
    private var pickedCount: Int { blocks.joined().filter { selected.contains($0) }.count }

    //Folds the section as the label at its foot does, so an open one closes without a scroll down to it
    private var heading: some View {
        let fold = InterestsFoldMetrics(progress: isOpen ? 1 : 0, pitch: pitch, fullHeight: optionsHeight)
        return HStack(alignment: .center, spacing: Spacing.lg) {
            sectionImage
            sectionTitle
        }
        .expandHitArea(EdgeInsets(top: Spacing.sm, leading: Spacing.xxs, bottom: Spacing.sm, trailing: Spacing.lg)) //A 44pt target that stops short of the first row
        .shrinkPress { onToggle(fold.change) }
        .allowsHitTesting(fold.folds) //A section too short to fold has nothing to toggle
        .accessibilityLabel(title)
        .accessibilityValue(pickedCount > 0 ? "\(pickedCount) selected" : "")
        .accessibilityHint(isOpen ? "Shows fewer options" : "Shows all options")
    }

    private var sectionTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.labelGap) {
            Text(title)
                .font(.body(20))
            Text("\(pickedCount)")
                .font(.body(14))
                .foregroundStyle(Color.textSecondary)
                .contentTransition(.numericText())
                .opacity(pickedCount > 0 ? 1 : 0) //Stays in the layout at none, so the heading never shifts
        }
        .offset(y: 1)
        .animation(.transition, value: pickedCount)
    }

    private var sectionImage: some View {
        Image(image)
            .resizable()
            .frame(width: 22, height: 20)
    }

    //A flow of chips per block, the blocks a step further apart than their rows
    private var options: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            ForEach(blocks.indices, id: \.self) { index in
                FlowLayout(mode: .scrollable, items: blocks[index], itemSpacing: InterestsFoldSpec.chipGap) { option in
                    OptionCell(text: option, maxCount: maxCount, isCapsule: true, selection: $selected)
                        .modifier(FoldedRowGate())
                }
            }
        }
    }
}


// MARK: - The fold

///What a fold hands back when its label or its heading is tapped
struct InterestsFoldChange {
    let animation: Animation //The curve for a reveal this tall
    let height: CGFloat      //What the section loses when it closes
}

///What the fold is measured in. A plain enum, so the geometry closures, which do not run on the main actor, can read it
private enum InterestsFoldSpec {
    static let gridSpace = "interestsGrid" //The scroll's content: a section reads its own top in it
    static let foldSpace = "interestsFold" //One section's options: a chip reads its row in it
    static let chipGap = Spacing.xs        //FlowLayout pads every chip by this all round, so two rows of chips sit twice it apart
    static let rows: CGFloat = 3           //Rows a folded section shows whole
    static let peek: CGFloat = 0.7         //How much of the fourth row's pitch shows under the veil
    static let closingRows: CGFloat = 2    //The veil keeps its height until this many rows are left to open, then closes over them
    static let unfoldRows: CGFloat = 3     //A reveal taller than this many rows takes .unfold; a shorter one, .expand
    static let handleHeight = Spacing.lg   //The label's row

    //One row's pitch as its font predicts it, so a section holds its folded height from the first layout. The measured row replaces it
    static var estimatedPitch: CGFloat {
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: 14) //Geometry: OptionCell's capsule type size
        return UIFont.body(size).lineHeight.rounded(.up) + 2 * Spacing.sm + 2 * chipGap
    }
}

///A fold at one instant. Every length is posed from `progress`, so the rows, the veil and the label cannot drift apart
private struct InterestsFoldMetrics {
    let progress: CGFloat   //0 folded … 1 open
    let pitch: CGFloat      //One row and the gap under it
    let fullHeight: CGFloat //The options' own height

    init(progress: CGFloat, pitch: CGFloat, fullHeight: CGFloat) {
        self.progress = min(max(progress, 0), 1) //A spring runs past both ends; a clamp must not
        self.pitch = pitch
        self.fullHeight = fullHeight
    }

    //Where the whole rows end while folded
    var foldLine: CGFloat { pitch * InterestsFoldSpec.rows }

    //FlowLayout reports no height on its first pass, so anything under one row is not a measurement yet
    private var isMeasured: Bool { fullHeight >= pitch }

    //Only a section with a fourth row folds. Until it is measured it is taken to have one, so the clamp is on from the first layout
    var folds: Bool { pitch > 0 && (!isMeasured || fullHeight > foldLine + pitch / 2) }

    //How far the sharp rows' foot travels to open
    var travel: CGFloat { isMeasured ? max(fullHeight - foldLine, 0) : pitch }

    //The foot of the rows drawn sharp
    var sharpEdge: CGFloat { foldLine + travel * progress }

    //The veil under them: the fourth row's peek while folded, closing to nothing over the last rows of the way open
    var veilHeight: CGFloat {
        guard pitch > 0 else { return 0 }
        let peek = pitch * InterestsFoldSpec.peek
        let closing = max(min(travel, pitch * InterestsFoldSpec.closingRows), peek) //Never under the peek, or the foot would rise as the section opened
        return peek * min(travel * (1 - progress) / closing, 1)
    }

    //The options' visible height: sharp rows, then veil
    var height: CGFloat { sharpEdge + veilHeight }

    //The clamp comes off once open (the options take their own height, as a settled drawer does) and for a section with nothing to fold
    var clampedHeight: CGFloat? { folds && progress < 1 ? height : nil }

    //The label's centre, down from the options' foot: a row gap. Folded, that clears the veil, so no word sits on the fading row
    var handleDrop: CGFloat { Spacing.xs }

    //Room under the options for the label's row
    var tail: CGFloat { folds ? handleDrop + InterestsFoldSpec.handleHeight / 2 : 0 }

    //What closing takes off the section
    var closingLoss: CGFloat {
        let open = InterestsFoldMetrics(progress: 1, pitch: pitch, fullHeight: fullHeight)
        let folded = InterestsFoldMetrics(progress: 0, pitch: pitch, fullHeight: fullHeight)
        return (open.height + open.tail) - (folded.height + folded.tail)
    }

    //A tall reveal reads as a snap at the standard step
    var animation: Animation { travel > pitch * InterestsFoldSpec.unfoldRows ? .unfold : .expand }

    //What a tap hands back
    var change: InterestsFoldChange { InterestsFoldChange(animation: animation, height: closingLoss) }
}

///Folds a section's options to three rows. Folded, the fourth dissolves into the page under a veil (the canvas, faded
///in over it) with "Show all" beneath. A tap opens the rest; the same label, now "Show less" under the last row, closes it again.
///`progress` is the one animated value: the rows, the veil and the label are all posed from it
private struct InterestsFold: ViewModifier, Animatable {

    //Injected
    var progress: CGFloat
    let isOpen: Bool //Where `progress` is heading: what can be tapped follows it at once
    let title: String
    @Binding var fullHeight: CGFloat //The options' own height, before any clamp
    @Binding var pitch: CGFloat
    let onToggle: (InterestsFoldChange) -> Void

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let fold = InterestsFoldMetrics(progress: progress, pitch: pitch, fullHeight: fullHeight)
        let hiddenRowsLine: CGFloat? = fold.folds && !isOpen ? fold.foldLine : nil

        content
            .fixedSize(horizontal: false, vertical: true) //Every row keeps its height: the clamp below must not compress one
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
            .coordinateSpace(.named(InterestsFoldSpec.foldSpace))
            .environment(\.interestsFoldLine, hiddenRowsLine)
            .background(alignment: .top) { rowSizer }
            .frame(height: fold.clampedHeight, alignment: .top)
            .padding(.horizontal, Spacing.md) //The clip is for the fold line alone: a chip's shake and its badge still overrun the sides
            .clipped()
            .overlay(alignment: .bottom) { if fold.folds { veil(fold) } } //Inside the side room, so it fades an overrunning badge too
            .padding(.horizontal, -Spacing.md)
            .padding(.bottom, fold.tail)
            .overlay(alignment: .bottom) { if fold.folds { handle(fold) } }
    }
}

extension InterestsFold {

    //One hidden chip in its flow padding: a row's pitch, and from it every length of the fold
    private var rowSizer: some View {
        OptionCell(text: "Ag", isCapsule: true, selection: .constant([]))
            .padding(InterestsFoldSpec.chipGap)
            .fixedSize()
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if $0 > 0 { pitch = $0 } }
    }

    //The fourth row's fade: the page's own canvas over the band at the sharp rows' foot, clear at the band's top and whole
    //at its foot, so the row under it dissolves into the page. The straight ramp: the band is under a row tall
    private func veil(_ fold: InterestsFoldMetrics) -> some View {
        LinearGradient.evenCanvasFade(.appCanvas, startPoint: .bottom, endPoint: .top)
            .frame(height: fold.veilHeight)
            .allowsHitTesting(false)
    }

    //One label for both states. The chevron turned over *is* chevron.up, and the wording crosses over at the half-way mark:
    //one out by it, the other in from it. Folded, its reach is the whole veil, so the faded row opens the section too
    private func handle(_ fold: InterestsFoldMetrics) -> some View {
        HStack(spacing: Spacing.xxs) {
            Text("Show less") //The wider wording sizes the pair
                .opacity(Double(max(2 * fold.progress - 1, 0)))
                .overlay(alignment: .trailing) { Text("Show all").fixedSize().opacity(Double(max(1 - 2 * fold.progress, 0))) }
            Image(systemName: "chevron.down")
                .font(.icon(11, .semibold))
                .rotationEffect(.degrees(Double(fold.progress) * 180))
        }
        .font(.body(13))
        .foregroundStyle(Color.textSecondary)
        .frame(height: InterestsFoldSpec.handleHeight)
        .frame(maxWidth: isOpen ? nil : .infinity) //Folded, the row runs the section's width, and its reach with it
        .expandHitArea(reach(fold))
        .shrinkPress { onToggle(fold.change) }
        .accessibilityLabel(isOpen ? "Show fewer \(title) options" : "Show all \(title) options")
    }

    //How far past its own row the label takes a tap
    private func reach(_ fold: InterestsFoldMetrics) -> EdgeInsets {
        guard !isOpen else { //Open: its own neighbourhood, and none of the last row above it
            return EdgeInsets(top: Spacing.xxs, leading: Spacing.lg, bottom: Spacing.md, trailing: Spacing.lg)
        }
        let up = max(fold.veilHeight + fold.handleDrop - InterestsFoldSpec.handleHeight / 2, 0) //From the row's top up to the sharp rows' foot
        return EdgeInsets(top: up, leading: 0, bottom: Spacing.md, trailing: 0)
    }
}

///Takes a chip out of reach while its row is folded away. The clip and the veil hide a row from the eye only: its button
///would still answer a tap, over whatever now sits where it was, and VoiceOver would still read it out
private struct FoldedRowGate: ViewModifier {

    //Local view state
    @Environment(\.interestsFoldLine) private var foldLine
    @State private var top: CGFloat = 0 //The chip's top within its section's options

    func body(content: Content) -> some View {
        let isFoldedAway = foldLine.map { top >= $0 } ?? false
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(InterestsFoldSpec.foldSpace)).minY } action: { top = $0 }
            .allowsHitTesting(!isFoldedAway)
            .accessibilityHidden(isFoldedAway)
    }
}

extension EnvironmentValues {
    @Entry var interestsFoldLine: CGFloat? = nil //Set while a section is folded: a chip whose top is at or under it sits in a hidden row
}
