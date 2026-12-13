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
    private var dreamDate: String { preferences.dreamDate.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.md) {
                header
                if isEmpty {
                    addText("Add your ideal meetup")
                } else {
                    activitiesRow
                    wordsBlock
                }
            }
            .accessibilityElement(children: .ignore) //One summary for the card — before the link, so its combine keeps the button trait
            .accessibilityLabel("Meetup preferences")
            .accessibilityValue(summary)
            .editProfileShrinkPress(.meetupPreferences, wholeBox: true) //The whole box is the button and shrinks as one, as Interests does
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: Spacing.md + 2, leading: Spacing.lg,
                                      bottom: Spacing.lg, trailing: Spacing.lg)) //Interests' insets
        } header: {
            //An empty header: the small gap above this box alone, as Interests has
            Color.clear
                .frame(height: Spacing.xxs)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
        }
        //No spacing of its own, on purpose: Interests' zero above then sets the whole gap, the same one Interests has under Extra
    }
}

//The card is Interests' card — the same title, pencil and tags — with their own words in a soft block under the tags
extension IdealMeetupView {

    private var header: some View {
        HStack {
            Text("Meetup Preferences")
                .font(.body(.medium)) //The row titles' weight (ListItem), so the card heads itself as the Core and Extra rows do
                .foregroundStyle(Color.textPrimary)
            Spacer()
            Image(isEmpty ? "EditButton" : "EditGray")
                .offset(y: -1.5) //Vertically lines up better (Interests' nudge)
        }
    }

    private func addText(_ text: String) -> some View {
        Text(text)
            .font(.body(14))
            .foregroundStyle(Color.textAccent)
    }
}

//What: every pick as a soft tag, wrapping onto as many lines as they need — Interests' flow
extension IdealMeetupView {

    //The editor's grid order, not tap order, so the card reads like the grid it was picked from
    private static let activityOrder = MeetupPreferences.activityRows.flatMap { $0 }

    private var activities: [String] {
        let picked = preferences.preferredActivities
        return Self.activityOrder.filter { picked.contains($0) }
            + picked.filter { !Self.activityOrder.contains($0) } //An option the grid no longer offers keeps a place at the end
    }

    //Wraps rather than scrolls, so every pick is on show without a swipe. .scrollable because .vstack collapses to 10pt in a List row — nothing scrolls
    @ViewBuilder
    private var activitiesRow: some View {
        if activities.isEmpty {
            addText("Add your go-to dates")
        } else {
            FlowLayout(mode: .scrollable, items: activities, itemSpacing: Spacing.xs) { activity in
                activityTag(activity)
            }
            .padding(-Spacing.xs) //Geometry: negates FlowLayout's itemSpacing padding round every tag
            .padding(.horizontal, -3) //Geometry: Interests' optical pull — a capsule's round end reads as inset from the title's edge
        }
    }

    private func activityTag(_ activity: String) -> some View {
        EditProfileOptionCapsule(text: activity)
    }
}

//Their own words: the one filled shape on the card — the tags are picked from a list, this is what they wrote
extension IdealMeetupView {

    //A shallow well in the page's own tint. It wears the tags' padding and rides their optical pull, so its edge sits under
    //the tags' outlines and its first letter under their labels
    private var wordsBlock: some View {
        words
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.canvasSunken, in: .rect(cornerRadius: CornerRadius.sm))
            .padding(.horizontal, -3) //Geometry: the tags' optical pull, so block and tags share both edges
    }

    @ViewBuilder
    private var words: some View {
        if dreamDate.isEmpty {
            addText("Add it in your own words") //The empty block reads as the field waiting for it
        } else {
            Text(dreamDate)
                .font(.body(15, .mediumItalic)) //Figtree's medium italic: their voice
                .foregroundStyle(Color.textPrimary) //The fill sets it apart, so the type can be full strength
                .lineSpacing(Spacing.xxs) //Figtree already leads at 1.2em, so 4 more lands on the app's quote leading (~1.45)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

//State
extension IdealMeetupView {

    private var isEmpty: Bool {
        activities.isEmpty && dreamDate.isEmpty
    }

    //What VoiceOver reads for the card: the dates, then the words — or the invitation it shows when there are neither
    private var summary: String {
        guard !isEmpty else { return "Add your ideal meetup" }
        return [activities.formatted(.list(type: .and)), dreamDate]
            .filter { !$0.isEmpty }
            .joined(separator: ". ")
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
