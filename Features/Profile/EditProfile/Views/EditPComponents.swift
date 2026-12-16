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
struct ListItem: View {

    @Environment(\.openEditor) private var openEditor //The route pushed over the list, if any

    let title: String
    
    var subHeading: String? = nil
    
    var response: [String]
        
    let value: EditProfileRoute
    @Binding var pressedRow: EditProfileRoute? //The section's row under the finger: its neighbours' dividers answer to it too
    var shorterAnswers: [String] = [] //Tried in turn when the answer is too long for its line (Media: fewer titles and a count)
    var below: EditProfileRoute? = nil //The next row in the section, with a divider between the two; nil for the last
    var vices: VicesRow? = nil //Vices: the four icons stand in for the answer text
    var highlightInset: CGFloat = 0 //Holds the highlight off the white box's edge, in a section with no padding at its ends

    var isEmpty: Bool { response.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    
    var hasSubHeading: Bool { subHeading?.isEmpty == false }

    var answer: String { isEmpty ? "Add" : response.joined(separator: ", ") }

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
                            ForEach([answer] + shorterAnswers, id: \.self) { text in
                                Text(text)
                                    .font(.body(15))
                                    .lineLimit(1) //One line, then "…"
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
        .background { highlight }
        .overlay(alignment: .bottom) { divider }
        .editProfileRow()
        .listRowBackground(Color.white) //Silences the List's own square gray
    }

    //A card shrinks, a row lights up: from touch-down, and for as long as its editor is open
    private func isLit(_ row: EditProfileRoute?) -> Bool {
        row != nil && (row == pressedRow || row == openEditor)
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: CornerRadius.lg)
            .fill(Color.fillGray)
            .opacity(isLit(value) ? 1 : 0)
            .modifier(RowLightFade(isLit: isLit(value), pressedRow: pressedRow, openEditor: openEditor))
            .padding(.horizontal, Spacing.xxs - Spacing.lg) //Geometry: out past the row's insets, to 4pt inside the white box
            .padding(.vertical, highlightInset - editProfileRowInset) //Geometry: out to the row's edges, so the words stay centred in it
            .background {
                RowPressReader { isPressed in
                    if isPressed { pressedRow = value } else if pressedRow == value { pressedRow = nil }
                }
            }
            .accessibilityHidden(true)
    }

    //Out of the way while the row on either side of it is lit
    @ViewBuilder
    private var divider: some View {
        if below != nil {
            let isHidden = isLit(value) || isLit(below)
            Rectangle()
                .fill(Color.border)
                .frame(height: 0.5)
                .opacity(isHidden ? 0 : 1)
                .modifier(RowLightFade(isLit: isHidden, pressedRow: pressedRow, openEditor: openEditor))
                .offset(y: editProfileRowInset) //Geometry: rides the bottom inset down onto the row's edge
        }
    }
}

extension EnvironmentValues {
    @Entry var openEditor: EditProfileRoute? = nil
}

//A row lights at once. It goes out softly after a press, and slowly on the way back from its editor, to still be seen as the list slides in
private struct RowLightFade: ViewModifier {
    let isLit: Bool
    let pressedRow: EditProfileRoute?
    let openEditor: EditProfileRoute?

    func body(content: Content) -> some View {
        content
            .animation(isLit ? nil : .transition, value: pressedRow)
            .animation(isLit ? nil : .dissolve, value: openEditor)
    }
}

//Reports when the List presses the row it sits in. It only watches the cell: a gesture on the row would stop it pushing
private struct RowPressReader: UIViewRepresentable {

    let onChange: (Bool) -> Void

    final class ReaderView: UIView {
        var onChange: (Bool) -> Void = { _ in }
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard window != nil else { return onChange(false) } //Taken away mid-press: nothing is left to say it ended
            var view = superview
            while let current = view, !(current is UICollectionViewCell) { view = current.superview }
            guard let cell = view as? UICollectionViewCell else { return }
            observation = cell.observe(\.isHighlighted) { [weak self] cell, _ in
                MainActor.assumeIsolated { self?.onChange(cell.isHighlighted) }
            }
        }
    }

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }
}

private let editProfileRowInset: CGFloat = Spacing.md + 3 //A row's words to its top and bottom edges

extension View {

    func editProfileRow(top: CGFloat? = nil, bottom: CGFloat? = nil) -> some View {
        listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top ?? editProfileRowInset, leading: Spacing.lg,
                                      bottom: bottom ?? editProfileRowInset, trailing: Spacing.lg))
    }

    func editorLink(_ route: EditProfileRoute) -> some View {
        background { NavigationLink(value: route) { EmptyView() }.opacity(0) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .listRowBackground(Color.white)
    }
}


