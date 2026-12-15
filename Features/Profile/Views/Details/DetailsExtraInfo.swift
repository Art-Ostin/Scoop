//
//  DetailsExtraInfo.swift
//  Scoop
//
//  Created by Art Ostin on 20/01/2026.
//

import SwiftUI

struct DetailsExtraInfo: View {
    
    let p: UserProfile
    
    enum infoType: CaseIterable { case alcohol, smoking, weed, drugs, movie, song, book, languages, gender}
        
    var vicesOnTwoLines: Bool {
        (p.favouriteSong == nil) && (p.favouriteMovie == nil) && (p.favouriteBook == nil)
    }
    
    var genderAndLanguagesCount: Int {
        p.sex.count + p.languages.joined().count
    }

    //The vices with an answer, in their fixed order. Each is optional, so any of the four can be missing — or all of them
    private var vices: [(image: String, answer: String)] {
        [("AlcoholIcon", p.drinking), ("CigaretteIcon", p.smoking), ("WeedIcon", p.marijuana), ("DrugsIcon", p.drugs)]
            .filter { !$0.1.isEmpty }
    }

    var body: some View {

        VStack(alignment: .leading, spacing: Spacing.md) {
            if !vices.isEmpty {
                if vicesOnTwoLines {
                    twoLineVices
                } else {
                    oneLineVice
                }
                Divider().foregroundStyle(Color.border)
            }

            if let favouriteSong = p.favouriteSong {
                    InfoItem(image: "MusicIcon", info: favouriteSong)
                    Divider().foregroundStyle(Color.border)
            }
            
            if let favouriteBook = p.favouriteBook {
                InfoItem(image: "BookIcon", info: favouriteBook)
                Divider().foregroundStyle(Color.border)
            }
            
            if let favouriteMovie = p.favouriteMovie {
                InfoItem(image: "MovieIcon", info: favouriteMovie)
                Divider().foregroundStyle(Color.border)
            }
            
            if genderAndLanguagesCount <= 26 {
                genderAndLanguages
            } else {
                genderaAndLanguagesScroll
            }
        }
    }
}

extension DetailsExtraInfo {
    
    //Two to a line, a divider between the lines: one line when only one or two are answered
    @ViewBuilder
    private var twoLineVices: some View {
        let lineStarts = Array(stride(from: 0, to: vices.count, by: 2))
        ForEach(lineStarts, id: \.self) { start in
            if start > 0 { Divider().foregroundStyle(Color.border) }
            HStack {
                InfoItem(image: vices[start].image, info: vices[start].answer)
                if start + 1 < vices.count {
                    Spacer()
                    InfoItem(image: vices[start + 1].image, info: vices[start + 1].answer)
                }
            }
        }
    }

    private var oneLineVice: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.md) {
                ForEach(vices, id: \.image) { vice in
                    InfoItem(image: vice.image, info: vice.answer)
                }
            }
        }
        .padding(.vertical, Spacing.sm) //Trick to expand the tap area of the view so scrolls easier
        .contentShape(Rectangle())
        .padding(.vertical, -12)
    }
    
    private var genderAndLanguages: some View {
        HStack {
            InfoItem(image: "GenderIcon", info: p.sex)
            
            Spacer()
            
            if !p.languages.isEmpty {
                InfoItem(image: "Languages", info: p.languages.joined(separator: ", "))
                    .lineLimit(1)
            }
        }
    }
    
    private var genderaAndLanguagesScroll: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.lg) {
                InfoItem(image: "GenderIcon", info: p.sex)
                if !p.languages.isEmpty {
                    InfoItem(image: "Languages", info: p.languages.joined(separator: ", "))
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, Spacing.sm) //Trick to expand the tap area of the view so scrolls easier
        .contentShape(Rectangle())
        .padding(.vertical, -12)
    }
    
    
    
    
}
