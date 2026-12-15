//
//  DraftUserModel.swift
//  Scoop
//
//  Created by Art Ostin on 14/02/2026.
//
import Foundation
import FirebaseAuth

//Data stored in Defaults during the onboarding so no 'profile' created in backend until completed onboarding
struct DraftProfile: Codable {
    let id: String
    let email: String
    var university = ""
    var sex = ""
    var attractedTo = ""
    var year = ""
    var height = ""
    var degree = ""
    var isUndergrad = true
    var dateOfBirth: Date? //nil until the Birthday step is answered
    var hometown = ""
    var nationality: [String] = []
    var lookingFor = ""
    var lookingForText = "" //Drafts saved before this field existed still decode
    var imagePath: [String] = []
    var imagePathURL: [String] = []
    var prompt1 = PromptResponse(prompt: "", response: "")

    init(user: User) {
        let email = user.email ?? ""
        self.id = user.uid
        self.email = email
        self.university = University.with(email: email)?.id ?? "" //Read off the verified address, so every draft has it however it was made
    }
}
