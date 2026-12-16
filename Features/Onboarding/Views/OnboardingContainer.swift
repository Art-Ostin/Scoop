//
//  OnboardingContainer.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.
//

import SwiftUI

struct OnboardingContainer: View {
    
    //Injected
    @Environment(\.dismiss) private var dismiss
    @Environment(AppDependencies.self) private var dep
    let vm: OnboardingViewModel
    let storage: StorageServicing

    //Local view state
    @State private var photoZoom = ZoomPresentationHost() //Where a tapped photo's editor opens: over the navigation bar
    @State private var isCreatingProfile = false //The photos step's loading screen is up

    @ViewBuilder
    private var stepView: some View {
            switch vm.onboardingStep {
            case 0: OnboardingBirthday(vm: vm)
            case 1: OnboardingSex(vm: vm)
            case 2: OnboardingOption(vm: vm, field: .attractedTo)
            case 3: OnboardingOption(vm: vm, field: .lookingFor)
            case 4: OnboardingStudyLevel(vm: vm)
            case 5: OnboardingHeight(vm: vm)
            case 6: OnboardingNationality(vm: vm)
            case 7: OnboardingTextField(vm: vm, field: .hometown)
            case 8: OnboardingTextField(vm: vm, field: .degree)
            case 9: OnboardingPrompt(vm: vm)
            case OnboardingViewModel.lastStep: photosStep
            default: EmptyView()
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                stepView
                    .geometryGroup() //Slides the step as one piece: without it a tapped pill slides on its button's own animation and trails the page
                    .transition(vm.transitionStep)
            }
            .overlay { Color.clear.contentShape(Rectangle()).allowsHitTesting(!vm.canAdvance) } //A leaving step still takes taps: a second one would turn a pill black that isn't the one saved. Covered, not disabled: turning hit testing off takes the keyboard from a focused field
            .background { Color.appCanvas.ignoresSafeArea() } //This cover is see-through where a step doesn't paint: a keyboard dropping mid-slide would show the home tab bar
            .toolbar { //Outside the step's switch, so the count outlives each step and has a last value to roll from
                ToolbarItem(placement: .topBarTrailing) {dismissButton}
                ToolbarItem(placement: .topBarLeading) {if vm.onboardingStep > 0 {backButton}}
                ToolbarItem(placement: .principal) {saveAndStepMarker}
                .hideSharedBackgroundIfAvailable()
            }
            .navigationBarTitleDisplayMode(.inline) //Fixes Bug: decreases the top container pushing all the content down
            
        }
        .overlay { ZoomPresentationLayer(host: photoZoom).ignoresSafeArea() }
        .environment(photoZoom)
    }
}

//The photos step
extension OnboardingContainer {

    //In a zoom host, so a tapped photo grows into its editor and lands back in its cell, as in Edit Profile. The host
    //cuts its content off from this screen: the dependencies and the bar's visibility have to be passed across by hand
    private var photosStep: some View {
        ZoomNavigationStack {
            OnboardingImages(vm: vm, defaultsManager: vm.defaultManager, storageService: storage,
                             showSavingScreen: $isCreatingProfile)
                .environment(dep)
        }
        .ignoresSafeArea()
        .toolbar(isCreatingProfile ? .hidden : .visible, for: .navigationBar)
        .onAppear { InstantKeyboard.dismiss() } //Left alone, the prompt's field holds the keyboard until it has slid off. Not inside the host, where it runs again as the step leaves and closes the keyboard on the way back
    }
}

extension OnboardingContainer {
    
    private var saveAndStepMarker: some View {
        ZStack {
            savedLabel.hidden() //Holds the width, so the swap never resizes the bar item
            if vm.showSaved {
                savedLabel.transition(.blurReplace)
            } else {
                onboardingStepTracker.transition(.blurReplace)
            }
        }
        .animation(.transition, value: vm.showSaved)
    }
    
    private var savedLabel: some View {
        HStack(spacing: Spacing.sm) {
            Text("Saved")
                .font(.body(14, .bold))
                .foregroundStyle(Color.successGreen)
            
            Image("GreenTick")
        }
    }
    
    private var onboardingStepTracker: some View {
        Text("\(vm.onboardingStep)/\(OnboardingViewModel.lastStep)")
            .font(.body(12, .bold))
            .foregroundStyle(.accent)
            .contentTransition(.numericText(value: Double(vm.onboardingStep))) //Back rolls the count down
            .animation(.transition, value: vm.onboardingStep)
    }
    
    private var dismissButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.body(16, .bold))
                .padding(Spacing.lg)
                .contentShape(Rectangle())
                .padding(-Spacing.lg)
        }
    }
    
    private var backButton: some View {
        Button {
            vm.goBackStep()
        } label: {
            Image(systemName: "chevron.left")
                .font(.body(16, .bold))
                .frame(width: 30, height: 60) //Frame Solves a bug for quick dismissing
                .contentShape(Rectangle())
        }
    }
}

extension ToolbarContent {

    
    @ToolbarContentBuilder
    func hideSharedBackgroundIfAvailable() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
