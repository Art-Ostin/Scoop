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
