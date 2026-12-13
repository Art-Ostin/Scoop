//
//  ProfileImageEditor.swift
//  Scoop
//
//  Created by Art Ostin on 16/01/2026.
//

import SwiftUI
import PhotosUI

struct ProfileImageEditor: View {
    
    //Injected
    @Environment(\.zoomDismiss) private var zoomDismiss //Collapses the screen back into its photo cell; onboarding's cover supplies one that closes the cover
    @Environment(\.zoomFlight) private var flight //Says when the zoom has committed to taking the screen home, by button or by drag
    let onSave: (ImageSlot) -> Void
    let onClose: (() -> Void)? //The zoom is taking the screen home: the host's chrome can come back under the collapse
    private let opened: ImageSlot //The photo its cell still shows: what a Cancel flies home, whatever was picked or cropped since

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
        self.opened = importedImage
        self.onSave = onSave
        self.onClose = onClose
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) { //Cancel leaves from the leading edge, where every way back lives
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
        .padding(.leading, Spacing.xs)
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
        if !isSaving { importedImage = opened }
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
            importedImage.source = PhotoSource(original: uiImage)
            didEdit = true
        }
    }
}

extension ProfileImageEditor {

    private var cropView: some View {
        PhotoCropper(isPresented: $showImageCropper, source: importedImage.source) { cropped, crop in
            importedImage.image = cropped
            importedImage.source.crop = crop
            didEdit = true
        }
    }
}

//The crop screen: the whole original dimmed, the kept square bright. Opens on the current crop
private struct PhotoCropper: View {

    @Binding private var isPresented: Bool //The cover's flag: cleared, unanimated, once the screen has slid away
    private let source: PhotoSource
    private let onCrop: (UIImage, CGRect) -> Void

    @State private var zoom: CGFloat //1 = the largest square
    @State private var center: CGPoint //Photo point under the square's centre, in 0...1
    @State private var lastDrag = CGSize.zero
    @State private var lastPinch: CGFloat = 1
    @State private var isLeaving = false //The screen is sliding away; its cover follows

    init(isPresented: Binding<Bool>, source: PhotoSource, onCrop: @escaping (UIImage, CGRect) -> Void) {
        _isPresented = isPresented
        self.source = source
        self.onCrop = onCrop
        let size = source.original.size
        let crop = source.crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        _zoom = State(initialValue: max(1, min(size.width, size.height) / (crop.width * size.width)))
        _center = State(initialValue: CGPoint(x: crop.midX, y: crop.midY))
    }

    //One reader claims the full screen and never moves; everything slides inside it, as one piece. Nothing in there
    //ignores the safe area, or the slide would move it off the edges it stretches to and SwiftUI would lay it out again
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) - Spacing.margin * 2
            let shown = CGSize(width: side / crop.width, height: side / crop.height)
            let photo = Image(uiImage: source.original)
                .resizable()
                .frame(width: shown.width, height: shown.height)
                .offset(x: (0.5 - center.x) * shown.width, y: (0.5 - center.y) * shown.height)

            ZStack(alignment: .top) {
                Color.black

                ZStack {
                    photo.opacity(0.5)
                    photo.mask { Rectangle().frame(width: side, height: side) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(drag(shown).simultaneously(with: pinch))

                buttons
                    .padding(.top, Self.topInset + Self.topInset)
            }
            .offset(y: isLeaving ? geo.size.height : 0)
        }
        .ignoresSafeArea()
        .allowsHitTesting(!isLeaving)
        .presentationBackground(.clear) //The cover draws nothing itself, so the editor shows behind the slide
    }

    //Where the buttons start: the window's top inset. Not the cover's own safe area, which isn't settled until its
    //opening transition completes (see MapSheetFlight) and put them at a different height from one opening to the next
    private static var topInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }

    private var buttons: some View {
        HStack {
            cropButton("Cancel") { close() }
            Spacer()
            cropButton("Done") { onCrop(croppedPhoto(), crop); close() }
        }
        .font(.body(16, .bold))
        .tint(.white)
    }

    //iOS 26: a glass capsule, pinned dark so it reads on the black screen. Its centre sits where the plain label's
    //did (12 inside the capsule + 4 outside = the old 16). Earlier: the plain white label
    @ViewBuilder
    private func cropButton(_ title: String, action: @escaping () -> Void) -> some View {
        if #available(iOS 26.0, *) {
            ScoopButton(style: .glass, shape: .capsule) {
                action()
            } label: {
                Text(title)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.sm)
            }
            .environment(\.colorScheme, .dark)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.xxs)
        } else {
            Button(action: action) { Text(title).padding(Spacing.md) }
        }
    }

    //The system's slide down can't be re-timed. So the screen slides itself away, and the cover leaves after it,
    //unanimated, once the slide has fully finished
    private func close() {
        withAnimation(.dismiss, completionCriteria: .removed) {
            isLeaving = true
        } completion: {
            withTransaction(Self.instant) { isPresented = false }
        }
    }

    private static var instant: Transaction {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return transaction
    }

    private func drag(_ shown: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let x = (value.translation.width - lastDrag.width) / shown.width
                let y = (value.translation.height - lastDrag.height) / shown.height
                lastDrag = value.translation
                show(zoom: zoom, center: CGPoint(x: center.x - x, y: center.y - y))
            }
            .onEnded { _ in lastDrag = .zero }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                show(zoom: zoom * value.magnification / lastPinch, center: center)
                lastPinch = value.magnification
            }
            .onEnded { _ in lastPinch = 1 }
    }

    //Clamped, so the square stays on the photo
    private func show(zoom newZoom: CGFloat, center point: CGPoint) {
        let z = min(max(newZoom, 1), 6)
        let size = span(z)
        zoom = z
        center = CGPoint(x: min(max(point.x, size.width / 2), 1 - size.width / 2),
                         y: min(max(point.y, size.height / 2), 1 - size.height / 2))
    }

    //The square's share of each side of the photo
    private func span(_ zoom: CGFloat) -> CGSize {
        let photo = source.original.size
        let short = min(photo.width, photo.height)
        return CGSize(width: short / (zoom * photo.width), height: short / (zoom * photo.height))
    }

    private var crop: CGRect {
        let size = span(zoom)
        return CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    private func croppedPhoto() -> UIImage {
        let photo = source.original
        let rect = crop
        let width = photo.size.width * photo.scale, height = photo.size.height * photo.scale
        let k = min(1, 2048 / (rect.width * width)) //At most 2048 pixels a side
        let side = rect.width * width * k
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            photo.draw(in: CGRect(x: -rect.minX * width * k, y: -rect.minY * height * k, width: width * k, height: height * k))
        }
    }
}
