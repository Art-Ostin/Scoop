//
//  PreferencesView.swift
//  Scoop
//
//  Created by Art Ostin on 19/01/2026.
//

import SwiftUI

struct PreferencesView: View {
    
    @Bindable var vm: EditProfileViewModel
    @State private var pressedRow: EditProfileRoute?
    private var preferences: [EditPreview] {
        let p = vm.draft
        let span = (p.preferredAges ?? .everyone).span //Unset reads as every age, as the editor opens on
        let ages = "\(span.lowerBound) – \(span.upperBound)"
        //Narrowed to their own study level, the row says so; where that is too long for its line, the ages stand alone
        let ownLevel = p.isUndergrad ? "Undergrads" : "Postgrads"
        let answers = p.isOpenToOtherStudyLevel ? [ages] : ["\(ages) · \(ownLevel) only", ages]
        return [
            EditPreview(title: "Attracted To", response: [p.attractedTo], route: .option(.attractedTo)),
            EditPreview(title: "Age Range", response: [answers[0]], route: .desiredAgeRange,
                        shorterAnswers: Array(answers.dropFirst()))
        ]
    }

    var body: some View {
        Section {
            ForEach(preferences) { info in
                ListItem(title: info.title, response: info.response, value: info.route, pressedRow: $pressedRow,
                         shorterAnswers: info.shorterAnswers, below: preferences.route(below: info),
                         highlightInset: Spacing.xxs)
            }
        } header: {
            HStack(alignment: .bottom) {
                //Bare, so it keeps the section header's own styling — only the note opposite it is styled
                Text("Preferences")
                Spacer()
                //These fields feed matching, they are not profile content: says so before the rows are read
                Text("Not visible on profile")
                    .font(.body(12))
                    .foregroundStyle(Color.textTertiary)
            }
        }
    }
}
