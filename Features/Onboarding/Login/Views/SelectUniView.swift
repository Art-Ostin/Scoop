//
//  SelectUniView.swift
//  Scoop
//
//  Created by Art Ostin on 14/12/2026.
//

import SwiftUI

//The university picker, laid out as `SelectPrompt` is: the bar drawn by hand over a list of rows
struct SelectUniView: View {

    //Injected
    @Binding var selectedUni: String

    //Local view state
    @State private var selectionTick = 0 //Bumps once per new choice, so only a changed university clicks
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 0) {
            header
            list
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appCanvas)
        .ignoresSafeArea() //The header places itself under the window's top inset, as SelectPrompt's does
        .sensoryFeedback(.selection, trigger: selectionTick) //The light tick the app's other selections give
    }
}

//The screen
extension SelectUniView {

    //SelectPrompt's bar, on the same measures: the dismiss button's row, the title 16 below it, the content 8 under that
    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            DismissButton(type: .cross, wearsToolbarGlyph: true)
                .frame(maxWidth: .infinity, alignment: .trailing)

            Text("Choose your University")
                .font(.title())
        }
        .padding(.top, Self.topInset)
        .padding(.horizontal, Spacing.md)
        .padding(.bottom, Spacing.xs)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                ForEach(University.all, id: \.self) { university in
                    PromptRow(text: university.name, isSelected: selectedUni == university.name) { onUniTap(university) }
                }
            }
            .padding(.top, Spacing.xxl)
            .padding(.leading, Spacing.margin)
            .padding(.bottom, Spacing.xxl) //Clear of the home indicator: the screen has no safe area to do it
            .instantPressDelivery() //Inside a scroll the rows' press would otherwise land ~150ms late
        }
        .scrollIndicators(.hidden)
        .customScrollFade(height: Spacing.lg, edge: .top, curve: .even) //Rows scrolled up dissolve under the header
    }

    //The window's top inset, the measure SelectPrompt's bar hangs from
    private static var topInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }

    //The standing choice writes nothing, and gives no click
    private func onUniTap(_ university: University) {
        guard university.name != selectedUni else { return }
        selectedUni = university.name
        selectionTick += 1
        dismiss()
    }
}
