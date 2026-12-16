//
//  SignUpTitle.swift
//  Scoop
//
//  Created by Art Ostin on 18/06/2025.
//

import SwiftUI

struct SignUpTitle: View {
    
    //Injected
    let text: String
    var subtitle: String = ""
    var warning: String? = nil //Red under the title, while there is one

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.sm) {
            Text(text)
                .font(.title())
                .alignmentGuide(.bottom) { d in d[.firstTextBaseline] }

            Text(subtitle)
                .font(.title(12, .medium))
                .alignmentGuide(.bottom) { d in d[.firstTextBaseline] }

            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottomLeading) { warningLine }
    }

    //Hung under the title and taking no height, as Nationality's is: it comes and goes in the title's gap, and nothing below it moves
    private var warningLine: some View {
        ZStack(alignment: .topLeading) {
            if let warning {
                Text(warning)
                    .font(.body(12, .medium))
                    .foregroundStyle(Color.dangerRed)
                    .transition(.blurReplace)
            }
        }
        .fixedSize()
        .padding(.top, Spacing.xs)
        .frame(height: 0, alignment: .top) //No height at the title's bottom edge, so the line starts there and runs down from it
        .animation(.transition, value: warning)
    }
}

#Preview {
    SignUpTitle(text: "Hello", subtitle: "(Max 3)")
        .padding(.horizontal)
}
