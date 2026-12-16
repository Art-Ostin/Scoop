//
//  EditNationalityNew.swift
//  Scoop
//
//  Created by Art Ostin on 28/07/2025.

import SwiftUI
import FirebaseFirestore

struct OnboardingNationality: View {
    //Injected
    @Bindable var vm: OnboardingViewModel

    //Local view state
    @State private var countriesSelected: [String]
    @State private var asksForCountry = false //Next was tapped with nothing picked

    init(vm: OnboardingViewModel) {
        self.vm = vm
        _countriesSelected = State(initialValue: vm.draftProfile?.nationality ?? []) //Not in onAppear: flags added mid-slide don't move with the screen
    }

    var body: some View {
        GenericNationality(countriesSelected: $countriesSelected, warning: warning) {
            countriesSelected.toggle($0, limit: 3)
        }
        .nextButton(isValid: countriesSelected.count > 0, padding: 140, isRefusing: $asksForCountry) {
            vm.saveAndNextStep(kp: \.nationality, to: countriesSelected)
        }
        .ignoresSafeArea(.keyboard) //Back from Hometown, its keyboard is still up: the alphabet and Next keep their place as it drops
        .onAppear { InstantKeyboard.dismiss() } //Left alone, Hometown's field holds the keyboard until it has slid off
    }

    //Gone with the first pick, without waiting out its time
    private var warning: String? {
        asksForCountry && countriesSelected.isEmpty ? "Please select at least one country" : nil
    }
}

//Powerful new way of doing arrays: I update a local copy, then assign it on dismiss. It is
struct EditNationality: View {
    let vm: EditProfileViewModel
    @State private var countriesSelected: [String]
    @State private var showEmptyAlert: Bool = false
    
    init(vm: EditProfileViewModel) {
        self.vm = vm
        _countriesSelected = .init(initialValue: vm.draft.nationality)
    }
    
    var body: some View {
        GenericNationality(countriesSelected: $countriesSelected) { countriesSelected.toggle($0, limit: 3)}
         .checkBeforePop(invalid: countriesSelected.isEmpty, triggerAlert: $showEmptyAlert) { commit() } // ← was .commitBeforePop
         .onDisappear { commit() }
         .customAlertCard(                                             // ← add
             isPresented: $showEmptyAlert,
             title: "Error",
             message: "Please select at least 1 nationality",
             onOK: { showEmptyAlert.toggle() }
         )
    }

    private func commit() {
        guard countriesSelected != vm.draft.nationality else { return }
        vm.set(.nationality, \.nationality, to: countriesSelected)
    }
}

struct GenericNationality: View {
    //Injected
    @Binding var countriesSelected: [String]
    var warning: String? = nil //The title's subtitle
    let onCountryTap: (String) -> ()

    //Local view state
    @State private var scrollPosition: String? = "A"
    @State private var brake = ScrollBrake()
    @State private var letterShakes: [String: Bool] = [:] //Toggled per letter: a tap on a letter with no countries
    @Namespace private var alphabetUnderline
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Spacing.sm), count: 4)
    private let alphabetColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 13) //Geometry: 13-column strip pitch
    private let countries = CountryDataServices.shared.allCountries
    var availableLetters: Set<String> {
        Set(countries.map { String($0.name.prefix(1)) })
    }
    var groupedCountries: [(letter: String, countries: [CountryData])] {
        let groups = Dictionary(grouping: countries, by: { String($0.name.prefix(1)) })
        let sortedKeys = groups.keys.sorted()
        return sortedKeys.map { key in
            (key, groups[key]!.sorted { $0.name < $1.name })
        }
    }
    
    var body: some View {
            VStack(spacing: 0) {
                ScrollTitle(selectedCount: countriesSelected.count, totalCount: 3, title: "Nationality", warning: warning)
                    .padding(.horizontal, 6)
                selectedCountries
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                nationalitiesView
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, Spacing.md)
            .background(Color.appCanvas)
            .overlay {alphabet}
    }
}

extension GenericNationality {
    
    private var selectedCountries: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(countriesSelected, id: \.self) {country in
                Text(country)
                    .font(.body(32))
                    .overlay(alignment: .topTrailing) {
                        CircleIcon("xmark")
                            .offset(x: 6, y: -2)
                    }
                    .padding()
                    .contentShape(Rectangle())
                    .shrinkPress {withAnimation(.toggle) {onCountryTap(country)} }
            }
            Spacer()
        }
        .frame(height: 35)
        .padding(.top, Spacing.sm)
    }
    

    private var alphabet: some View {
        CustomScrollTab(height: 60) {
            LazyVGrid(columns: alphabetColumns, spacing: 18) {
                ForEach(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ"), id: \.self) { char in
                    Text(String(char))
                        .font(.title(20, .semibold))
                        .foregroundStyle(letterColor(String(char)))
                        .overlay(alignment: .bottom) {
                            if scrollPosition == String(char) {
                                Capsule()
                                    .fill(Color.textAccent)
                                    .frame(width: 16, height: 2)
                                    .offset(y: 2)
                                    .matchedGeometryEffect(id: "underline", in: alphabetUnderline)
                            }
                        }
                        .showShakeAnimation(bool: letterShakes[String(char), default: false])
                        .sensoryFeedback(.warning, trigger: letterShakes[String(char), default: false])
                        .shrinkPress {
                            guard availableLetters.contains(String(char)) else {
                                letterShakes[String(char), default: false].toggle() //No countries under it: shake instead of jumping
                                return
                            }
                            brake.stop() //A fling still coasting would win over the jump
                            withAnimation(.move) { scrollPosition = String(char) }
                        }
                }
            }
            .padding(.vertical, 24)
        }
        .animation(.toggle, value: scrollPosition)
    }

    private func letterColor(_ letter: String) -> Color {
        guard availableLetters.contains(letter) else { return .textPlaceholder }
        return scrollPosition == letter ? .textAccent : .textPrimary
    }
    
    @ViewBuilder
    private var nationalitiesView: some View {
        let letterHeadroom = Spacing.sm //Geometry: a jump parks the section's top on the 16pt top margin; 12 more puts the letter's cap top at 36 (SF Pro Rounded 32 draws its caps 8pt below the line top)
        ScrollView {
            VStack(spacing: Spacing.xxl - letterHeadroom) { //Geometry: each section's headroom is part of the gap, so it still reads as xxl
                LazyVGrid(columns: columns, spacing: Spacing.xl) {
                    ForEach(CountryDataServices.shared.popularCountries) { country in
                        FlagItem(country: country, countriesSelected: $countriesSelected, onCountryTap: onCountryTap)
                            .padding(.top, 3.5)
                    }
                }
                
                ForEach(groupedCountries, id: \.letter) {group in
                    VStack(spacing: Spacing.lg) {
                        Text(group.letter)
                            .font(.title(32, .medium))
                            .padding(.horizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(group.letter)
                            .offset(x: 16)
                        
                        LazyVGrid(columns: columns, spacing: Spacing.xl) {
                            ForEach(group.countries) { country in
                                FlagItem(country: country, countriesSelected: $countriesSelected, onCountryTap: onCountryTap)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.top, letterHeadroom)
                }
            }
            .padding(.bottom, 200) //Geometry: lets the last letter group scroll up to the anchor
            .background(ScrollBrake.Marker(brake: brake))
        }
        .contentMargins(.top, Spacing.md, for: .scrollContent)
        .scrollPosition(id: $scrollPosition, anchor: .top) //.top: a jump lines up the whole section (its ForEach id is the letter), so a lower anchor lands tall sections higher
        .frame(maxHeight: .infinity, alignment: .top)
        .customScrollFade(height: 30, showFade: true)
    }
    
}

private struct FlagItem: View {
    let country: CountryData
    @Binding var countriesSelected: [String]
    let onCountryTap: (String) -> Void

    @State private var shake = false
    @State private var flashMax = false

    private var isSelected: Bool { countriesSelected.contains(country.flag) }

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Text(country.flag)
                .font(.system(size: 24))
                .padding(Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.sm)
                        .stroke(Color.border, lineWidth: 1)
                        .fill(isSelected ? Color.blue : Color.clear)
                )
                .overlay(alignment: .topTrailing) {
                    CircleIcon(isSelected ? "minus" : "plus")
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp))) //Apple's morph where the pair has one; otherwise the old symbol scales down as the new scales up
                        .offset(x: 3, y: -3)
                }
                .showShakeAnimation(bool: shake)
                .sensoryFeedback(.warning, trigger: shake)

            ZStack(alignment: .top) {
                Text(country.name)
                    .font(.body(12, .medium))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity) //The column's full width. Hugging the name, this box could land a pixel narrower than the name and force an ellipsis
                    .hidden()
                
                if flashMax {
                    Text("max 3")
                        .font(.body(12, .bold))
                        .foregroundStyle(.accent)
                        .transition(.blurReplace)
                } else {
                    Text(country.name)
                        .font(.body(12, .medium))
                        .multilineTextAlignment(.center)
                        .transition(.blurReplace)
                }
            }
        }
        .offset(y: country.name.count > 15 ? 5 : 0)
        .animation(.transition, value: flashMax)
        .shrinkPress {
            withAnimation(.toggle) {
                if countriesSelected.contains(country.flag) {
                    countriesSelected.removeAll { $0 == country.flag }
                } else if countriesSelected.count >= 3 {
                    shake.toggle()
                    flashMax = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1))
                        flashMax = false
                    }
                } else {
                    onCountryTap(country.flag)
                }
            }
        }
    }
}

func CircleIcon (_ image: String, _ fontSize: CGFloat = 8) -> some View {
    ZStack {
        Circle()
            .stroke(Color.border, lineWidth: 1)
            .background(Circle().fill(Color.white))
            .frame(width: 16, height: 16)
        Image(systemName: image)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(Color.textPrimary)
    }
}


struct scrollFader: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color.appCanvas, Color.clear], startPoint: .top, endPoint: .bottom
                )
            )
            .frame(height: 48)
            .frame(maxWidth: .infinity)
            .padding(.top, 60) //Geometry: positions the fade just below the header
    }
}

struct ScrollTitle: View {
    let selectedCount: Int
    let totalCount: Int
    let title: String
    var warning: String? = nil //The subtitle, while there is one
    
    var body: some View {
        
        HStack(alignment: .bottom) {
            Text(title)
                .font(.title(32, .bold))
                .kerning(title == "Nationality" ? 1 : 0)
                .overlay(alignment: .bottomLeading) { subtitle }
                .offset(y: 6)
            
            Text("\(selectedCount)/\(totalCount)")
                .font(.title(12))
            
            Spacer()
            
            if title != "Nationality" && selectedCount < 6 {
                Text("Choose at least 6")
                    .font(.body(14, .medium))
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .padding(.horizontal)
    }

    //Hung under the title and taking no height: it comes and goes over the empty picks row, and nothing below it moves
    private var subtitle: some View {
        ZStack(alignment: .topLeading) {
            if let warning {
                Text(warning)
                    .font(.body(13, .medium))
                    .foregroundStyle(Color.textAccent)
                    .transition(.blurReplace)
            }
        }
        .fixedSize()
        .padding(.top, Spacing.xs)
        .frame(height: 0, alignment: .top) //No height at the title's bottom edge, so the line starts there and runs down from it
        .animation(.transition, value: warning)
    }
}

struct CustomScrollTab<Content: View>: View {

    private let height: CGFloat
    private let content: Content

    init(height: CGFloat, @ViewBuilder content: () -> Content) {
        self.height = height
        self.content = content()
    }
    var body: some View {
        content
            .padding(.horizontal)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .padding(.vertical, Spacing.md)
            .font(.body(16, .bold))
            .glassRectangle(radius: 28)
            .shadow(.floating)
            .contentShape(Rectangle())
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.sm)
    }
}


extension Array where Element == String {
    mutating func toggle(_ s: String, limit: Int? = nil) {
        if let i = firstIndex(of: s) { remove(at: i) }
        else if limit.map({ count < $0 }) ?? true { append(s) }
    }
}

extension View {
    @ViewBuilder
    func glassRectangle(radius: CGFloat = CornerRadius.alert) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(in: .rect(cornerRadius: radius))
        } else {
            self
        }
    }
}

///On iOS 26 a `scrollPosition` write made mid-fling loses to the momentum, which keeps coasting and writes
///its own position back over the letter. Stopping the fling first makes the jump behave like a tap at rest
@MainActor
private final class ScrollBrake {
    weak var scrollView: UIScrollView?

    func stop() {
        guard let scrollView, scrollView.isDecelerating else { return }
        scrollView.setContentOffset(scrollView.contentOffset, animated: false) //UIKit's way to end a fling
    }

    ///Sits in the scroll's content so it can walk up to the UIScrollView SwiftUI built
    struct Marker: UIViewRepresentable {
        let brake: ScrollBrake

        final class MarkerView: UIView {
            var brake: ScrollBrake?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                var view = superview
                while let current = view, !(current is UIScrollView) { view = current.superview }
                brake?.scrollView = view as? UIScrollView
            }
        }

        func makeUIView(context: Context) -> MarkerView {
            let view = MarkerView()
            view.isUserInteractionEnabled = false
            view.brake = brake
            return view
        }

        func updateUIView(_ uiView: MarkerView, context: Context) {}
    }
}

