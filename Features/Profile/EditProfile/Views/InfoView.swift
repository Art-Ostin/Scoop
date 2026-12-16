//
//  InfoView.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.

import SwiftUI

//Add field if its university has a college.

struct CoreInfo: View {

    //Injected
    @Bindable var vm: EditProfileViewModel

    //Local view state
    @State private var pressedRow: EditProfileRoute?

    private var items: [EditPreview] {
        let u = vm.draft
        //"24 · Postgrad", "21 · 2nd Year": the age is fixed and the rest is the editor's, which notes the age under its title
        let ageAndYear = [String(u.age), u.year].filter { !$0.isEmpty }.joined(separator: " · ")
        var items = [
            EditPreview(title: "Name", response: [u.name], route: .textField(.name)),
            EditPreview(title: "Sex", response: [u.sex], route: .sex),
            EditPreview(title: "Age", response: [ageAndYear], route: .studyLevel),
            EditPreview(title: "Height", response: [u.height], route: .height),
            EditPreview(title: "Nationality", response: [u.nationality.joined(separator: "  ")], route: .nationality)
        ]
        if University.with(id: u.university).hasColleges {
            items.insert(EditPreview(title: "College", response: [u.college], route: .textField(.college)), at: 1) //Under Name
        }
        return items
    }

    var body: some View {
        Section("Core") {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, info in
                ListItem(title: info.title, response: info.response, value: info.route, pressedRow: $pressedRow,
                         below: items.route(below: info))
                    .keyboardPushRow(text: info.route.typedText(in: vm.draft), kind: info.route.keyboardKind)
                    .padding(.top, index == 0 ? Spacing.xs : 0)
                    .padding(.bottom, index == items.count - 1 ? Spacing.xs : 0)
            }
        }
    }
}

struct ExtraInfo: View {
    //Injected
    @Bindable var vm: EditProfileViewModel

    //Local view state
    @State private var pressedRow: EditProfileRoute?

    private var items: [EditPreview] {
        let u = vm.draft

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
                ListItem(title: info.title, subHeading: info.subHeading, response: info.response, value: info.route, pressedRow: $pressedRow,
                         shorterAnswers: info.shorterAnswers, below: items.route(below: info),
                         vices: info.route == .lifestyle ? vices : nil)
                    .keyboardPushRow(text: info.route.typedText(in: vm.draft), kind: info.route.keyboardKind)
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

extension [EditPreview] {
    //The row under this one; nil for the last
    func route(below item: EditPreview) -> EditProfileRoute? {
        drop { $0.id != item.id }.dropFirst().first?.route
    }
}
