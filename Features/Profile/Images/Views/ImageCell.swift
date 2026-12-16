//
//  EditPhotoCell2.swift
//  Scoop
//
//  Created by Art Ostin on 31/10/2025.
//

import SwiftUI

struct ImageCell: View {
    let image: UIImage //The onboarding grid's photo, a square as wide as its column; the profile grid draws its own ProfilePhoto, so its badge can hide in flight
    var showsBadge = true //Off in the grid itself, where the zoom draws the badge and can fade it out in flight

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: CornerRadius.smallImage))
            .overlay(alignment: .topTrailing) {
                if showsBadge {
                    ImageEditButton()
                        .padding(Spacing.xxs)
                }
            }
            .contentShape(Rectangle())
    }
}

/// One cell of the profile photo grid: a near-square fill crop, sized by whatever
/// width the grid column offers. It is a zoom-morph SOURCE, so it carries no
/// chrome of its own — the edit badge rides above it as card overlay, where the
/// flight can fade it out instead of flying it.
struct ProfilePhoto: View {
    static let aspectRatio: CGFloat = 1/1.02

    let image: UIImage
    //Per corner, so a cell on the grid's edge can round the corner it presents to the card harder than its inward ones
    var corners = CornerRadius.uniform(CornerRadius.smallImage)

    var body: some View {
        Color.clear
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadii: corners))
    }
}

struct OnboardingPhotoCell: View {

    static let pressScale: CGFloat = 0.92 //A photo's press depth, as in Edit Profile; a held photo lifts out of however far the press has got

    //Injected
    let index: Int //The photo's tile: which photo it is, not where it sits in the grid
    let image: UIImage?
    let source: PhotoSource? //The original behind an edited photo
    let isLoading: Bool //A pick has claimed this cell and is still loading
    let onAdd: () -> Void //Opens the grid's one picker from this cell, which can fill several at once
    let onSave: (ImageSlot) -> Void

    var body: some View {
        if let image {
            photoCell(image)
        } else {
            emptyTile
        }
    }
}

extension OnboardingPhotoCell {
    //Opens and closes exactly as a photo in Edit Profile does: the same zoom, with the same options
    private func photoCell(_ image: UIImage) -> some View {
        ImageCell(image: image, showsBadge: false)
            .zoomTransition(
                images: [image],
                showsCardShadow: false,
                cornerRadii: CornerRadius.uniform(CornerRadius.smallImage),
                pressScale: Self.pressScale,
                windDismiss: true,
                squeezeLanding: true
            ) {
                ImageEditButton()
                    .padding(Spacing.xxs)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            } content: {
                ProfileImageEditor(importedImage: ImageSlot(index: index, image: image, source: source), onSave: onSave)
            }
    }

    //One cream square for the empty and the loading cell, so only its middle changes before the photo lands
    private var emptyTile: some View {
        RoundedRectangle(cornerRadius: CornerRadius.smallImage)
            .fill(Color.fillCream)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if isLoading {
                    ProgressView()
                } else {
                    Image("ImageIcon", label: Text("Add photo"))
                        .renderingMode(.template) //The asset is drawn in the accent
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .shrinkPress(action: onAdd)
            .allowsHitTesting(!isLoading) //Not .disabled, which would dim the tile
    }
}

struct ImageEditButton: View {

    var body: some View {
        Image("PhotoChangeBadge3D")
            .resizable()
            .renderingMode(.original)
            .interpolation(.high)
            .scaledToFit()
            .frame(width: 28, height: 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .scaleEffect(0.6, anchor: .trailing)
            .offset(y: -2)
    }
}
