//
//  EditIdealMeetup.swift
//  Scoop
//
//  Created by Art Ostin on 19/09/2026.
//

import SwiftUI

struct EditIdealMeetup: View {

    @FocusState var isFocused
    
    let vm: EditProfileViewModel
    let focusDreamDate: Bool //Opened from the Dream date box: the field takes focus as the screen arrives

    @State var activities: [String]
    @State var preferredDays: [String]
    @State var dreamDate: String

    
    @State private var showIncompleteAlert = false
    @State private var isArriving: Bool //Opened onto the keyboard: the typing layout from the first frame, until the focus lands and takes over

    private let rows: [[String]] = [
        ["Drinks", "Coffee", "Brunch", "Lunch"],
        ["Live Music", "Double Date", "Social Meet"],
        ["Dinner", "Rave", "A Walk", "Pastries"],
        ["A Movie", "Thrifting", "Park", "Ice Cream"]
    ]
    private let days: [String] = [
        "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"
    ]
    
    init(vm: EditProfileViewModel, focusDreamDate: Bool = false) {
        self.vm = vm
        self.focusDreamDate = focusDreamDate
        _isArriving = .init(wrappedValue: focusDreamDate)
        _activities = .init(wrappedValue: vm.draft.meetupPreferences.preferredActivities)
        _preferredDays = .init(wrappedValue: vm.draft.meetupPreferences.preferredDays)
        _dreamDate = .init(wrappedValue: vm.draft.meetupPreferences.dreamDate)
    }
    
    var body: some View {
        content
            .keyboardDoneButton(isFocused: $isFocused, hide: .dismiss)
            .background(Color.appCanvas.ignoresSafeArea())
            .onAppear { if focusDreamDate { isFocused = true } }
            .onChange(of: isFocused) { if isFocused { isArriving = false } } //The focus has landed: the layout follows it from here
            .onDisappear { savePreferences() }
            .checkBeforePop(invalid: !activities.isEmpty && activities.count < 3,
                            triggerAlert: $showIncompleteAlert) { savePreferences() } //At the TAP: the list behind is current before the pop starts
            .customAlertCard(
                isPresented: $showIncompleteAlert,
                title: "Error",
                message: "Please choose 3 meetup types",
                onOK: { showIncompleteAlert.toggle() }
            )
    }
}


// MARK: - The column
extension EditIdealMeetup {

    private static let chipsReturnLag: TimeInterval = 0.15

    //The typing layout: the chips and the days away, the field up under the title
    private var isTyping: Bool { isFocused || isArriving }

    private var content: some View {
        VStack(spacing: isTyping ? Spacing.lg : Spacing.xl) { //24 focused, 36 at rest: the field comes up to the title, the title never moves
            VStack(alignment: .leading, spacing: 8) {
                SignUpTitle(text: "Ideal Meetup")
                Text("Choose at least 3")
                    .blurPop(visible: !isTyping, scale: 1)
                    .customCaption()
            }

            VStack(spacing: 24) {
                if !isTyping {
                    defaultOptions
                        .transition(.asymmetric(
                            insertion: .blurPop().animation(.transition.delay(Self.chipsReturnLag)),
                            removal: .blurPop()))
                }
                addDreamMeet
            }
            
            if !isTyping {
                inputtedDays
                    .padding(.top, 12)
                    .transition(.asymmetric(
                        insertion: .blurPop().animation(.transition.delay(Self.chipsReturnLag)),
                        removal: .blurPop()))
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, Spacing.lg)
        .animation(.keyboard, value: isTyping) //one transaction: the gap, the chips and the caption all leave on it
    }

    private var defaultOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 18) {      // one row of chips
                    ForEach(row, id: \.self) { option in
                        OptionCell(text: option,  maxCount: 5, isCapsule: true, selection: $activities)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private var addDreamMeet: some View {
        PromptInput(text: $dreamDate, isFocused: $isFocused, isPrompt: false)
    }
    
    private var inputtedDays: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Your Preferred Days To Meet")
                .font(.title(18, .medium))
            
            HStack(spacing: 0) {      // spacing 0: the Spacers carry the gap, so the ends stay on the margin
                ForEach(days, id: \.self) { day in
                    OptionCell(text: day, maxCount: 4, isCapsule: true, selection: $preferredDays, isCircle: true)

                    if day != days.last {
                        Spacer(minLength: Spacing.xxs)
                    }
                }
            }
        }
    }
        
    private func savePreferences() {
        vm.setMeetupPreferences(MeetupPreferences(preferredActivities: activities, preferredDays: preferredDays, dreamDate: dreamDate))
    }
}
