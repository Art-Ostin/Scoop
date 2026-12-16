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
    case studyLevel
    case height
    case nationality
    case lifestyle
    case myLifeAs
    case desiredAgeRange
    case meetupPreferences
    case dreamDate //The meetup editor again, opened with its dream-date field already focused
    case lookingFor
    case sex //Its own editor, not the option grid: the one with the "Type my Sex" sheet

    //What the field opens on, for the rows whose editor slides in with the keyboard on it: see KeyboardPush.swift. Nil for the
    //rest. The prompt cards see to their own
    func typedText(in profile: UserProfile) -> String? {
        switch self {
        case .textField(let field): profile[keyPath: field.keyPath]
        case .languages: "" //A search
        case .myLifeAs: profile.favouriteMovie ?? "" //The first of its three
        default: nil
        }
    }

    //Return leaves the text fields, so their key is a ✓. Media and Languages keep the plain one, which closes the keyboard
    var keyboardKind: KeyboardPushKind {
        if case .textField = self { .doneLine } else { .line }
    }
}



struct EditProfileContainer: View {
    //Injected
    @Environment(\.dismiss) private var dismiss
    @State var vm: EditProfileViewModel
    let profileVM: ProfileViewModel

    //Local view state
    @State private var isEdit: Bool = false
    @State private var showSavingScreen: Bool = false
    @State private var path: [EditProfileRoute] = [] //Non-empty (an edit screen is pushed) hides certain views
    @State private var returningFrom: EditProfileRoute? = nil //The last editor opened, until the list is back on screen to fade its row out
    @State private var cancelLabelWidth: CGFloat = 0 //Measured, so the lens knows how wide to grow
    @State private var popGuard: (() -> Bool)? = nil //Set by a pushed screen that can refuse to be left
    @State private var photoEditor = PhotoEditorPresence.closed //A photo editor is up or landing; its drag is not the cover's
    @State private var isReorderingImage = false //A photo is lifted in the grid; its drag is not the cover's
    @State private var isSaving = false //A write is in flight: no second tap, no Cancel, no swipe until it lands or fails
    @State private var showSaveError = false
    @State private var showDiscardAlert = false //Cancel's question, asked here, over the screen it would close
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
        .overlay(alignment: .topTrailing) { trailingAction }
        .ignoresSafeArea(.keyboard) //Nothing here types: an editor's keyboard is up before its screen is, and the toggle would climb with it
        .interactiveDismissDisabled(!path.isEmpty || photoEditor != .closed || isReorderingImage || isSaving || showDiscardAlert) //Also gates the cover's swipe down: a save in flight, a photo in the air or an open question can't be swiped away
        .customLoadingScreen(isPresented: showSavingScreen, text: "Updating Profile")
        .customAlertCard(isPresented: $showSaveError, title: "Not Saved", message: saveErrorMessage,
                         onOK: { showSaveError = false }) //Raised in the cover: the root banner would sit behind it
        .customAlertCard(isPresented: $showDiscardAlert, title: "Discard Changes?", message: "Your edits won't be saved.",
                         cancelTitle: "Cancel", okTitle: "Discard",
                         onOK: discardAndClose, onCancel: { showDiscardAlert = false }) //The card's buttons don't close it themselves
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
                    .ignoresSafeArea(.keyboard) //Nor does the list, which would make room for it
                    .environment(\.openEditor, path.last ?? returningFrom) //Keeps the row lit under its editor
                    .task(id: path.last) { returningFrom = path.last } //Runs only while the list is on screen: the path empties before it is, where a fade would be skipped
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

    //The leading slot belongs to the flow, not to either screen inside it: ONE lens for every way back. On the list
    //it reads Cancel, and only once there is an edit to cancel; inside a field editor it is the back chevron
    @ViewBuilder
    private var leadingAction: some View {
        let isRoot = path.isEmpty
        let visible = isRoot ? vm.showSaveButton : true
        let diameter = ButtonSize.large.size

        ScoopButton(style: .clearGlass, shape: Capsule()) {
            if isRoot { cancelEdits() } else { goBack() }
        } label: {
            //Both labels stay mounted: the hidden one keeps reporting its width, and a
            //`.transition` here would unmount it and take the measurement with it.
            ZStack {
                Image(systemName: "chevron.left")
                    .font(.icon(14))
                    .opacity(isRoot ? 0 : 1)

                Text(visible ? "Cancel" : "")
                    .font(.body(15, .medium))
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0 { cancelLabelWidth = $0 } }
                    .opacity(isRoot ? 1 : 0)
            }
            .frame(width: isRoot ? cancelLabelWidth + Spacing.sm * 2 : diameter,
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

    //The trailing slot is the way out that keeps what was done: Done while there is nothing to save, Save from the
    //first edit on. One capsule, sized for the wider word, so the swap never resizes it
    private var trailingAction: some View {
        let hasEdits = vm.showSaveButton

        return ScoopButton(style: .clearGlass, shape: Capsule()) {
            if hasEdits { saveProfile() } else { dismiss() }
        } label: {
            ZStack {
                Group { Text("Done"); Text("Save") }.hidden() //Both words hold the width
                Text(hasEdits ? "Save" : "Done")
                    .foregroundStyle(Color.textPrimary)
                    .id(hasEdits)
                    .transition(.blurReplace)
            }
            .font(.body(15, .bold))
            .fixedSize()
            .padding(.horizontal, Spacing.sm)
            .frame(height: ButtonSize.medium.size)
        }
        .animation(.transition, value: hasEdits) //Outside the `.id`, or the swap lands in one frame
        .opacity(path.isEmpty ? 1 : 0) //Hide the view when in an edit view
        .allowsHitTesting(path.isEmpty && !isSaving)
        .blurPop(visible: photoEditor != .open, anchor: .trailing) //Out of the photo editor's way; back as its photo collapses
        .padding(.trailing, Spacing.md)
        .offset(y: isEdit ? 0 : 6) //Level with the leading lens and the title
    }
}

//Actions
extension EditProfileContainer {

    //Back to the list: the chevron's tap, and a pushed screen's own way out (the keyboard's ✓ on the prompts and the text
    //fields). The screen can refuse through `popGuard`. Nothing to pop is not an error: a second Done can land while the first pop runs
    private func goBack() {
        guard !path.isEmpty, popGuard?() ?? true else { return }
        path.removeLast()
    }

    //Cancel asks before anything closes: the question sits over the edits it is about
    private func cancelEdits() {
        guard !isSaving else { return }
        showDiscardAlert = true
    }

    //Discard: the answer is recorded first, so the presenter doesn't ask again once the cover has gone
    private func discardAndClose() {
        showDiscardAlert = false
        vm.markDiscarded()
        dismiss()
    }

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
            case .prompt(let index):     EditPrompt(vm: vm, promptIndex: index, onDone: goBack)
            case .interests:             EditInterests(vm: vm)
            case .textField(let field):  EditTextfield(vm: vm, field: field, onDone: goBack)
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
            case .sex:                   EditSex(vm: vm)
            case .studyLevel:            EditStudyLevel(vm: vm)
            }
        }
        .keyboardPushPage()
        .navigationBarBackButtonHidden(true)
        .edgeSwipeBack { popGuard?() ?? true } //The hidden back button takes the swipe with it; this asks what the chevron asks
        .toolbarVisibility(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline) //Else a later title or item inherits the root's large bar
        .environment(\.popGuard, $popGuard)
    }
}
