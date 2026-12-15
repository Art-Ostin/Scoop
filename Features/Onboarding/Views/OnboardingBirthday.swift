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
    @State private var digits = "" //Day, month and year run together as typed: eight figures when complete
    private static let titleDrop = EnterEmailView.titleTop - 54 //Geometry: the code screen's title drop, less this screen's 54pt bar. That sheet's top edge is where this bar's is, so the two titles sit at one height

    var body: some View {
        VStack(spacing: Spacing.lg) { //The code screen's stack, gap for gap: title, subtitle, slots, then the line that answers them
            Spacer(minLength: 0)
                .frame(maxHeight: Self.titleDrop - Spacing.lg) //With the stack's own gap under it, the full drop
                .layoutPriority(1) //Takes all of it first: only a phone too short for this stack and Next together gives some up

            VStack(spacing: Spacing.xs) {
                SignUpTitle(text: "Birthday")
                Text("You \(Text("cannot").font(.body(13, .bold))) change this once you're signed up")
                    .font(.body(13, .italic))
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, Spacing.titleGap)

            BirthdaySlots(digits: digits)

            Text(note?.text ?? " ") //Laid out before it has anything to say, so the stack is one height throughout
                .font(.body(12, .medium))
                .foregroundStyle(note?.isError == true ? Color.dangerRed : Color.textSecondary)
                .contentTransition(.opacity)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.margin)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.lg) {
                NextButton(isValid: birthday != nil) {
                    if let birthday { vm.saveAndNextStep(kp: \.dateOfBirth, to: birthday) }
                }
                .padding(.horizontal, Spacing.margin)

                DigitKeyboard(text: $digits, maxLength: BirthdayPart.figureCount)
            }
        }
        .background(Color.appCanvas)
        .animation(.transition, value: note?.text)
        .onAppear { showSavedBirthday() }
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

    //The line under the slots once all eight figures are in: their age, or why the date is refused
    private var note: (text: String, isError: Bool)? {
        guard digits.count == BirthdayPart.figureCount else { return nil }
        guard let age else { return ("Not a valid date", true) }
        return age < Self.minimumAge ? ("You must be \(Self.minimumAge) or over", true) : ("\(age) years old", false)
    }

    //nil until the eight figures name a real day before today
    private var typedDate: Date? {
        guard digits.count == BirthdayPart.figureCount,
              let day = Int(BirthdayPart.day.typed(in: digits)),
              let month = Int(BirthdayPart.month.typed(in: digits)),
              let year = Int(BirthdayPart.year.typed(in: digits))
        else { return nil }
        let typed = DateComponents(calendar: Self.calendar, year: year, month: month, day: day)
        guard typed.isValidDate, let date = typed.date else { return nil } //Unchecked, a 31st of February rolls into March
        return date < Self.calendar.startOfDay(for: .now) ? date : nil
    }

    //Back on this step, the slots show the birthday already given
    private func showSavedBirthday() {
        guard let saved = vm.draftProfile?.dateOfBirth else { return }
        let parts = Self.calendar.dateComponents([.day, .month, .year], from: saved)
        digits = String(format: "%02d%02d%04d", parts.day ?? 0, parts.month ?? 0, parts.year ?? 0)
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
