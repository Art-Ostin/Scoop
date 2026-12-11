//
//  ProfileImageEditor.swift
//  Scoop
//
//  Created by Art Ostin on 16/01/2026.
//

import SwiftUI
import PhotosUI
import SwiftyCrop

struct ProfileImageEditor: View {
    
    //Injected
    @Environment(\.zoomDismiss) private var zoomDismiss //Collapses the screen back into its photo cell; onboarding's cover supplies one that closes the cover
    @Environment(\.zoomFlight) private var flight //Says when the zoom has committed to taking the screen home, by button or by drag
    let onSave: (ImageSlot) -> Void
    let onClose: (() -> Void)? //The zoom is taking the screen home: the host's chrome can come back under the collapse
    private let original: UIImage //The photo its cell still shows: what a Cancel flies home, whatever was picked since

    //Local view state
    @State private var importedImage: ImageSlot
    @State private var item: PhotosPickerItem?
    @State private var showImageCropper: Bool = false
    @State private var chipsIn: Bool = false //The image's own chips arrive over the zoom, and leave with the tap that closes it
    @State private var didEdit = false //Set by a pick or a crop: an untouched Save changes nothing
    @State private var isSaving = false //Set by Save: the photo flying home IS the edit, since the cell takes it too
    @State private var isClosing = false //Raised once the zoom has committed: a pick still loading must not land on a photo already flying home

    init(importedImage: ImageSlot, onSave: @escaping (ImageSlot) -> Void, onClose: (() -> Void)? = nil) {
        self._importedImage = State(initialValue: importedImage)
        self.original = importedImage.image
        self.onSave = onSave
        self.onClose = onClose
    }
    
    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: Spacing.xl) {
                Text("Edit Picture")
                    .font(.body(17, .bold))

                heroPhoto

                saveButton
                    .padding(.top, Spacing.lg)
            }
            .padding(.top, 96) //Geometry: drops the editor block clear of the status/cancel zone
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            cancelButton
        }
        .task(id: item) { await loadImage() }
        .onChange(of: flight.isClosing) { _, closing in if closing { retire() } }
        .fullScreenCover(isPresented: $showImageCropper) {cropView}
        .instantPressDelivery() //The zoom hosts this screen in a scroll: without it every press lands ~150ms late
    }
}

//Buttons
extension ProfileImageEditor {

    //The image that flew in. These pixels belong to the transition's UIKit hero, so the
    //editor's working copy is handed DOWN to it — drawing our own would double the photo.
    //The chips carry the hero's own side inset so they hug the image, not the slot.
    //Onboarding's cover has no hero: there the slot draws the working copy itself, in the same crop.
    private var heroPhoto: some View {
        ImageCarousel(horizontalPadding: Spacing.md, aspectRatio: Self.heroAspect,
                      displaying: importedImage.image)
            .overlay(alignment: .bottomTrailing) {
                changeImageButton
                    .padding(.horizontal, Spacing.md)
                    .opacity(chipsIn ? 1 : 0)
            }
            .overlay(alignment: .bottomLeading) {
                cropPhotoIcon
                    .padding(.horizontal, Spacing.md)
                    .opacity(chipsIn ? 1 : 0)
            }
            .animation(chipsIn ? .transition : .quick, value: chipsIn)
            .onAppear { chipsIn = true }
    }

    //Height = width × this: the crop AppImage(.meet) drew here before the hero took the slot
    private static let heroAspect: CGFloat = 1.2

    private var cancelButton: some View {
        Button {
            zoomDismiss()
        } label: {
            Text("Cancel")
                .foregroundStyle(Color.textTertiary)
                .font(.body(14, .medium))
                .frame(minWidth: 50, minHeight: 50, alignment: .center)   //Fixes bug so Icon is in centre of its tappable area
                .padding(.horizontal, Spacing.md)
                .contentShape(Rectangle())
        }
        .padding(.top, Spacing.md)
        .padding(.trailing, Spacing.xs)
        .zIndex(1)
    }
    
    private var saveButton: some View {
        ScoopButton(style: .tinted(.black, shadow: .button), shape: .capsule, press: .grow, nativeGlassPress: true) {
            guard zoomDismiss.isReady() else { return } //Save is save-and-close: a tap the zoom refuses must not change the cell under a screen that stays up
            if didEdit { onSave(importedImage) }
            isSaving = true
            zoomDismiss()
        } label: {
            Text("Save")
                .font(.body(20, .bold))
                .frame(width: 120, height: 40)
        }
    }
    
    //Every way home passes here once the zoom has committed to it — Save, Cancel or a drag past the threshold.
    //The chips leave: they hang off the hero's resting crop, which the collapse folds away from under them. Unless
    //this is a Save, the hero gets its cell's photo back, or the discarded one would fly home and snap. And the host
    //hears, so its chrome can return under the landing. A tap the zoom refuses never reaches here: the screen stays
    //up, chips, edits and all
    private func retire() {
        isClosing = true
        chipsIn = false
        if !isSaving { importedImage.image = original }
        onClose?()
    }

    private var changeImageButton: some View {
        PhotosPicker(selection: $item, matching: .images) {
            HStack(spacing: Spacing.xs) {
                Image("ChangeIconWhite")
                
                Text("Change Photo")
                    .foregroundStyle(.white)
                    .font(.body(12, .bold))
            }
            .frame(width: 115, height: 28)
            .background(Color.black.opacity(0.5), in: .rect(cornerRadius: CornerRadius.xs))
            .padding()
        }
    }
    
    private var cropPhotoIcon: some View {
        Button {
            showImageCropper = true
        } label: {
            Image("CropImageIcon")
        }
        .frame(width: 30, height: 28)
        .background(Color.black.opacity(0.5), in: .rect(cornerRadius: CornerRadius.sm))
        .padding()
    }
    
    private func loadImage () async {
        guard let item = item else { return }
        //Optional read: a failed pick keeps the current image
        if let data = try? await item.loadTransferable(type: Data.self),
           let uiImage = UIImage(data: data), !isClosing {
            importedImage.image = uiImage
            didEdit = true
        }
    }
}

extension ProfileImageEditor {
     
    private var cropView: some View {
        let configuration = SwiftyCropConfiguration(maxMagnificationScale: 6.0, zoomSensitivity: 6.0)
        return SwiftyCropView(
            imageToCrop: importedImage.image,
            maskShape: .square,
            configuration: configuration
        ) { croppedImage in
            if let newCroppedImage = croppedImage {
                importedImage.image = newCroppedImage
                didEdit = true
            }
        }
    }
    
}
