//
//  EditProfileContainer.swift
//  Scoop
//
//  Created by Art Ostin on 29/07/2025.
//

import SwiftUI
import os

private let editProfileLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Scoop", category: "editProfile")

enum EditProfileRoute: Hashable {
    case prompt(Int)
    case interests
    case textField(TextFieldOptions)
    case languages
    case option(OptionField)
    case height
    case nationality
    case lifestyle
    case myLifeAs
    case desiredAgeRange
    case meetupPreferences
    case dreamDate //The meetup editor again, opened with its dream-date field already focused
    case lookingFor
}



struct EditProfileContainer: View {
    //Injected
    @Environment(\.dismiss) private var dismiss
    @State var vm: EditProfileViewModel
    let profileVM: ProfileViewModel

    //Local view state
    @State private var isEdit: Bool = false
    @State private var showSavingScreen: Bool = false
    @State private var isDetailsOpen = false //If details open and is edit, need to shrink the dismiss button
    @State private var path: [EditProfileRoute] = [] //Non-empty (an edit screen is pushed) hides certain views
    @State private var saveLabelWidth: CGFloat = 0 //Measured, so the lens knows how wide to grow
    @State private var popGuard: (() -> Bool)? = nil //Set by a pushed screen that can refuse to be left
    @State private var photoEditor = PhotoEditorPresence.closed //A photo editor is up or landing; its drag is not the cover's
    @State private var isReorderingImage = false //A photo is lifted in the grid; its drag is not the cover's
    @State private var isSaving = false //A write is in flight: no second tap, no X, no swipe until it lands or fails
    @State private var showSaveError = false
    @State private var saveErrorMessage = ""

    var body: some View {
        ZStack {
            if isEdit {
                editProfileView
            } else {
                profileView
            }
        }
        .overlay(alignment: .bottom) { editProfileButton }
        .overlay(alignment: .topLeading) { leadingAction }
        .overlay(alignment: .topTrailing) { editProfileDismissButton }
        .interactiveDismissDisabled(!path.isEmpty || photoEditor != .closed || isReorderingImage || isSaving) //Also gates the cover's swipe down: a save in flight or a photo in the air can't be swiped away
        .customLoadingScreen(isPresented: showSavingScreen, text: "Updating Profile")
        .customAlertCard(isPresented: $showSaveError, title: "Not Saved", message: saveErrorMessage,
                         onOK: { showSaveError = false }) //Raised in the cover: the root banner would sit behind it
        .task { await vm.refreshImagesIfStale() } //Opened on photos loaded before the last save landed: reload the stored ones
    }
}


//Different Views
extension EditProfileContainer {
    
    private var editProfileView: some View {
        ZoomNavigationStack {
            NavigationStack(path: $path) { // As EditProfile appears in full screen cover
                EditProfileView(vm: vm, photoEditor: $photoEditor, isReorderingImage: $isReorderingImage)
                    .mask { Rectangle().ignoresSafeArea(edges: .vertical) } //Fixes bug
                    .navigationDestination(for: EditProfileRoute.self, destination: destination)
            }
        }
        .environment(ZoomPresentationHost?.none)
        .ignoresSafeArea()
        .transition(.move(edge: .trailing))
    }
    
    private var profileView: some View {
        ProfileContainer(vm: profileVM, profileImages: vm.images,
                         mode: .ownProfile(draft: vm.draft, showsSaveButton: vm.showSaveButton))
            .mask { Rectangle().ignoresSafeArea(edges: .vertical) }
            .transition(.move(edge: .leading))
    }
    
    private static let toggleReturnLag: TimeInterval = 0.15 //A photo swiped away is still down over the toggle's seat when its close commits

    @ViewBuilder
    private var editProfileButton: some View {
        let visible = path.isEmpty

        ViewAndEditProfileToggle(isEdit: $isEdit)
            .blur(radius: visible ? 0 : 8)
            .animation(visible ? nil : .quick, value: visible)
            .opacityPop(visible: visible)
            .allowsHitTesting(visible) //An opacity-0 view still takes taps
            .animation(visible ? .transition : .quick, value: visible)
            .blurPop(visible: photoEditor != .open, show: PopMotion.spring.delay(Self.toggleReturnLag)) //Out of the photo editor's way; back a beat into its photo's collapse
            .ignoresSafeArea(.keyboard)
    }
}

//Header Components
extension EditProfileContainer {

    //The leading slot belongs to the flow, not to either screen inside it: ONE lens that reads
    @ViewBuilder
    private var leadingAction: some View {
        let isRoot = path.isEmpty
        let visible = isRoot ? vm.showSaveButton : true
        let diameter = ButtonSize.large.size

        ScoopButton(style: .clearGlass, shape: Capsule()) {
            if isRoot { saveProfile() } else if popGuard?() ?? true { path.removeLast() }
        } label: {
            //Both labels stay mounted: the hidden one keeps reporting its width, and a
            //`.transition` here would unmount it and take the measurement with it.
            ZStack {
                Image(systemName: "chevron.left")
                    .font(.icon(14))
                    .opacity(isRoot ? 0 : 1)

                Text(visible ? "Save" : "")
                    .font(.body(15, .bold))
                    .foregroundStyle(.accent)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0 { saveLabelWidth = $0 } }
                    .opacity(isRoot ? 1 : 0)
            }
            .frame(width: isRoot ? saveLabelWidth + Spacing.sm * 2 : diameter,
                   height: isRoot ? ButtonSize.medium.size : diameter)
        }
        .animation(.expand, value: isRoot) //The morph
        .opacityPop(visible: visible, anchor: .leading) //Pinned to the edge, so it shrinks toward it
        .allowsHitTesting(visible) //opacityPop leaves it mounted at opacity 0
        .animation(isRoot ? .present : .expand, value: visible)
        .blurPop(visible: photoEditor != .open, anchor: .leading) //Out of the photo editor's way; back as its photo collapses
        .padding(.leading, Spacing.md)
        .offset(y: isEdit ? 0 : 6) //Fixes bug and lines up with title
    }

    private var editProfileDismissButton: some View {
        let shrinkDismiss: Bool = !isEdit && isDetailsOpen
        
        return ScoopButton(style: .clearGlass, shape: Circle(), size: .large) {
            dismiss() //Unsaved edits are offered a save by the presenter once the cover has closed
        } label: {
            Image(systemName: "xmark")
                .foregroundStyle(shrinkDismiss ? .white : .black)
        }
        .offset(x: !isEdit ? -1 : 0, y: !isEdit ? -1 : 0)
        .offset(x: shrinkDismiss ? -2 : 0) // Put it in top corner if shrink mode
        .scaleEffect(shrinkDismiss ? 0.7 : !isEdit ? 0.7 :  1, anchor: .trailing)
        .animation(.move, value: shrinkDismiss)
        .opacity(path.isEmpty ? 1 : 0) //Hide the view when in an edit view
        .allowsHitTesting(path.isEmpty && !isSaving)
        .blurPop(visible: photoEditor != .open, anchor: .trailing) //Out of the photo editor's way; back as its photo collapses
        .padding(.trailing, Spacing.md)
    }
}

//Actions
extension EditProfileContainer {

    //Handed to EditProfileView's toolbar: the loading screen and the cover's dismissal are
    //this container's state, so the write stays here and only the button moves to the bar.
    private func saveProfile() {
        guard !isSaving else { return }
        isSaving = true
        let loader = Task { @MainActor in //Only a save still running after a beat earns it: the common one is a 0.15 s write
            try await Task.sleep(for: .milliseconds(300))
            try Task.checkCancellation() //A save that ended as the timer fired must not re-show it
            showSavingScreen = true
        }
        Task { @MainActor in
            do {
                try await vm.saveProfileChanges()
                dismiss() //isSaving stays up: the cover is on its way out
            } catch {
                editProfileLog.error("Profile save failed: \(String(describing: error), privacy: .public)")
                saveErrorMessage = switch error as? EditProfileViewModel.SaveError {
                case .offline: "You're offline. Check your connection and try again."
                case .galleryChanged: "Your photos changed on another device. Close and reopen to edit them."
                case nil: "Your changes couldn't be saved. Please try again."
                }
                isSaving = false
                showSaveError = true
            }
            loader.cancel()
            showSavingScreen = false
        }
    }
}

//Destination Router
extension EditProfileContainer {
    @ViewBuilder
    private func destination(for route: EditProfileRoute) -> some View {
        Group {
            switch route {
            case .prompt(let index):     EditPrompt(vm: vm, promptIndex: index)
            case .interests:             EditInterests(vm: vm)
            case .textField(let field):  EditTextfield(vm: vm, field: field)
            case .option(let field):     EditOption(vm: vm, field: field)
            case .height:                EditHeight(vm: vm)
            case .nationality:           EditNationality(vm: vm)
            case .lifestyle:             EditLifestyle(vm: vm)
            case .myLifeAs:              EditMyMedia(vm: vm)
            case .languages:             EditLanguages(vm: vm)
            case .desiredAgeRange:       EditPreferredYears(vm: vm)
            case .meetupPreferences:     EditIdealMeetup(vm: vm)
            case .dreamDate:             EditIdealMeetup(vm: vm, focusDreamDate: true)
            case .lookingFor:            EditLookingFor(vm: vm)
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbarVisibility(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline) //Else a later title or item inherits the root's large bar
        .environment(\.popGuard, $popGuard)
    }
}
