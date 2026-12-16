//
//  EditYear.swift
//  Scoop
//
//  Created by Art Ostin on 13/12/2026.
//

import SwiftUI


struct OnboardingStudyLevel: View {

    //Injected
    @Bindable var vm: OnboardingViewModel

    //Local view state
    @State private var year = ""

    var body: some View {
        GenericStudyLevel(year: $year) {
            vm.saveAndNextStep(kp: \.isUndergrad, to: $0 != GenericStudyLevel.postgrad, updateOnly: true)
            vm.saveAndNextStep(kp: \.year, to: $0)
        }
    }
}



struct EditStudyLevel: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    //One answer on screen, two fields behind it: Postgrad or a year, and the flag that follows from it
    private var year: Binding<String> {
        Binding { vm.draft.year } set: {
            vm.set(.year, \.year, to: $0)
            vm.set(.isUndergrad, \.isUndergrad, to: $0 != GenericStudyLevel.postgrad)
        }
    }

    var body: some View {
        GenericStudyLevel(year: year, title: "Level of Study", age: vm.draft.age)
    }
}


//Two tiers on one screen. Postgrad is an answer by itself; Undergrad only shows its four years, and one of those is the answer
struct GenericStudyLevel: View {

    //Injected
    @Binding var year: String //Empty until answered, then "Postgrad" or one of `years`
    var title = "Year"
    var age: Int? = nil //Edit Profile notes the age under the title: a fact on this screen, not one of its answers
    var onPick: (String) -> Void = { _ in } //Onboarding moves on from an answer; Edit Profile's write is the binding's

    //Local view state
    @State private var pickedUndergrad = false //Undergrad is tapped, and no year yet
    @State private var lockRattle = false //Flipped by a tap on the age: each flip rattles the line once

    static let postgrad = "Postgrad"
    private static let ordinals = ["1st", "2nd", "3rd", "4th"] //What the year pills read, under "Which year?"
    static let years = ordinals.map { "\($0) Year" } //What is saved, and read everywhere else

    private static let yearPillWidth: CGFloat = 76 //Geometry: four across the content column, with room between them on the narrowest phone

    //The years' way in: each piece starts this far above its slot, a little small and out of focus, and sets off a beat after the one before it
    private static let yearDrop = Spacing.md //The caption's gap, so a year never starts over its caption
    private static let yearShrunkScale: CGFloat = 0.9
    private static let yearStagger: TimeInterval = 0.06

    //Any answer that isn't Postgrad is a year: one saved before these four existed still reads as Undergrad, with none of them picked
    private var showsYears: Bool { pickedUndergrad || (!year.isEmpty && year != Self.postgrad) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.titleGap) {
            Text(title)
                .font(.title(32))
                .overlay(alignment: .bottomLeading) {
                    //Hung under the title, inside the title gap and taking none of it: the pills sit where every other editor's do
                    if let age {
                        ageLine(age)
                            .fixedSize()
                            .padding(.top, Spacing.xs)
                            .frame(height: 0, alignment: .top) //No height at the title's bottom edge, so the line starts there and runs down from it
                    }
                }
            VStack(alignment: .leading, spacing: Spacing.xl) {
                HStack(spacing: 0) {
                    OptionPill(title: Self.postgrad, isSelected: year == Self.postgrad && !showsYears) {
                        pickedUndergrad = false
                        pick(Self.postgrad)
                    }
                    Spacer(minLength: 0)
                    OptionPill(title: "Undergrad", isSelected: showsYears) {
                        pickedUndergrad = true
                    }
                }
                //Undergrad's follow-up: a caption and one row of narrow pills, so it reads as a second question and not as more levels.
                //It holds its place from the start, so nothing above it moves when it shows
                VStack(alignment: .leading, spacing: Spacing.md) {
                    arriving(step: 0) {
                        Text("Which year?")
                            .font(.body(15, .medium))
                            .foregroundStyle(Color.textSecondary)
                    }
                    HStack(spacing: 0) {
                        ForEach(Self.years.indices, id: \.self) { index in
                            if index > 0 { Spacer(minLength: 0) }
                            arriving(step: index + 1) {
                                OptionPill(title: Self.ordinals[index], width: Self.yearPillWidth, isSelected: year == Self.years[index]) {
                                    pick(Self.years[index])
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.margin)
        .padding(.bottom, Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appCanvas)
    }

    //The age is a fact here, not an answer: a tap on it gets the lock's rattle and the refusal haptic, nothing else
    private func ageLine(_ age: Int) -> some View {
        HStack(spacing: Spacing.labelGap) {
            Text("\(age) years old")
                .font(.body(13, .regular))
                .foregroundStyle(Color.textSecondary)
            Image(systemName: "lock.fill")
                .font(.icon(10, .semibold))
                .foregroundStyle(Color.textTertiary)
                .accessibilityLabel("Locked")
        }
        .showShakeAnimation(bool: lockRattle, amplitude: 0.4) //The words and the lock rattle as one, a 3.6pt swing
        .padding(Spacing.sm) //Geometry: hit-area expansion, the line itself is too slight to tap
        .contentShape(Rectangle())
        .onTapGesture { lockRattle.toggle() }
        .padding(-Spacing.sm)
        .sensoryFeedback(.warning, trigger: lockRattle)
        .accessibilityElement(children: .combine)
    }

    //One piece of the years' block. They come in order, the caption then 1st to 4th, each sliding down into its slot as it comes into focus; they leave together
    private func arriving(step: Int, @ViewBuilder _ piece: () -> some View) -> some View {
        piece()
            .offset(y: showsYears ? 0 : -Self.yearDrop) //Inside the pop, so the pop's spring carries the slide too
            .blurPop(visible: showsYears, scale: Self.yearShrunkScale,
                     show: .present.delay(Double(step) * Self.yearStagger), hide: .dismiss)
            .accessibilityHidden(!showsYears)
    }

    private func pick(_ answer: String) {
        year = answer
        onPick(answer)
    }
}
