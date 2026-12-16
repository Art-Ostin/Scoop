//
//  LimitedAccessViewModel.swift
//  Scoop
//
//  Created by Art Ostin on 01/09/2025.
//

import SwiftUI
import FirebaseAuth

@Observable class OnboardingViewModel {
    
    //Injected
    @ObservationIgnored let authService: AuthServicing
    @ObservationIgnored var defaultManager: DefaultsManaging
    @ObservationIgnored private let session: Session
    @ObservationIgnored private let userRepo: UserRepository

    //The photos step, which ends onboarding: the container's step list and both progress labels count up to it
    static let lastStep = 10

    //Local state
    private(set) var canAdvance = true //Off for a moment after each advance: prevents quick double-tap advances, and the container takes no taps meanwhile
    var direction: TransitionDirection = .forward
    private(set) var showSaved = false //Stands in for the step count just after a save
    @ObservationIgnored private var savedTask: Task<Void, Never>?

    init(authService: AuthServicing, defaultManager: DefaultsManaging, session: Session, userRepo: UserRepository) {
        self.authService = authService
        self.defaultManager = defaultManager
        self.session = session
        self.userRepo = userRepo
    }

    var transitionStep: AnyTransition {
        switch direction {
        case .forward: .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
        case .back: .asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .trailing))
        }
    }

    var onboardingStep: Int {
        defaultManager.onboardingStep
    }

    var draftProfile: DraftProfile? {
        defaultManager.signUpDraft
    }

    func signOut() async throws {
        try await authService.deleteAuthUser()
        defaultManager.deleteDefaults()
    }

    func isLoggedIn () async -> Bool {
        guard let user = await authService.fetchAuthUser() else { return false }
        if defaultManager.signUpDraft == nil {
            defaultManager.deleteDefaults()
            defaultManager.createDraftProfile(user: user)
        }
        return true
    }

    func createProfile() async throws {
        guard let signUpDraft = defaultManager.signUpDraft else { return }
        let profile = try userRepo.createUser(draft: signUpDraft)
        await session.startSession(user: profile)
    }


    func saveAndNextStep<T>(kp: WritableKeyPath<DraftProfile, T>, to value: T, updateOnly: Bool = false) {
        //1. Prevent quick double tapping logic
        if !updateOnly {
            guard canAdvance else { return }
            canAdvance = false
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(300)) ; canAdvance = true }
        }
        
        //2. Actually move forward
        direction = .forward
        if !updateOnly {
            withAnimation(.pageSlide) {
                defaultManager.advanceOnboarding()
                showSaved = true //With the step, so the count blurs out still reading the step just saved
            }
            hideSavedAfterDelay()
        }
        defaultManager.update(kp, to: value)
    }

    private func hideSavedAfterDelay() {
        savedTask?.cancel()
        savedTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.7))
            guard !Task.isCancelled else { return }
            showSaved = false
        }
    }
    
    func goBackStep() {
        guard defaultManager.onboardingStep > 0 else { return }
        direction = .back
        withAnimation(.pageSlide) {
            defaultManager.retreatOnboarding()
            showSaved = false //Going back saves nothing: a "Saved" still up makes way for the count
        }
    }
}
enum TransitionDirection { case forward, back }
