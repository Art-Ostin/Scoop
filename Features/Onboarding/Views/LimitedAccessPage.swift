//
//  OnboardingHomePage.swift
//  Scoop
//
//  Created by Art Ostin on 03/12/2025.
//

import SwiftUI

struct LimitedAccessPage: View {
    
    //Injected
    let page: OnboardingPage
    @Binding var showOnboarding: Bool
    @Binding var showLogout: Bool
    let onboardingStep: Int
    
    var body: some View {
        NavigationStack {
            pageContent
                .navigationTitle(page.title)
                .scoopNavigationBarFonts(title: page.title) //Holds the title at .title(): SFProRounded 32 bold, as the real tabs wear it
                .toolbar { glassSignOutItem }
        }
        .overlay(alignment: .topTrailing) { borderedSignOutButton } //On the stack, not in it: measured from the safe-area top, above the bar
    }
}

//The page under the title
extension LimitedAccessPage {
    private var pageContent: some View {
        VStack(spacing: Spacing.xxl) {
            Image(page.imageName)
                .resizable()
                .scaledToFit()
                .frame(width: 240, height: 240)
            
            Text(page.description)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .padding(.horizontal, Spacing.xl)
                .font(.body(18, .medium))
            
            if !showOnboarding { //fixes bug where it sometimes appears 'underneath' prompt view.
                ActionButton(text: onboardingStep == 0 ? "Create Profile" : "Complete \(onboardingStep)/\(OnboardingViewModel.lastStep)", hPadding: Spacing.margin) {
                    showOnboarding = true
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, Spacing.margin)
        .padding(.top, Spacing.titlePadding)
        .background(Color.appCanvas)
    }
}

//Sign out: a glass toolbar item on iOS 26, the app's own bordered button before it
extension LimitedAccessPage {

    //iOS 26 draws the glass platter behind any toolbar item, so the label is all there is to style.
    @ToolbarContentBuilder
    private var glassSignOutItem: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showLogout = true
                } label: {
                    Text("Sign out")
                        .font(.body(14, .bold))
                        .foregroundStyle(Color.textPrimary)
                }
            }
        }
    }

    @ViewBuilder
    private var borderedSignOutButton: some View {
        if #available(iOS 26.0, *) {
            //The toolbar item stands in
        } else {
            Button {
                showLogout = true
            } label: {
                Text("Sign out")
                    .font(.body(14, .bold))
                    .padding(Spacing.xs)
                    .foregroundStyle(Color.textPrimary)
                    .background (
                        RoundedRectangle(cornerRadius: CornerRadius.sm)
                            .fill(Color.white )
                            .shadow(.button)
                    )
                    .overlay (
                        RoundedRectangle(cornerRadius: CornerRadius.sm)
                            .stroke(.black, lineWidth: 1)
                    )
                    .padding(.horizontal, Spacing.md)
            }
            .padding(.top, Spacing.lg)
        }
    }
}


enum OnboardingPage: CaseIterable {
    
    case meet, meeting, message
    
    var title: String { data.title }
    var imageName: String {data.imageName}
    var description: String {data.description}
    
    private var data: (title: String, imageName: String, description: String) {
        switch self {
        case .meet: ("Meet", "Plants", "View weekly profiles here & send a Time and Place to Meet.")
        case .meeting: ("Meeting", "EventCups", "Details for upcoming meet ups appear here.")
        case .message: ("Message", "DancingCats", "View & message your previous matches here")
        }
    }
}
