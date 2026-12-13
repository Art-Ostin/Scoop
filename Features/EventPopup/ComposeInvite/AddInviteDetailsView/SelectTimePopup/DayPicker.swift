//
//  DayPicker.swift
//  Scoop
//
//  Created by Art Ostin on 22/07/2026.
//

import SwiftUI

struct DayPicker: View {
    //Injected
    @Binding var proposedTimes: ProposedTimes
    @Binding var dayWarning: DayWarning?
    
    //Injected for the updateTime
    let selectedHour: Int
    let selectedMinute: Int

    //Local Parameters
    let columns = Array(repeating: GridItem(.fixed(DayCell.track), spacing: DayCell.columnGap), count: 7)
    let dayCount = ProposedTimes.horizonDays
    
    var body: some View {
        VStack(spacing: Spacing.xxs) {
            LazyVGrid(columns: columns, spacing: 0) {
                dayOfWeekText
            }
            
            LazyVGrid(columns: columns, spacing: 0) { //Cells carry the row pitch (see DayCell)
                daysOfMonthText
            }
        }
    }
}

extension DayPicker {
    
    var daysOfMonthText: some View {
        ForEach(gridDays.indices, id: \.self) { idx in
            let day = gridDays[idx]
            let isAvailable = idx < dayCount
            DayCell(day: day, isSelected: proposedTimes.contains(day: day), isAvailable: isAvailable) {
                isAvailable ? selectDay(day: day) : refuseDay()
            }
        }
    }
    
    var dayOfWeekText: some View {
        ForEach(0..<7) { idx in
            Text(availableDays[idx].formatted(.dateTime.weekday(.short))) //Two letters ("Mo", "Tu"): the row starts on today, so one letter would be ambiguous
                .font(.body(12, .medium))
                .foregroundStyle(Color.textTertiary)
                .fixedSize() //Natural width, centred on its 28pt track; only guards against truncation
        }
    }
}

//Functions
extension DayPicker {

    var availableDays: [Date] { days(dayCount) }

    //The selectable days, then the greyed ones that fill out the last row of seven
    var gridDays: [Date] { days(dayCount + (7 - dayCount % 7) % 7) }

    func days(_ count: Int) -> [Date] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        return (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: startOfToday)
        }
    }
    
    //Past the horizon: nothing is picked, the cell shakes and the title says why
    func refuseDay() -> Bool {
        dayWarning = .dayUnavailable
        return true
    }

    func selectDay(day: Date) -> Bool {
        let hitMax = proposedTimes.updateDate(day: day, hour: selectedHour, minute: selectedMinute)
        if hitMax { dayWarning = .maxReached }
        return hitMax
    }
}

struct DayCell: View {
    @State private var shake = false
    @State private var selectionTick = 0   // bumps once per accepted tap → one selection click each
    
    let day: Date
    let isSelected: Bool
    var isAvailable = true //Off for the greyed days past the horizon
    var matchesRowAnswers = false //Edit Profile's grid: the face and grey of that list's answers ("Name", "Sex"), a step larger, in place of the popup's numerals
    
    let onTap: () -> Bool

    //Geometry: 7 × 28 tracks + 6 × 17 gaps = 298 — the width the day grid needs. SelectTimeView.columnInset centres it
    //in the platter, so the outer 31pt dots overhang the column line by 1.5pt each side and the title and tick sit on the line.
    static let track: CGFloat = 28
    static let columnGap: CGFloat = 17
    static let gridWidth: CGFloat = 7 * track + 6 * columnGap
    private static let dotFrame: CGFloat = 36 //Geometry: the 31pt dot plus a 2.5pt ring the grow-in scales within
    private static let dotInset: CGFloat = 2.5 //Geometry: a 31pt dot — a hair over the measured 30pt system one, taken out of the ring so the frame holds
    //The cell is the full pitch (45 × 44) so a tap anywhere between two days still lands — cells tile
    //exactly, no dead gaps, no overlap. The grid's own row spacing is 0: the cell carries the row pitch.
    //Geometry: the row pitch — the 36pt dot frame plus 8pt of air, so the two rows of days breathe.
    private static let cellSize = CGSize(width: track + columnGap, height: dotFrame + 8)
    
    var isToday: Bool {
        Calendar.current.isDateInToday(day)
    }
    var body: some View {
        Button {
            if onTap() { shake.toggle() } else { selectionTick += 1 } //Returns bool: true = refused (max reached, or a greyed day) → shake, not a click
        } label: {
            Text(day, format: .dateTime.day())
                .font(matchesRowAnswers ? .body(17) : .numeral(19, isSelected ? .semibold : .regular)) //SF, as the wheel below is — the family matches, not the point size
                .foregroundStyle(isSelected ? .white : !isAvailable ? Color.textPlaceholder : isToday ? Color.textAccent
                                 : matchesRowAnswers ? Color.textTertiary : Color.textPrimary)
                .frame(width: Self.dotFrame, height: Self.dotFrame, alignment: .center)
                .background {
                    Circle()
                        .fill(Color.blackFill)
                        .padding(Self.dotInset)
                        .offset(y: -0.5) //Geometry: optical — digits carry their weight at the top, so the dot rides up to meet them (the numeral stays on its row)
                        .modifier(SelectionDotAppearance(progress: isSelected ? 1 : 0)) // always mounted; grows/fades in place
                }
                .animation(.selectionDot, value: isSelected)
                .frame(width: Self.cellSize.width, height: Self.cellSize.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoPressStyle())                       // the dot is the touch response; a press dim would ride on top of it
        .showShakeAnimation(bool: shake)
        .sensoryFeedback(.selection, trigger: selectionTick)   // the system day strip's light tick
        .sensoryFeedback(.warning, trigger: shake)             // …and the refusal at the day cap
    }
}

private struct NoPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct SelectionDotAppearance: ViewModifier, Animatable {
    var progress: Double                       // 0 = deselected, 1 = selected
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content
            .scaleEffect(0.30 + 0.70 * progress)
            .opacity(progress + 0.16 * progress * (1 - progress))
    }
}
