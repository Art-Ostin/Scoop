//
//  IdealMeetupView.swift
//  Scoop
//
//  Created by Art Ostin on 20/09/2026.
//

import SwiftUI
import SwiftUIFlowLayout

struct IdealMeetupView: View {

    //Injected
    let vm: EditProfileViewModel

    private var preferences: MeetupPreferences { vm.draft.meetupPreferences }
    private var preferredDays: [String] { preferences.preferredDays }
    private var dreamDate: String { preferences.dreamDate.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            if isEmpty {
                invitation
            } else {
                box("Go-to dates", value: activitiesSummary, top: Spacing.lg) { activitiesRow }
                box("Best days", value: daysSummary, badge: activeWeekLabel) { dayStrip }
                box("Dream date", value: dreamDateSummary, bottom: Spacing.lg, route: .dreamDate) { dreamQuote } //Typed, so it opens straight onto the keyboard
            }
        } header: {
            NavigationLink(value: EditProfileRoute.meetupPreferences) {
                HStack {
                    Text("Meetup Preferences")
                        .padding(.leading, -Spacing.sm) //Geometry: negates the header's row inset so it lines up with the large title
                    Spacer()
                    
                    Image(isEmpty ? "EditButton" : "EditGray")
                }
                .accessibilityHidden(true) //The rows are already the VoiceOver buttons for this editor
            }
            .pressButton(.shrink, shadow: nil, tint: .accent) //The link is the button, so the press is its style: a shrinkPress inside the label takes the tap from it

        }
    }
}

//The rows: three answers, each box a row of its own so a press shrinks only the box under the finger — or one invitation when there are none
extension IdealMeetupView {

    private var invitation: some View {
        addText("Add your ideal meetup")
            .frame(maxWidth: .infinity, alignment: .leading) //Full width even as one short line, so VoiceOver's focus ring frames the row, not the sentence
            .accessibilityElement(children: .ignore) //Before the link, so its combine keeps the button trait
            .accessibilityLabel("Ideal meetup")
            .accessibilityValue("Add your ideal meetup")
            .editProfileShrinkPress(.meetupPreferences, wholeBox: true) //No box of its own yet, so the section's white box is what shrinks
            .listRowInsets(EdgeInsets(top: Spacing.lg, leading: Spacing.md, bottom: Spacing.lg, trailing: Spacing.md))
    }

    //The top and bottom insets share out the 24pt between two boxes, so a touch in the gap belongs to the nearer one
    private func box<Content: View>(_ title: String, value: String, badge: String? = nil, top: CGFloat = Spacing.sm, bottom: CGFloat = Spacing.sm,
                                    route: EditProfileRoute = .meetupPreferences, @ViewBuilder content: () -> Content) -> some View {
        answer(title, badge: badge, content: content)
            .meetupBorder(isEmpty: isEmpty)
            .accessibilityElement(children: .ignore) //One summary a box — before the link, so its combine keeps the button trait
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .editProfileShrinkPress(route)
            .listRowInsets(EdgeInsets(top: top, leading: Spacing.md, bottom: bottom, trailing: Spacing.md))
            .listRowSeparator(.hidden)
    }

    //A box's badge — Best days' active week — shares its title's line, so a box without one is laid out exactly as before
    private func answer<Content: View>(_ title: String, badge: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let badge {
                ViewThatFits(in: .horizontal) { //Type too large for one line stacks the badge under its title rather than squeezing either
                    HStack(alignment: .firstTextBaseline, spacing: 0) { //spacing 0: the Spacer carries the gap, so the badge holds the column's trailing edge, over Sun
                        titleText(title)
                        Spacer(minLength: Spacing.sm)
                        badgeText(badge)
                    }
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        titleText(title)
                        badgeText(badge)
                    }
                }
            } else {
                titleText(title)
            }
            content()
        }
    }

    private func titleText(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(Color.textTertiary)
            .font(.body(14))
    }

    //Smaller than the title and on its baseline, so the line is no taller for it: a badge coming or going never moves the box
    private func badgeText(_ badge: String) -> some View {
        Text(badge)
            .foregroundStyle(Color.successGreen) //A valid state: the days are current for the week it names
            .font(.body(12))
            .lineLimit(1)
    }

    private func addText(_ text: String) -> some View {
        Text(text)
            .font(.body(14))
            .foregroundStyle(Color.textAccent)
    }
}

//What: every pick as a soft tag — three spread across the column, more wrapping onto as many lines as they need
extension IdealMeetupView {

    //The editor's grid order (EditIdealMeetup.rows), not tap order, so the card reads like the grid it was picked from
    private static let activityOrder = [
        "Drinks", "Coffee", "Brunch", "Lunch", "Live Music", "Double Date", "Social Meet",
        "Dinner", "Rave", "A Walk", "Pastries", "A Movie", "Thrifting", "Park", "Ice Cream"
    ]

    private var activities: [String] {
        let picked = preferences.preferredActivities
        return Self.activityOrder.filter { picked.contains($0) }
            + picked.filter { !Self.activityOrder.contains($0) } //An option the grid no longer offers keeps a place at the end
    }

    @ViewBuilder
    private var activitiesRow: some View {
        if activities.isEmpty {
            addText("Add")
        } else if activities.count == 3 {
            ViewThatFits(in: .horizontal) { //A trio too long to spread falls back to the wrap rather than overrunning the card
                spreadTrio
                activitiesFlow
            }
        } else {
            activitiesFlow
        }
    }

    private var spreadTrio: some View {
        HStack(spacing: 36) { //spacing 0: the Spacers carry the gap, so the first and last tags hold the column's edges
            ForEach(activities, id: \.self) { activity in
                activityTag(activity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    //Wraps rather than scrolls, so every pick is on show without a swipe. .scrollable because .vstack collapses to 10pt in a List row — nothing scrolls
    private var activitiesFlow: some View {
        FlowLayout(mode: .scrollable, items: activities, itemSpacing: Spacing.xs) { activity in
            activityTag(activity)
        }
        .padding(-Spacing.xs) //Geometry: negates FlowLayout's itemSpacing padding round every tag, so the block sits flush on the column with the tags 16pt apart
    }

    private func activityTag(_ activity: String) -> some View {
        EditProfileOptionCapsule(text: activity)
    }
}

//When: the week, with the chosen days as the editor's black dots
extension IdealMeetupView {

    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    @ViewBuilder
    private var dayStrip: some View {
        if preferredDays.isEmpty {
            addText("Add")
        } else {
            HStack(spacing: 0) { //spacing 0: the Spacers carry the gap, so Mon and Sun hold the column's edges (the editor's recipe)
                ForEach(Self.weekdays, id: \.self) { day in
                    dayDot(day)
                    if day != Self.weekdays.last {
                        Spacer(minLength: Spacing.xxs)
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large) //The dots are fixed, so larger letters would spill out of them
        }
    }

    private func dayDot(_ day: String) -> some View {
        let isChosen = preferredDays.contains(day)
        return Text(day)
            .font(.body(13, isChosen ? .bold : .medium))
            .foregroundStyle(isChosen ? Color.textPrimary : Color.textPlaceholder)
            .frame(width: 32, height: 32) //Geometry: the dot — the widest day, "Wed", keeps ~5pt of air a side
            .circleStroke(lineWidth: isChosen ? 0.5 : 0, color: isChosen ? Color.border : Color.white)
//            .padding(.top, 2)
    }
}

//Dream date: their own words, on the app's quote bar
extension IdealMeetupView {

    @ViewBuilder
    private var dreamQuote: some View {
        if dreamDate.isEmpty {
            addText("Add")
        } else {
            HStack(spacing: Spacing.sm) {
//                Capsule()
//                    .fill(Color.borderStrong)
//                    .frame(width: 3) //Geometry: Invite History's note bar

                Text(dreamDate)
                    .font(.body(16, .italic))
                    .foregroundStyle(Color.textPrimary)
                    .lineSpacing(6) //The app's quote leading, = Invite History's note
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true) //Only the text sets the height; the bar just fills it
//            .padding(.top, 4) //Bit more padding than the others
        }
    }
}

//State
extension IdealMeetupView {

    private var isEmpty: Bool {
        activities.isEmpty && preferredDays.isEmpty && dreamDate.isEmpty
    }

    //Best days' active week, "Jul 10 – 17": on from the day the days change, gone by itself once that week is over
    private var activeWeekLabel: String? {
        preferences.activeWeek().map { FormatEvent.dayRange($0) }
    }

    //What VoiceOver reads for each box: its answer, with full day names, or the "Add" the box shows
    private var activitiesSummary: String {
        activities.isEmpty ? "Add" : activities.formatted(.list(type: .and))
    }

    private var daysSummary: String {
        let dayNames = Calendar.current.weekdaySymbols //Sunday first, whatever the locale's first weekday
        let days = Self.weekdays.indices
            .filter { preferredDays.contains(Self.weekdays[$0]) }
            .map { dayNames[($0 + 1) % 7] }
        guard !days.isEmpty else { return "Add" }
        let summary = days.formatted(.list(type: .and))
        return activeWeekLabel.map { "\(summary), updated for \($0)" } ?? summary
    }

    private var dreamDateSummary: String {
        dreamDate.isEmpty ? "Add" : dreamDate
    }
}


extension View {
     func meetupBorder(isEmpty: Bool) -> some View {
        self
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
            .overlay(RoundedRectangle(cornerRadius: CornerRadius.sm)
                .stroke(isEmpty ? .accent : Color.border, lineWidth: 0.5))
    }
}

struct EditProfileOptionCapsule: View {
    
    let text: String
    
    var body: some View {
            Text(text)
                .font(.body(13, .regular))
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, Spacing.xs)
                .capsuleStroke(lineWidth: 0.5, color: Color.borderLight)
    }
}
