//
//  EditMyMedia.swift
//  Scoop
//
//  Created by Art Ostin on 10/07/2025.
//

import SwiftUI

enum MediaField: String, CaseIterable, Hashable, Identifiable {
    case movie, song, book
    var id: Self { self }
    
    var title: String { rawValue.capitalized }
    
    var placeholder: String {
        switch self {
        case .movie: "E.g. La Haine"
        case .song:  "E.g. Burial - Comafields"
        case .book:  "E.g. Candide - Voltaire"
        }
    }
}


struct EditMyMedia: View {
    
    //Injected
    @Bindable var vm: EditProfileViewModel

    //Local view state
    @State private var selection: MediaField? = .movie
    @State private var selectedValues: [MediaField: String]
    @State private var focus = MediaField.movie //Whose keyboard it is. Not @FocusState: the fields are UIKit's, see KeyboardPushField
    @Namespace private var tabNamespace


    init(vm: EditProfileViewModel) {
        self.vm = vm
        _selectedValues = .init(wrappedValue: [ //Here, not as the screen appears: the keyboard is up for the first by then
            .movie: vm.draft.favouriteMovie ?? "",
            .song:  vm.draft.favouriteSong  ?? "",
            .book:  vm.draft.favouriteBook  ?? ""
        ])
    }

    //Writes through to the draft as it goes, so only the edited field is ever set
    private func binding(for field: MediaField) -> Binding<String> {
        .init(
            get: { selectedValues[field, default: ""] },
            set: { new in
                selectedValues[field] = new
                store(new, in: field)
            }
        )
    }

    private func stored(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        HorizontalScrollView(progress: .constant(0)) {
            ForEach(MediaField.allCases) { field in
                page(for: field)
            }
        }
        .scrollPosition(id: $selection)
        .onScrollPhaseChange { _, phase in if phase == .idle { focusSettledPage() } }
        .scrollDismissesKeyboard(.never) //Pins the mapping across OS versions: the SDK's prose and its behaviour disagree on the default
        .safeAreaInset(edge: .bottom) {selectionMenu}
        .background(Color.appCanvas.ignoresSafeArea()) //Behind the keyboard too
    }
}

//Tab bar
extension EditMyMedia {

    private var selectionMenu: some View {
        CustomScrollTab(height: 20) {
            HStack(spacing: Spacing.xxxl) {
                ForEach(MediaField.allCases) { field in
                    text(field)
                }
            }
            .animation(.toggle, value: selection)
        }
        .padding(.horizontal, Spacing.margin)
    }
    
    private func text(_ field: MediaField) -> some View {
        let isSelected = field == selection
        return Text(field.title)
            .font(.body(17, .bold))
            .foregroundStyle(isSelected ? .accent : .textPrimary)
            .contentShape(Rectangle())
            .shrinkPress { withAnimation(.move) { selection = field } }
            .overlay(alignment: .bottom) { if isSelected { underLine } }
    }
    
    private var underLine: some View {
        Capsule()
            .frame(width: 50, height: 3)
            .offset(y: 8)
            .matchedGeometryEffect(id: "tabUnderline", in: tabNamespace)
            .foregroundStyle(.accent)
    }
}

//Pages
extension EditMyMedia {
    private func page(for field: MediaField) -> some View {
        VStack(alignment: .leading, spacing: Spacing.titleGap) {
            Text("Favourite \(field.title)")
                .font(.title())
            
            UnderlinedTextField(text: binding(for: field), placeholder: field.placeholder, arrivesWithKeyboard: true, takesFocus: focus == field)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, Spacing.clearance)
        .padding(.horizontal, Spacing.xl)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .containerRelativeFrame(.horizontal)
    }
}

//Functions required
extension EditMyMedia {
    
    //Moves the keyboard to the page the pager has come to rest on: called at scroll phase .idle, never
    //from `selection`, which changes hands half-way through a flight — a focus change there stalls the
    //main thread mid-swipe. Handed straight from field to field, so the keyboard never drops.
    private func focusSettledPage() {
        guard let selection, focus != selection else { return }
        focus = selection
    }
    
    private func store(_ text: String, in field: MediaField) {
        switch field {
        case .movie: vm.set(.favouriteMovie, \.favouriteMovie, to: stored(text))
        case .song:  vm.set(.favouriteSong,  \.favouriteSong,  to: stored(text))
        case .book:  vm.set(.favouriteBook,  \.favouriteBook,  to: stored(text))
        }
    }
}
