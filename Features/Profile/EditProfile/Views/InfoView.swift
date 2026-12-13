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

        //Movie, song, book with a middle dot between them. Dots and dashes hold to the word before, so a wrapped line never starts with one
        let favouriteMedia = [u.favouriteMovie, u.favouriteSong, u.favouriteBook].compactMap { $0 }
            .joined(separator: "\u{00A0}· ")
            .replacingOccurrences(of: " - ", with: "\u{00A0}- ")

        //The first two languages, then a count of the rest: "English, French +2"
        let extraLanguages = u.languages.count - 2
        let languages = u.languages.prefix(2).joined(separator: ", ") + (extraLanguages > 0 ? " +\(extraLanguages)" : "")

        return [
            EditPreview(title: "Seeking", subHeading: u.lookingForText, response: [u.lookingFor], route: .lookingFor),
            EditPreview(title: "Degree", response: [u.degree], route: .textField(.degree)),
            EditPreview(title: "Hometown", response: [u.hometown], route: .textField(.hometown)),
            EditPreview(title: "Vices", response: [""], route: .lifestyle),
            EditPreview(title: "Media", response: [favouriteMedia], route: .myLifeAs, wraps: true),
            EditPreview(title: "Languages", response: [languages], route: .languages)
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
                         wraps: info.wraps, showsDivider: index < items.count - 1,
                         vices: info.route == .lifestyle ? vices : nil)
                    .padding(.top, index == 0 ? Spacing.xs : 0)
                    .padding(.bottom, index == items.count - 1 ? Spacing.xs : 0)
            }
        }
        .listSectionSpacing(Spacing.xl) //The List's own value, written out: holds Extra's half of the gap still while Interests below sets a tighter one
    }
}

struct EditPreview: Identifiable {
    let title: String
    let subHeading: String?
    let response: [String]
    let route: EditProfileRoute
    let wraps: Bool

    var id: EditProfileRoute { route }

    init(title: String, subHeading: String? = nil, response: [String], route: EditProfileRoute, wraps: Bool = false) {
        self.title = title
        self.subHeading = subHeading
        self.response = response
        self.route = route
        self.wraps = wraps
    }
}
