//
//  InfoView.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.

import SwiftUI

struct CoreInfo: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    private var items: [EditPreview] {
        let u = vm.draft
        return [
            EditPreview(title: "Name", response: [u.name], route: .textField(.name)),
            EditPreview(title: "Sex", response: [u.sex], route: .sex),
            EditPreview(title: "Year", response: [u.year], route: .option(.year)),
            EditPreview(title: "Height", response: [u.height], route: .height),
            EditPreview(title: "Nationality", response: [u.nationality.joined(separator: "  ")], route: .nationality)
        ]
    }

    var body: some View {
        Section("Core") {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, info in
                ListItem(title: info.title, response: info.response, value: info.route,
                         showsDivider: index < items.count - 1)
                    .padding(.top, index == 0 ? Spacing.xs : 0)
                    .padding(.bottom, index == items.count - 1 ? Spacing.xs : 0)
            }
        }
    }
}

struct ExtraInfo: View {
    //Injected
    @Bindable var vm: EditProfileViewModel
    
    private var items: [EditPreview] {
        let u = vm.draft

        //Movie, song, book with a middle dot between them, longest answer first: all three, then two and "+1", then one and "+2".
        //The row shows the first that fits its line, so a title is never cut short while a whole one would fit
        let media = [u.favouriteMovie, u.favouriteSong, u.favouriteBook].compactMap { $0 }
        let mediaAnswers = media.indices.reversed().map { last in
            media[...last].joined(separator: " · ") + (last < media.count - 1 ? " +\(media.count - 1 - last)" : "")
        }

        //The first two languages, then a count of the rest: "English, French +2"
        let extraLanguages = u.languages.count - 2
        let languages = u.languages.prefix(2).joined(separator: ", ") + (extraLanguages > 0 ? " +\(extraLanguages)" : "")

        return [
            EditPreview(title: "Seeking", subHeading: u.lookingForText, response: [GenericLookingFor.option(for: u.lookingFor)], route: .lookingFor), //As the editor words it
            EditPreview(title: "Degree", response: [u.degree], route: .textField(.degree)),
            EditPreview(title: "Hometown", response: [u.hometown], route: .textField(.hometown)),
            EditPreview(title: "Media", response: [mediaAnswers.first ?? ""], route: .myLifeAs,
                        shorterAnswers: Array(mediaAnswers.dropFirst())),
            EditPreview(title: "Languages", response: [languages], route: .languages),
            EditPreview(title: "Vices", response: [""], route: .lifestyle) //Last: the one row that answers in icons closes the box, under the rows of words
        ]
    }

    //The four answers as icons; nil until one is given, so the row still reads "Add"
    private var vices: VicesRow? {
        let u = vm.draft
        let answers = [u.drinking, u.smoking, u.marijuana, u.drugs].map(ViceStatus.init(rawValue:))
        guard answers.contains(where: { $0 != nil }) else { return nil }
        return VicesRow(drinking: answers[0], smoking: answers[1], marijuana: answers[2], drugs: answers[3])
    }

    var body: some View {
        Section("Extra") {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, info in
                ListItem(title: info.title, subHeading: info.subHeading, response: info.response, value: info.route,
                         shorterAnswers: info.shorterAnswers, showsDivider: index < items.count - 1,
                         vices: info.route == .lifestyle ? vices : nil)
                    .padding(.top, index == 0 ? Spacing.xs : 0)
                    .padding(.bottom, index == items.count - 1 ? Spacing.xs : 0)
            }
        }
        //No spacing of its own, on purpose: written out — even as the List's xl — it would hold half the gap below open against Interests' zero
    }
}

struct EditPreview: Identifiable {
    let title: String
    let subHeading: String?
    let response: [String]
    let route: EditProfileRoute
    let shorterAnswers: [String]

    var id: EditProfileRoute { route }

    init(title: String, subHeading: String? = nil, response: [String], route: EditProfileRoute,
         shorterAnswers: [String] = []) {
        self.title = title
        self.subHeading = subHeading
        self.response = response
        self.route = route
        self.shorterAnswers = shorterAnswers
    }
}
