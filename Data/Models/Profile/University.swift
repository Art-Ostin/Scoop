//
//  University.swift
//  Scoop
//
//  Created by Art Ostin on 13/12/2026.
//


struct University: Hashable {
    
    let id: String          // saved in Firestore — never change once shipped
    let name: String
    let domain: String      // without the "@"
    let emailPlaceholder: String
    let hasColleges: Bool

    static let cambridge = University(id: "cambridge", name: "Cambridge", domain: "cam.ac.uk", emailPlaceholder: "CRSid", hasColleges: true)

    static let all: [University] = [
        cambridge,
        University(id: "mcgill",    name: "McGill",    domain: "mail.mcgill.ca", emailPlaceholder: "firstname.lastname", hasColleges: false),
    ]
    
    //An id the list doesn't know reads as Cambridge
    static func with(id: String) -> University {
        all.first { $0.id == id } ?? cambridge
    }

    //The university an address belongs to, by the domain after its "@". Nil for a domain the list doesn't know
    static func with(email: String) -> University? {
        guard let domain = email.split(separator: "@").last?.lowercased() else { return nil }
        return all.first { $0.domain == domain }
    }
}
