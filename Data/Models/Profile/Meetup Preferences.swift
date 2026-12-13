//
//  Meetup Preferences.swift
//  Scoop
//
//  Created by Art Ostin on 28/09/2026.
//

import Foundation

struct MeetupPreferences: Codable, Hashable {
    let preferredActivities: [String]
    let preferredDays: [String]
    let dreamDate: String
    var daysUpdatedAt: Date? = nil //When the days last changed. Nil until they first do, and on profiles saved before the stamp existed
}

//What a day in the Availability grid says about you: nothing yet, a day you'd like, or a day you can't do
enum DayAvailability {
    case open, preferred, notFree

    //One tap moves a day on: open → preferred → not free → open
    var next: DayAvailability {
        switch self {
        case .open: .preferred
        case .preferred: .notFree
        case .notFree: .open
        }
    }

    var label: String {
        switch self {
        case .open: "Open"
        case .preferred: "Preferred"
        case .notFree: "Not free"
        }
    }
}

//The kinds of meetup on offer, in the rows the editor's grid shows them. One list: the Edit Profile card orders a person's picks by it too
extension MeetupPreferences {

    static let activityRows: [[String]] = [
        ["Drinks", "Coffee", "Brunch", "Lunch"],
        ["Live Music", "Double Date", "Social Meet"],
        ["Dinner", "Rave", "A Walk", "Pastries"],
        ["A Movie", "Thrifting", "Park", "Ice Cream"],
        ["Study Date", "Pub Quiz", "Museum"]
    ]
}

//The days' active week: the day they changed through the same weekday a week on ("Jul 10 – 17"), then nothing until they change again
extension MeetupPreferences {

    static let activeWeekLength = 7 //Days from the change to the last day its week still shows

    //Nil once that last day is over, so the week drops off by itself on every phone that reads the profile: no write clears it
    func activeWeek(asOf now: Date = .now, calendar: Calendar = .current) -> Range<Date>? {
        guard !preferredDays.isEmpty, let daysUpdatedAt else { return nil }
        let firstDay = calendar.startOfDay(for: daysUpdatedAt)
        guard let lastDay = calendar.date(byAdding: .day, value: Self.activeWeekLength, to: firstDay),
              let expiry = calendar.date(byAdding: .day, value: 1, to: lastDay),
              now < expiry else { return nil }
        return firstDay..<lastDay
    }
}
