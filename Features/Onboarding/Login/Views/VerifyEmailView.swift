//
//  EmailVerificationPage.swift
//  Scoop
//
//  Created by Art Ostin on 05/07/2025.
//

import SwiftUI
import Combine

@Observable class VerifyEmailUIState {
    
    // Logic for the "Click Resend" and Confirm button
    let countdownDuration = 20
    var totalDuration: Int {2 + countdownDuration}
    var timeRemaining = 0
    let timer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    
    func resendEmail() -> some View {
        Group {
            if timeRemaining == 0 {
                Text("Resend")
                    .font(.body(12, .bold))
                    .foregroundStyle(Color.accent)
                    .growPress {
                        withAnimation(.transition) { self.timeRemaining = self.totalDuration }
                    }
                    .transition(.blurReplace) //After growPress: the Button it returns is what leaves
            }
            else if timeRemaining > countdownDuration {
                Image(systemName: "checkmark")
                    .font(.body(12, .bold))
                    .foregroundStyle(Color.successGreen)
                    .transition(.blurReplace)
            }
            else {
                Text("\(timeRemaining)")
                    .font(.body(13, .bold))
                    .transition(.blurReplace)
            }
        }
        .onReceive(timer) { [self] _ in
            if self.timeRemaining > 0 {
                if timeRemaining == countdownDuration + 1 || timeRemaining == 1 { //The two ticks that swap a branch: the checkmark → 20, and 1 → Resend
                    withAnimation(.transition) {timeRemaining -= 1}
                } else {
                    timeRemaining -= 1
                }
            }
        }
    }
    
    // Logic for the Animation
    let animationTimer = Timer.publish(every: 0.15, on: .main, in: .common).autoconnect()
    
    var count = 0
    
    func loadingAnimation() -> some View {
        HStack {
            Circle()
                .offset(y: count == 0 ? 20 : 0)
            Circle()
                .offset(y: count == 1 ? 20 : 0)
            Circle()
                .offset(y: count == 2 ? 20 : 0)
        }
        .frame(width: 35, height: 35)
        .onReceive(animationTimer) { [self]_ in withAnimation(.quick) {count = count < 7 ? count + 1 : 0}}
    }
}


struct VerifyEmailView: View {
    
    //Injected
    @Bindable var vm: VerifyEmailViewModel

    //Local view state
    @State private var ui = VerifyEmailUIState()
    @State private var code = ""

    var body: some View {
        VStack(spacing: Spacing.lg) {
            
            VStack(spacing: Spacing.xs) {
                SignUpTitle(text: "Check Your email")
                    .overlay(alignment: .trailing) {
                        ui.resendEmail()
                            .offset(x: -24)
                            .offset(y: 2)
                    }
                
                Text("\(vm.email)")
                    .customCaption()
                    .font(.body())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, Spacing.titleGap)
            
            
            
            // Verifying holds until Session flips appState and RootView dismisses the sheet,
            // so the loading state covers the profile-load window for returning users.
            if vm.isVerifying {
                ui.loadingAnimation()
                    .frame(maxWidth: .infinity)
            } else {
                EnterOTP(code: $code)
                if vm.showError {
                    Text("Something went wrong — try again")
                        .font(.body(12, .medium))
                        .foregroundStyle(Color.dangerRed)
                }
            }
        }
        .padding(.top, EnterEmailView.titleTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity,  alignment: .top)
        .padding(.horizontal, Spacing.margin)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DigitKeyboard(text: $code, maxLength: 6)
                .disabled(vm.isVerifying) //The code is with the server: nothing to type until it answers
        }
        .ignoresSafeArea(.container, edges: .top) //Measured from the sheet's top edge, as the email screen is: the back button's bar no longer pushes the title down
        .ignoresSafeArea(.keyboard, edges: .bottom) //The email screen's keyboard leaves and returns across this push: the keypad holds the bottom and never rides it
        .background(Color.appCanvas)
        .animation(.transition, value: vm.isVerifying)
        .animation(.transition, value: vm.showError)
        .sensoryFeedback(trigger: ui.timeRemaining) { old, new in //Here, not in resendEmail(): its Group hands a modifier to the branch being swapped out
            old == 0 && new > 0 ? .impact(weight: .light) : nil //The tap on Resend only, never the countdown's ticks
        }
        .navigationBarBackButtonHidden() //Its back button is drawn over the stack by EnterEmailView: a sheet's bar cannot be lowered
        .onChange(of: code) {
            guard code.count == 6, !vm.isVerifying else { return }
            Task {
                let verified = await vm.verifyCode()
                if !verified { code = "" }
            }
        }
        .onDisappear { vm.showError = false }
    }
}
