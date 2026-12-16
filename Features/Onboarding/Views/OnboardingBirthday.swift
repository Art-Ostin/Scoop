//
//  OnboardingBirthday.swift
//  Scoop
//
//  Created by Art Ostin on 15/12/2026.
//

import SwiftUI

//The Birthday step, built as the code screen is: slots that only draw what the app's own keypad types.
//A birthday is asked once and never edited, so it opens the flow and says so under its title
struct OnboardingBirthday: View {

    //Injected
    let vm: OnboardingViewModel

    //Local view state
    @State private var digits: String //Day, month and year run together as typed: eight figures when complete
    @State private var unlanded = 0 //How many of those the slots have yet to show: a decade's two figures, filled in but landing one by one
    @State private var asksForBirthday = false //Next was tapped without a birthday it can take
    private static let titleDrop = EnterEmailView.titleTop - 54 //Geometry: the code screen's title drop, less this screen's 54pt bar. That sheet's top edge is where this bar's is, so the two titles sit at one height

    init(vm: OnboardingViewModel) {
        self.vm = vm
        _digits = State(initialValue: Self.savedDigits(vm.draftProfile?.dateOfBirth)) //Not in onAppear: figures added mid-slide don't move with the screen
    }

    var body: some View {
        VStack(spacing: Spacing.lg) { //The code screen's stack, gap for gap: title, subtitle, slots, then the line that answers them
            Spacer(minLength: 0)
                .frame(maxHeight: Self.titleDrop - Spacing.lg) //With the stack's own gap under it, the full drop
                .layoutPriority(1) //Takes all of it first: only a phone too short for this stack and Next together gives some up

            VStack(spacing: Spacing.xs) {
                SignUpTitle(text: "Birthday")
                Text("You \(Text("cannot").font(.body(13, .bold))) change this once your profile is created")
                    .font(.body(13, .italic))
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, Spacing.titleGap)

            BirthdaySlots(digits: String(digits.dropLast(unlanded)))

            Text(note?.text ?? " ") //Laid out before it has anything to say, so the stack is one height throughout
                .font(.body(12, .medium))
                .foregroundStyle(note?.isError == true ? Color.dangerRed : Color.textSecondary)
                .contentTransition(.opacity)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.margin)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.lg) {
                NextButton(isValid: birthday != nil, isRefusing: $asksForBirthday) {
                    if let birthday { vm.saveAndNextStep(kp: \.dateOfBirth, to: birthday) }
                }
                .padding(.horizontal, Spacing.margin)

                DigitKeyboard(text: Binding { digits } set: { take($0) }) {
                    Self.canBegin(Self.completed($0))
                }
            }
        }
        .background(Color.appCanvas)
        .animation(.transition, value: note?.text)
        .onChange(of: digits) { asksForBirthday = false } //Typing answers it, without waiting out its time
        .task(id: unlanded) { await landNextFigure() }
        .sensoryFeedback(.impact(weight: .light), trigger: unlanded) { $1 < $0 } //The keypad's own tap, for each figure it was spared
    }
}

// The decade that types itself
extension OnboardingBirthday {

    private static let landingBeat = Duration.milliseconds(100) //A very quick double tap's pace

    //Everything but the slots has the decade at once, so a key pressed while it lands is never out of step: it lands the rest
    private func take(_ typed: String) {
        digits = Self.completed(typed)
        unlanded = max(0, digits.count - typed.count)
    }

    //Each landing changes the id its task runs on, which starts the next
    private func landNextFigure() async {
        guard unlanded > 0 else { return }
        try? await Task.sleep(for: Self.landingBeat)
        guard !Task.isCancelled, unlanded > 0 else { return }
        unlanded -= 1
    }
}

// The date the figures spell
extension OnboardingBirthday {

    private static let calendar = Calendar(identifier: .gregorian) //The years typed are Gregorian, whatever calendar the phone keeps

    private static let minimumAge = 18

    //The birthday Next takes: a real date that makes them old enough
    private var birthday: Date? {
        guard let typedDate, let age, age >= Self.minimumAge else { return nil }
        return typedDate
    }

    private var age: Int? {
        typedDate.flatMap { Self.calendar.dateComponents([.year], from: $0, to: .now).year }
    }

    //The line under the slots once all eight figures are in: their age, or that they are too young.
    //The keypad types only real dates, so there is no third answer. Before that, it speaks only to a tap on Next
    private var note: (text: String, isError: Bool)? {
        guard let age else { return asksForBirthday ? ("Please write a valid birthday", true) : nil }
        return age < Self.minimumAge ? ("You must be \(Self.minimumAge) or over", true) : ("\(age) years old", false)
    }

    //nil until the eight figures name a real day before today
    private var typedDate: Date? {
        guard digits.count == BirthdayPart.figureCount,
              let day = Int(BirthdayPart.day.typed(in: digits)),
              let month = Int(BirthdayPart.month.typed(in: digits)),
              let year = Int(BirthdayPart.year.typed(in: digits))
        else { return nil }
        return Self.pastDate(day: day, month: month, year: year)
    }

    private static func pastDate(day: Int, month: Int, year: Int) -> Date? {
        let typed = DateComponents(calendar: calendar, year: year, month: month, day: day)
        guard typed.isValidDate, let date = typed.date else { return nil } //Unchecked, a 31st of February rolls into March
        return date < calendar.startOfDay(for: .now) ? date : nil
    }

    //Whether a real day before today can still start with these figures: the keys the keypad keeps lit.
    //Too young is not its business: a keypad that stopped at 18 would show which year to claim
    private static func canBegin(_ digits: String) -> Bool {
        guard digits.count <= BirthdayPart.figureCount else { return false }
        let days = BirthdayPart.day.values(1...31, openTo: digits)
        let months = BirthdayPart.month.values(1...12, openTo: digits)
        let years = BirthdayPart.year.typed(in: digits).isEmpty
            ? [2000] //A leap year until theirs is begun, so the 29th of February stays open
            : BirthdayPart.year.values(1900...calendar.component(.year, from: .now), openTo: digits)
        return years.contains { year in
            months.contains { month in
                days.contains { pastDate(day: $0, month: month, year: year) != nil }
            }
        }
    }

    //What the slots hold once a key lands. Everyone here was born in the 1990s or the 2000s, so a year's first figure brings its decade
    private static func completed(_ typed: String) -> String {
        let dayAndMonth = typed.prefix(BirthdayPart.year.figures.lowerBound)
        return switch typed.dropFirst(dayAndMonth.count) {
        case "1", "19999": dayAndMonth + "199" //The fifth figure is someone typing the year out: 1-9 already reads 1999, so the next 9
        case "2", "20000": dayAndMonth + "200" //reopens the last place, and 1-9-9-5 still ends as 1995
        case "19", "20": String(dayAndMonth) //Only delete leaves these: it takes the decade back whole, as it came
        default: typed
        }
    }

    //Back on this step, the slots show the birthday already given
    private static func savedDigits(_ saved: Date?) -> String {
        guard let saved else { return "" }
        let parts = calendar.dateComponents([.day, .month, .year], from: saved)
        return String(format: "%02d%02d%04d", parts.day ?? 0, parts.month ?? 0, parts.year ?? 0)
    }
}

//A birthday's three parts in the order they are typed, and where each sits in the run of figures
private enum BirthdayPart: CaseIterable {
    case day, month, year

    static let figureCount = 8

    var placeholder: String {
        switch self {
        case .day: "DD"
        case .month: "MM"
        case .year: "YYYY"
        }
    }

    var figures: Range<Int> {
        switch self {
        case .day: 0..<2
        case .month: 2..<4
        case .year: 4..<8
        }
    }

    func typed(in digits: String) -> Substring {
        digits.dropFirst(figures.lowerBound).prefix(figures.count)
    }

    //The values this part could still end as: 1 typed of a day leaves the 10th to the 19th
    func values(_ all: ClosedRange<Int>, openTo digits: String) -> [Int] {
        let typed = typed(in: digits)
        let untyped = figures.count - typed.count
        guard let lowest = Int(typed + String(repeating: "0", count: untyped)),
              let highest = Int(typed + String(repeating: "9", count: untyped))
        else { return [] }
        return all.filter { (lowest...highest).contains($0) }
    }
}

//The three slots, each on its own rule: its placeholder until a figure lands, and the code screen's caret where the next one will
private struct BirthdaySlots: View {

    //Injected
    let digits: String

    var body: some View {
        HStack(spacing: Spacing.sm) {
            ForEach(BirthdayPart.allCases, id: \.self) { slot($0) }
        }
        .font(.numeral(28)) //SF, as the keypad that types them and the code screen's figures
        .monospacedDigit() //Every figure is one width, so the unseen ones below can hold the typed ones' places
    }

    private func slot(_ part: BirthdayPart) -> some View {
        let typed = String(part.typed(in: digits))
        let holdsCaret = part.figures.contains(digits.count) //The next figure lands in this slot
        return ZStack {
            if typed.isEmpty {
                Text(part.placeholder)
                    .foregroundStyle(Color.textPlaceholder)
                    .overlay(alignment: .leading) {
                        if holdsCaret { EnterOTP.BlinkingCursor().offset(x: -Spacing.xxs) }
                    }
            } else {
                HStack(spacing: 0) {
                    Text(typed)
                    Text(String(repeating: "0", count: part.figures.count - typed.count)) //Unseen: the slot keeps its full width, so the figures do not re-centre as they fill it
                        .hidden()
                        .overlay(alignment: .leading) {
                            if holdsCaret { EnterOTP.BlinkingCursor().offset(x: Spacing.hairline) }
                        }
                }
            }
            Rectangle()
                .fill(Color.textPlaceholder)
                .frame(height: 1) //Geometry: the code screen's rule
                .offset(y: 24) //Geometry: and its drop under the figures
        }
        .frame(maxWidth: .infinity)
    }
}
