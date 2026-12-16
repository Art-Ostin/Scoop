//
//  EditPreferredYears.swift
//  Scoop
//
//  Created by Art Ostin on 19/01/2026.

import SwiftUI

struct EditPreferredYears: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    //Every age until one is picked. What comes back from the slider is always inside the limits
    private var ages: Binding<ClosedRange<Int>> {
        Binding { (vm.draft.preferredAges ?? .everyone).span } set: { vm.setPreferredAges(AgeRange($0)) }
    }

    //Open until switched off
    private var isOpenToOtherLevel: Binding<Bool> {
        Binding { vm.draft.isOpenToOtherStudyLevel } set: { vm.setOpenToOtherStudyLevel($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxl) { //With the subtitle's line, the title gap: the ages start where every other editor's answers do
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Age Range")
                    .font(.title(32))
                Text("You'll only be matched with people in this range")
                    .font(.body(13, .regular))
                    .foregroundStyle(Color.textSecondary)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) { //Close, as the slider's touch band adds its own room above the thumbs
                readout
                RangeSlider(range: ages, bounds: AgeRange.limits, lowLabel: "Youngest age", highLabel: "Oldest age")
            }
        }
        .padding(.top, Spacing.clearance) //The title on the text editors' line, so the open space falls above the switch and not above the title
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            otherLevelSwitch
        }
        .padding(.horizontal, Spacing.margin)
        .padding(.bottom, Spacing.xl)
        .background(Color.appCanvas)
    }

    //The answer in figures, each rolling as its thumb crosses a year
    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            figure(ages.wrappedValue.lowerBound)
            Text("–")
                .foregroundStyle(Color.textTertiary)
            figure(ages.wrappedValue.upperBound)
        }
        .font(.title(28, .medium)) //A step under the title: the slider's readout, not a second headline
        .monospacedDigit() //The dash holds still while the first figure rolls
        .foregroundStyle(Color.textPrimary)
        .accessibilityHidden(true) //The thumbs read the two ages out
    }

    private func figure(_ age: Int) -> some View {
        Text("\(age)")
            .contentTransition(.numericText(value: Double(age)))
            .animation(.transition, value: age)
    }

    //Always the level they are not: postgrads for an undergrad, undergrads for a postgrad
    private var otherLevelSwitch: some View {
        Toggle(isOn: isOpenToOtherLevel) {
            Text("Open to meeting \(vm.draft.isUndergrad ? "postgrads" : "undergrads")")
                .font(.body(.medium))
                .foregroundStyle(Color.textPrimary)
        }
        .tint(Color.accent)
    }
}

//Two thumbs on one track, a whole number to each stop: the low and the high end of a range. The thumbs never cross.
//One dragged into the other carries it along, so the range is never the wrong way round and a single value stays
//reachable; backed off again before it is let go, it leaves the other where that started, so an overshoot costs nothing
private struct RangeSlider: View {

    //Injected
    @Binding var range: ClosedRange<Int>
    let bounds: ClosedRange<Int>
    var lowLabel = "Minimum" //What VoiceOver calls each thumb
    var highLabel = "Maximum"

    //Local view state
    @GestureState private var isTouching = false //Falls back by itself however the touch ends, a cancelled one included
    @State private var held: End? //The thumb in the hand
    @State private var heldX: CGFloat = 0 //Its centre while held: it rides the finger between stops, and settles on one when let go
    @State private var grabOffset: CGFloat = 0 //From the finger to that centre, so a thumb caught off-centre doesn't jump under it
    @State private var rangeAtGrab = 0...0 //The range as the thumb was taken: where the other end sits unless the held one is carrying it

    private enum End { case low, high }

    private static let thumbSize: CGFloat = 28
    private static let heldThumbSize: CGFloat = 36 //The swell while held
    private static let trackHeight: CGFloat = 6
    private static let touchHeight: CGFloat = 44 //Geometry: the band a touch can land in, the minimum tap target
    private static let partingSlop: CGFloat = 2 //How far a finger on two stacked thumbs travels before its heading picks one

    //The held thumb turns to glass where there is glass; before iOS 26 it stays the white knob, grown
    private static var hasGlass: Bool { if #available(iOS 26.0, *) { true } else { false } }

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            GeometryReader { geometry in
                track(Stops(bounds: bounds, width: geometry.size.width))
            }
            .frame(height: Self.touchHeight)
            limits
        }
        .sensoryFeedback(.selection, trigger: range) //One tick a year
        .onChange(of: isTouching) { _, touching in
            if !touching { withAnimation(.move) { held = nil } } //Each thumb settles onto its stop
        }
    }
}

//Pieces
extension RangeSlider {

    private func track(_ stops: Stops) -> some View {
        let lowX = x(of: .low, in: stops), highX = x(of: .high, in: stops)
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.fillGray)
                .frame(height: Self.trackHeight)
            Capsule()
                .fill(Color.accent)
                .frame(width: max(highX - lowX, 0), height: Self.trackHeight)
                .offset(x: lowX)
            thumb(.low, at: lowX)
            thumb(.high, at: highX)
        }
        .frame(width: stops.width, height: Self.touchHeight, alignment: .leading)
        .contentShape(Rectangle())
        .gesture(drag(in: stops))
    }

    //A white knob at rest. Held, it swells and, on iOS 26, clears to a lens the track shows through, as the system slider's does
    private func thumb(_ end: End, at x: CGFloat) -> some View {
        let isHeld = held == end
        let isLens = isHeld && Self.hasGlass
        let size = isHeld ? Self.heldThumbSize : Self.thumbSize
        let value = end == .low ? range.lowerBound : range.upperBound
        return Circle()
            .fill(Color.white)
            .shadow(.tile)
            .opacity(isLens ? 0 : 1)
            .background { Color.clear.glassEffectIfAvailable(clear: true, isActive: isLens, shape: Circle()) }
            .frame(width: size, height: size)
            .animation(.toggle, value: isHeld)
            .frame(width: Self.thumbSize, height: Self.thumbSize) //Geometry: a fixed slot the swell overflows evenly, so the centre never shifts
            .offset(x: x - Self.thumbSize / 2)
            .zIndex(isHeld ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel(end == .low ? lowLabel : highLabel)
            .accessibilityValue("\(value)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(end, to: value + 1, from: range)
                case .decrement: set(end, to: value - 1, from: range)
                @unknown default: break
                }
            }
    }

    //The two limits, each centred under its end stop
    private var limits: some View {
        HStack(spacing: 0) {
            Text("\(bounds.lowerBound)")
                .fixedSize()
                .frame(width: Self.thumbSize)
            Spacer(minLength: 0)
            Text("\(bounds.upperBound)")
                .fixedSize()
                .frame(width: Self.thumbSize)
        }
        .font(.body(13))
        .foregroundStyle(Color.textTertiary)
        .accessibilityHidden(true)
    }
}

//Touch
extension RangeSlider {

    private func drag(in stops: Stops) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { touch in
                guard let moving = held ?? nearestEnd(to: touch, in: stops) else { return }
                let isGrab = held == nil
                var offset = grabOffset, origin = rangeAtGrab
                if isGrab {
                    origin = range
                    rangeAtGrab = origin
                    let centre = x(of: moving, in: stops)
                    let isOnThumb = abs(touch.startLocation.x - centre) <= Self.touchHeight / 2
                    offset = isOnThumb ? centre - touch.startLocation.x : 0
                    grabOffset = offset
                }
                let fingerX = stops.clamp(touch.location.x + offset)
                //A touch on the bare track calls the nearer thumb over; one already under the finger just follows it
                withAnimation(isGrab && offset == 0 ? .move : nil) {
                    held = moving
                    heldX = fingerX
                }
                set(moving, to: stops.value(at: fingerX), from: origin)
            }
    }

    //Which thumb a touch takes: the nearer one. Two on one stop wait for the finger's heading and part that way,
    //so a range closed to a single value can always be opened again
    private func nearestEnd(to touch: DragGesture.Value, in stops: Stops) -> End? {
        let start = touch.startLocation.x
        let low = stops.x(range.lowerBound), high = stops.x(range.upperBound)
        guard range.lowerBound == range.upperBound else { return abs(start - low) <= abs(start - high) ? .low : .high }
        //A touch off to one side of the pair has already said which; on them, the heading says it
        let side = abs(start - low) > Self.touchHeight / 2 ? start - low : touch.translation.width
        guard abs(side) >= Self.partingSlop else { return nil }
        return side < 0 ? .low : .high
    }

    //One end of `origin` moved to a value inside the bounds, taking the other end with it only as far as it has to go
    private func set(_ end: End, to value: Int, from origin: ClosedRange<Int>) {
        let value = value.clamped(to: bounds)
        let moved = end == .low ? value...max(value, origin.upperBound) : min(value, origin.lowerBound)...value
        if moved != range { range = moved }
    }
}

//Geometry
extension RangeSlider {

    //Where a thumb's centre is drawn: on its stop, or under the finger while held. The other one keeps the stop it had
    //when the held one was taken, and rides with the held one for as long as that is past it
    private func x(of end: End, in stops: Stops) -> CGFloat {
        guard let held else { return stops.x(end == .low ? range.lowerBound : range.upperBound) }
        if held == end { return heldX }
        return end == .low ? min(stops.x(rangeAtGrab.lowerBound), heldX) : max(stops.x(rangeAtGrab.upperBound), heldX)
    }

    //The track's arithmetic at one width: stop ⇄ x. A thumb's centre runs from half a thumb inside one end to half a thumb inside the other
    private struct Stops {
        let bounds: ClosedRange<Int>
        let width: CGFloat

        private var inset: CGFloat { RangeSlider.thumbSize / 2 }
        private var pitch: CGFloat { max(width - inset * 2, 1) / CGFloat(max(bounds.count - 1, 1)) }

        func x(_ value: Int) -> CGFloat { inset + CGFloat(value - bounds.lowerBound) * pitch }
        func value(at x: CGFloat) -> Int { bounds.lowerBound + Int(((x - inset) / pitch).rounded()) }
        func clamp(_ x: CGFloat) -> CGFloat { min(max(x, inset), max(width - inset, inset)) }
    }
}
