//
//  UserModel.swift
//  Scoop
//
//  Created by Art Ostin on 26/07/2025.
//

import Foundation
import FirebaseFirestore


struct UserProfile: Codable, Identifiable, Equatable, Hashable {

    //1. Identifiable Information
    let id: String
    let email: String
    
    //2. CoreInfo
    var name: String
    var sex: String
    var year: String
    var height: String
    var nationality: [String]
    var lookingFor: String
    var lookingForText: String
    var university: String //University.id
    var college = "" //Only asked where University.hasColleges
    var degree: String
    var isUndergrad: Bool
    var dateOfBirth: Date
    var meetupPreferences: MeetupPreferences = MeetupPreferences(preferredActivities: [], preferredDays: [], dreamDate: "")
    
    //3. Extra Info
    var hometown: String
    var interests: [String] = [] //Optional: sign-up never asks, Edit Profile adds them
    var languages: [String] = []
    var prompt1: PromptResponse
    var prompt2 = PromptResponse(prompt: "", response: "") //Optional, as prompt3 is: unanswered until its response is written
    var prompt3 = PromptResponse(prompt: "The dream date", response: "")

    //4. Vices & Media
    var drinking = "" //The four vices are optional: empty until answered in Edit Profile
    var smoking = ""
    var marijuana = ""
    var drugs = ""
    var favouriteMovie: String?
    var favouriteSong: String?
    var favouriteBook: String?
    
    //5. Image Data
    var imagePath: [String]
    var imagePathURL: [String]
    
    //6. Dating Preferences
    var attractedTo: String
    var preferredAges: AgeRange? //Nil until narrowed in Edit Profile, and on profiles saved before it existed: reads as every age
    var openToOtherStudyLevel: Bool? //The level they are not, never named, so the answer outlives a change of their own. Nil, as on older profiles, reads as open

    //7. Blocked & Frozen Data
    var frozenUntil: Date? = nil
    var cancelCount: Int = 0
    var blockedContext: BlockedContext? = nil
    var isBlocked: Bool = false

    //8. Profile MetaData
    var rating = 1000
    @ServerTimestamp var createdAt: Date?
    
    init(draft: DraftProfile) {
        self.id = draft.id
        self.email = draft.email
        self.name = draft.email.split(separator: ".").first.map(String.init)?.capitalized ?? ""
        self.sex = draft.sex
        self.attractedTo = draft.attractedTo
        self.year = draft.year
        self.height = draft.height
        self.nationality = draft.nationality
        self.lookingFor = draft.lookingFor
        self.lookingForText = draft.lookingForText
        self.university = draft.university
        self.degree = draft.degree
        self.isUndergrad = draft.isUndergrad
        self.dateOfBirth = draft.dateOfBirth ?? .now //Onboarding's first step sets it: the fallback is for a draft begun before that step existed

        self.hometown = draft.hometown
        self.imagePath = draft.imagePath
        self.imagePathURL = draft.imagePathURL

        self.prompt1 = draft.prompt1
    }
}

//Firestore field names (used for update/query keys to avoid typos).
extension UserProfile {
    enum Field: String {
        case name, sex, attractedTo, year, height, interests, university, college, degree, isUndergrad, dateOfBirth,
             meetupPreferences, hometown,
             nationality, lookingFor, lookingForText, imagePath, imagePathURL, drinking, smoking,
             marijuana, drugs, prompt1, prompt2, prompt3, languages,
             favouriteMovie, favouriteSong, favouriteBook,
             preferredAges, openToOtherStudyLevel, cancelCount, frozenUntil, blockedContext, isBlocked, rating, createdAt
    }
}

//The ages someone wants to meet, both ends included. Saved as a map: {min, max}
struct AgeRange: Codable, Hashable {
    var min: Int
    var max: Int

    static let limits = 18...28 //The youngest and oldest age a preference can reach
    static let everyone = AgeRange(limits)

    init(_ span: ClosedRange<Int>) {
        min = span.lowerBound
        max = span.upperBound
    }

    //Inside the limits and the right way round, whatever was stored
    var span: ClosedRange<Int> {
        let low = min.clamped(to: Self.limits)
        return low...Swift.max(low, max.clamped(to: Self.limits))
    }
}

//Derived, never saved
extension UserProfile {
    var age: Int {
        Calendar.current.dateComponents([.year], from: dateOfBirth, to: .now).year ?? 0
    }

    //Nobody is narrowed to their own study level until they ask to be
    var isOpenToOtherStudyLevel: Bool { openToOtherStudyLevel ?? true }
}

//Functions to get equatable and hashable protocol
extension UserProfile {
    static func == (lhs: UserProfile, rhs: UserProfile) -> Bool {
        lhs.id == rhs.id
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
