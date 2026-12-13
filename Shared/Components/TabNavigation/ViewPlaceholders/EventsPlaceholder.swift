//
//  EventContainer.swift
//  Scoop
//
//  Created by Art Ostin on 04/08/2025.
//

import SwiftUI

//Content-only: EventsContainer's AppScrollView owns the scroll view and title.
struct EventsPlaceholder: View {

    var body: some View {
        VStack {
            VStack(spacing: Spacing.titleGap) {
                Text("Upcoming Events appear here")
                    .font(.title(16, .medium))
                    .frame(maxWidth: .infinity, alignment: .center)
                
                Image("Plants")
                    .resizable()
                    .scaledToFit()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity)
                
                VStack(spacing: Spacing.lg) {
                    Text(quotes.shared.allQuotes.first?.quoteText ?? "")
                        .font(.body(16, .italic))
                        .lineSpacing(8)
                        .multilineTextAlignment(.center)
                    
                    Text("-\(quotes.shared.allQuotes.first?.name ?? "")")
                        .font(.body(16, .bold))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.bottom, Spacing.md)
            MapDivider()
            VStack(spacing: Spacing.xxl) {
                ImageSection(textTitle: "Social Meetup", text: "Going somewhere with your friends? Invite them and their friends along to. Less pressure.", image: "EventCups")
                MapDivider()
                ImageSection(textTitle: "Double Date ", text: "Both bring a friend along...social dating is the way", image: "DancingCats")
                MapDivider()
                ImageSection(textTitle: "Grab a Drink ", text: "Invite them with a time and place, then meet up just the two of you", image: "CoolGuys")
                MapDivider()
                ImageSection(textTitle: "Custom ", text: "Send a time and place with a message and do something out the ordinary", image: "Monkey")
            }
        }
    }
}

struct ImageSection: View {
    
    let textTitle: String
    let text: String
    let image: String
    
    var body: some View {
        
        VStack(spacing: Spacing.xl) {
            Text(textTitle)
                .font(.title(24, .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            VStack(spacing: Spacing.lg) {
                Image(image)
                    .resizable()
                    .frame(width: 240, height: 240)
                Text(text)
                    .font(.body(16, .medium))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(CGFloat(12))
            }
        }
    }
}
