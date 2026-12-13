//
//  AvailabilityTime.swift
//  Scoop
//
//  Created by Art Ostin on 13/12/2026.
//

import SwiftUI

struct AvailabilityTime: View {

    //Injected
    @Binding var marks: [Date: DayAvailability]

    //Today and the 13 days after it: two rows of seven, none greyed
    private var days: [Date] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: startOfToday) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                Text("Your availability")
                    .font(.body(16)) //Meetup Preferences' box labels ("Go-to dates"), a step up: one size over the days it heads
                    .foregroundStyle(Color.textTertiary)
                Spacer(minLength: 0)
                keyItem(.preferred)
                keyItem(.notFree)
            }

            VStack(spacing: Spacing.xxs) {
                weekRow(days.prefix(7)) { dayName($0) }
                weekRow(days.prefix(7)) { dayCell($0) } //Cells carry the row pitch (see DayCell)
                weekRow(days.suffix(7)) { dayCell($0) }
            }
        }
    }
}

//The day names and the days
extension AvailabilityTime {

    //Seven fixed tracks with the slack shared between them, so a row meets both margins at any width
    private func weekRow<Cell: View>(_ week: ArraySlice<Date>, @ViewBuilder cell: @escaping (Date) -> Cell) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(week), id: \.self) { day in
                cell(day)
                    .frame(width: DayCell.track)
                if day != week.last { Spacer(minLength: 0) }
            }
        }
    }

    //Two letters, as in the popup: the row starts on today, so one letter would be ambiguous
    private func dayName(_ day: Date) -> some View {
        Text(day.formatted(.dateTime.weekday(.short)))
            .font(.body(12, .medium))
            .foregroundStyle(Color.textTertiary)
            .fixedSize()
    }

    //The popup's own cell: its black dot is "preferred", its greyed numeral plus a slash is "not free"
    private func dayCell(_ day: Date) -> some View {
        let mark = marks[day] ?? .open
        return DayCell(day: day, isSelected: mark == .preferred, isAvailable: mark != .notFree, matchesRowAnswers: true) {
            marks[day] = mark.next
            return false //Never a refusal: every tap is taken, so the cell clicks and never shakes
        }
        .overlay { DaySlash(isDrawn: mark == .notFree) }
        .animation(.toggle, value: mark)
    }
}

//The key: one sample day for each mark (an unmarked day needs no explaining)
extension AvailabilityTime {

    private func keyItem(_ mark: DayAvailability) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.labelGap) { //One baseline for the sample, its label and the title
            Text("8") //No diagonal strokes for the slash to hide in
                .font(.body(11)) //The days' own face, in miniature
                .foregroundStyle(mark == .preferred ? .white : mark == .notFree ? Color.textPlaceholder : Color.textPrimary)
                .frame(width: 20, height: 20)
                .background { if mark == .preferred { Circle().fill(Color.blackFill).offset(y: -0.5) } } //Geometry: the same optical lift as DayCell's dot
                .overlay { DaySlash(isDrawn: mark == .notFree, size: 14, lineWidth: 1) }
            Text(mark.label)
                .font(.body(12, .medium))
                .foregroundStyle(Color.textTertiary) //No darker than the heading and the days it explains
        }
        .fixedSize()
    }
}

//The line through a day you can't do: drawn corner to corner, bottom-leading up to top-trailing
private struct DaySlash: View {
    let isDrawn: Bool
    var size: CGFloat = 22 //Its diagonal is the 31pt selection dot's width, so both marks fill one footprint
    var lineWidth: CGFloat = 1.5

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: size))
            path.addLine(to: CGPoint(x: size, y: 0))
        }
        .trim(from: 0, to: isDrawn ? 1 : 0)
        .stroke(Color.textPlaceholder, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .frame(width: size, height: size)
        .opacity(isDrawn ? 1 : 0)
        .allowsHitTesting(false)
    }
}

//The Availability box for a screen that is not a List (Meet): the same white box, drawn by hand, with "Saved" under its trailing corner
struct AvailabilityCard: View {

    //Injected
    @Binding var marks: [Date: DayAvailability]

    //Local view state
    @State private var showSaved = false

    var body: some View {
        AvailabilityTime(marks: $marks)
            .padding(.top, Spacing.md + 2) //Edit Profile's box, inset for inset
            .padding(.horizontal, Spacing.lg)
            .padding(.bottom, Spacing.sm)
            .background { RoundedRectangle(cornerRadius: CornerRadius.xl).fill(Color.white).shadow(.card) } //The shadow on the box alone, never on the days inside it
            .savedFeedback(isPresented: $showSaved, tracking: marks)
            .overlay(alignment: .bottom) {
                Color.clear
                    .frame(height: 0) //The box's bottom edge: "Saved" hangs from it, under the box and holding no room in it
                    .overlay(alignment: .topTrailing) {
                        if showSaved {
                            SavedIcon(topPadding: Spacing.xs, horizontalPadding: Spacing.lg, isSettings: true)
                                .transition(.blurReplace)
                        }
                    }
            }
            .padding(.horizontal, Spacing.gutter)
    }
}

//Edit Profile's Availability box: a box of its own tucked under Meetup Preferences, as Interests is under Extra.
//Its days are marked in place, so unlike Interests the box is not a button and pushes no editor
struct AvailabilitySection: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    //Local view state
    @State private var showSaved = false

    var body: some View {
        Section {
            AvailabilityTime(marks: $vm.availability)
                .savedFeedback(isPresented: $showSaved, tracking: vm.availability)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: Spacing.md + 2, leading: Spacing.lg,
                                          bottom: Spacing.sm, trailing: Spacing.lg)) //Interests' insets; less below, where the last row's cells carry air of their own
        } header: {
            //An empty header: the small gap above this box alone, as Interests has
            Color.clear
                .frame(height: Spacing.xxs)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
        } footer: {
            //The footer gives the gap below back what the negative spacing takes from it, so Core sits a full section away —
            //and is where "Saved" shows after each change, just under the box's trailing corner, so the box holds no line for it
            Color.clear
                .frame(height: 52) //Geometry: measured on iOS 26 — the height at which Core sits exactly as far below this box as below any other section
                .overlay(alignment: .topTrailing) {
                    if showSaved {
                        SavedIcon(topPadding: Spacing.xs, horizontalPadding: Spacing.lg, isSettings: true)
                            .transition(.blurReplace)
                    }
                }
                .listRowInsets(EdgeInsets())
        }
        .listSectionSpacing(-Spacing.md) //Tucked under Meetup Preferences, 8pt closer than Interests is to Extra: a section spends half its spacing on each side, so -16 takes 26 off the List's xl above — and below, which the footer restores
    }
}

#Preview {
    @Previewable @State var marks: [Date: DayAvailability] = [:]
    AvailabilityTime(marks: $marks)
        .padding(.horizontal, Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appCanvas)
}
