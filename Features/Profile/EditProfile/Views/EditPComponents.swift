//
//  ViewProfileButton.swift
//  Scoop
//
//  Created by Art Ostin on 12/07/2025.
//

import SwiftUI

//The Overlay button to toggle between editing the profile and viewing the profile
struct ViewAndEditProfileToggle: View {
    @Binding var isEdit: Bool

    private let textShift: CGFloat = 7.5
    private let arrowShift: CGFloat = 20

    var body: some View {

        ScoopButton(style: .tinted(.textAccent, shadow: .button),
                    shape: .capsule, press: .grow, nativeGlassPress: true) {
            withAnimation(.transition) { isEdit.toggle() }
        } label: {
            ZStack {
                ZStack { //Stable slot: the words swap inside it, the slot itself slides
                    Text(isEdit ? "View" : "Edit")
                        .font(.body(14, .bold))
                        .transition(.blurReplace)
                        .id(isEdit)
                }
                .offset(x: isEdit ? textShift : -textShift)

                //One chevron for both states: turned 180° it *is* chevron.left.
                Image(systemName: "chevron.right")
                    .font(.body(12, .bold))
                    .rotationEffect(.degrees(isEdit ? 180 : 0))
                    .offset(x: isEdit ? -arrowShift : arrowShift, y: -1) //Geometry: -1 optical nudge onto the text
                    .animation(.move, value: isEdit)
            }
            .frame(width: 75, height: 35)
        }
        .padding(.bottom, 48)
    }
}


//The List Item in the lists
struct ListItem<Value: Hashable>: View {
    
    let title: String
    
    var subHeading: String? = nil
    
    var response: [String]
        
    let value: Value
    var wraps = false //Too long for one line: steps down to the small italic and wraps onto two (Media)
    var showsDivider = true //Off for the last row in a section
    var vices: VicesRow? = nil //Vices: the four icons stand in for the answer text

    var isEmpty: Bool { response.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    
    //Every year picked reads as "All" — a set, since picks append in tap order
    var writeAll: Bool { Set(response) == Set(OptionField.year.options) }
    
    var hasSubHeading: Bool { subHeading?.isEmpty == false }

    var answer: String { isEmpty ? "Add" : (writeAll ? "All" : response.joined(separator: ", ")) }

    var body: some View {
        NavigationLink(value: value) {
            HStack {
                Text(title)
                    .font(.body(.medium))
                    .foregroundStyle(Color.textPrimary)

                Spacer(minLength: 16)

                if let vices {
                    vices
                        .frame(height: 0) //Like the text answer, never sets the row's height
                } else {
                    VStack(alignment: .trailing, spacing: Spacing.hairline) {
                        ViewThatFits(in: .horizontal) { //The first that fits the width; the last one regardless
                            Text(answer)
                                .font(.body(15))
                                .lineLimit(1) //One line, then "…"

                            if wraps {
                                Text(answer)
                                    .font(.body(13, .regularItalic))
                                    .lineLimit(2) //Two lines, then "…"
                            }
                        }
                        .foregroundStyle(isEmpty ? Color.textPlaceholder : Color.textTertiary)
                        .multilineTextAlignment(.trailing)

                        if hasSubHeading, let subHeading {
                            Text(subHeading)
                                .font(.body(12, .regularItalic))
                                .foregroundStyle(Color.textTertiary)
                                .lineLimit(1) //One line, then "…"
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true) //Lays out at its natural height…
                    .frame(height: 0)
                }
            }
        }
        .editProfileRow(showsDivider: showsDivider)
    }
}



extension View {

    func editProfileRow(top: CGFloat? = nil, bottom: CGFloat? = nil, showsDivider: Bool = false) -> some View {
        let bottomInset = bottom ?? (Spacing.md + 3)
        return overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color.border)
                    .frame(height: 0.5)
                    .offset(y: bottomInset) //Geometry: rides the bottom inset down onto the row's edge
            }
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: top ?? (Spacing.md + 3), leading: Spacing.lg,
                                  bottom: bottomInset, trailing: Spacing.lg))
    }

    func editorLink(_ route: EditProfileRoute) -> some View {
        background { NavigationLink(value: route) { EmptyView() }.opacity(0) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .listRowBackground(Color.white)
    }
}


