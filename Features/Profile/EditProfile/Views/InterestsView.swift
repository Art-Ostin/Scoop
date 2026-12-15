//
//  InterestsView.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.
//
//

import SwiftUI
import SwiftUIFlowLayout


struct InterestsView: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    private var interests: [String] { vm.draft.interests }

    //Two interests to a row: every other index starts one and takes the next along if it's there
    private var rowStarts: [Int] { Array(stride(from: 0, to: interests.count, by: 2)) }

    //Half the gap between two interest rows — they sit tighter than a ListItem, with no divider to hold them apart
    private let rowInset = Spacing.md


    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.md) {
                header
                if interests.isEmpty {
                    //Optional, so the box can be empty: the invitation Meetup Preferences shows when it is
                    Text("Add your interests")
                        .font(.body(14))
                        .foregroundStyle(Color.textAccent)
                } else {
                    FlowLayout(mode: .scrollable, items: interests, itemSpacing: Spacing.xs) { activity in
                        activityTag(activity)
                    }
                    .padding(-Spacing.xs) //Geometry: negates FlowLayout's itemSpacing padding round every tag
                    .padding(.horizontal, -3) //Optical illusion makes it more aligned even though more out as circle
                }
            }
            .editProfileShrinkPress(.interests, wholeBox: true) //The whole box is the button and shrinks as one; the link is hidden, so no chevron
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: Spacing.md + 2, leading: Spacing.lg,
                                      bottom: Spacing.lg, trailing: Spacing.lg))
        } header: {
            //An empty header: the extra gap above Interests alone — section spacing would split half above, half below
            Color.clear
                .frame(height: Spacing.xxs)
                .listRowInsets(EdgeInsets())
                .accessibilityHidden(true)
        }
        .listSectionSpacing(0) //The tight gap on both sides: Extra above and Meetup Preferences below write no spacing of their own, so this zero sets each gap whole and the two match. A neighbour that writes one takes half the difference back
    }
}

extension InterestsView {
    
    private func activityTag(_ activity: String) -> some View {
        EditProfileOptionCapsule(text: activity)
    }
    
    private var header: some View {
        HStack {
            Text("Interests")
                .font(.body(.medium)) //The row titles' weight (ListItem)
                .foregroundStyle(Color.textPrimary)
            Spacer()
            Image(interests.isEmpty ? "EditButton" : "EditGray") //The accent pencil while there is nothing to edit yet, as on Meetup Preferences
                .accessibilityHidden(true)
                .offset(y: -1.5) //Vertically lines up better
            
        }
    }
}

private struct InterestsRow: View {

    let left: String
    //Only the last row can come up short, when the interests count is odd
    let right: String?
    var topInset: CGFloat? = nil
    var bottomInset: CGFloat? = nil

    var body: some View {
        HStack {
            Text(left)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(right ?? "")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.body(15))
        .foregroundStyle(Color.textSecondary)
        .editorLink(.interests)
        .editProfileRow(top: topInset, bottom: bottomInset)
    }
}

/*
 
 private var titleRow: some View {
     NavigationLink(value: EditProfileRoute.interests) {
         Text("Interests")
             .font(.body(.bold))
             .foregroundStyle(Color.textPrimary)
             .offset(y: 0.5) //Geometry: holds the heading still while the row lifts the chevron
     }
         .offset(y: -0.5) //Geometry: the system chevron sits low against the heading's cap height
         .listRowSeparator(.hidden)
         .listRowInsets(EdgeInsets(top: Spacing.md + 2, leading: Spacing.lg,
                                   bottom: 0, trailing: Spacing.lg))
 }

 
 
 */
