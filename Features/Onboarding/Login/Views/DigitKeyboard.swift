//
//  DigitKeyboard.swift
//  Scoop
//
//  Created by Art Ostin on 14/12/2026.
//

import SwiftUI

//The app's own number pad: 1–9, then 0 and delete, bare figures on the screen's own canvas. It types
//straight into the bound string, so the screen that hosts it needs no hidden field and no system keyboard.
//A measured replication of Revolut's keypad (iPhone 16 Pro, 3x): the sizes here are read off it, not off the scale
struct DigitKeyboard: View {

    //Injected
    @Binding var text: String
    var maxLength: Int? = nil //Digits past this are refused: the code's six
    var accepts: (String) -> Bool = { _ in true } //Asked of the text each digit would make: a digit it turns down is grayed out

    //Local view state
    @State private var deleteIsDown = false
    @State private var heldDeleted = false //This hold has already deleted: the release that ends it deletes nothing more

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { key($0) }
                }
            }
        }
        .padding(.horizontal, Spacing.gutter)
    }
}

// The keys
extension DigitKeyboard {

    fileprivate static let keyHeight: CGFloat = 60 //Geometry: the row pitch
    fileprivate static let pressDiameter: CGFloat = 76 //Geometry: the pressed circle, wider than its row: it overhangs the rows above and below by 8pt
    private static let digitSize: CGFloat = 29 //Geometry: SF at the size whose figures stand 20.4pt tall
    private static let digitInkHeight = UIFont.numeral(digitSize, .semibold).capHeight

    private enum Key: Hashable {
        case digit(Int), blank, delete
    }

    private static let rows: [[Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.blank, .digit(0), .delete] //The blank holds the column, so 0 stays under 8
    ]

    @ViewBuilder
    private func key(_ key: Key) -> some View {
        switch key {
        case .digit(let digit):
            Button { insert(digit) } label: {
                Text(verbatim: String(digit))
                    .font(.numeral(Self.digitSize, .semibold))
                    .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - Self.digitInkHeight / 2 } //The figure's ink, not its line box, sits on the key's centre
                    .frame(height: Self.keyHeight)
            }
            .buttonStyle(DigitKeyStyle(isLit: accepts(text + String(digit)))) //Never .disabled: typed fast, a digit goes down before the one ahead of it lifts and lights it
        case .delete:
            Button { if !heldDeleted { deleteLast() } } label: {
                DeleteGlyph()
                    .frame(width: DeleteGlyph.size.width, height: DeleteGlyph.size.height)
            }
            .buttonStyle(DigitKeyStyle { deleteIsDown = $0 })
            .task(id: deleteIsDown) { await repeatDelete() }
            .accessibilityLabel("Delete")
        case .blank:
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: Self.keyHeight)
        }
    }
}

// Typing
extension DigitKeyboard {

    private func insert(_ digit: Int) {
        if let maxLength, text.count >= maxLength { return }
        guard accepts(text + String(digit)) else { return } //Asked as the finger lifts, when every digit ahead of this one is in
        text.append(String(digit))
    }

    private func deleteLast() {
        guard !text.isEmpty else { return }
        text.removeLast()
    }

    private static let holdDelay = Duration.milliseconds(300) //Delete held this long starts to repeat
    private static let repeatInterval = Duration.milliseconds(50) //and then takes a figure this often: 20 a second. SwiftUI's own buttonRepeatBehavior waits 400 and takes one every 75

    //Runs while delete is down. A tap lifts inside the delay, and the button's own action deletes its one figure
    private func repeatDelete() async {
        guard deleteIsDown else { heldDeleted = false; return } //Lifted: the release has had its turn, so the next press starts clean
        try? await Task.sleep(for: Self.holdDelay)
        while !Task.isCancelled, !text.isEmpty {
            heldDeleted = true
            deleteLast()
            try? await Task.sleep(for: Self.repeatInterval)
        }
    }
}

//A key's press: a gray circle behind the figure, there on the touch-down frame and faded out on release so a
//fast tap is still seen, with the light tap a system keyboard gives as the finger lands. A grayed-out key gives neither
private struct DigitKeyStyle: ButtonStyle {

    //Injected
    var isLit = true
    var onPress: ((Bool) -> Void)? = nil //Told as the key goes down and as it comes up: delete repeats in between

    func makeBody(configuration: Configuration) -> some View {
        let showsPress = configuration.isPressed && isLit
        configuration.label
            .foregroundStyle(isLit ? Color.textPrimary : Color.textPlaceholder)
            .animation(.toggle, value: isLit)
            .frame(maxWidth: .infinity)
            .frame(height: DigitKeyboard.keyHeight)
            .background {
                Circle()
                    .fill(Color.fillGray)
                    .frame(width: DigitKeyboard.pressDiameter, height: DigitKeyboard.pressDiameter)
                    .opacity(showsPress ? 1 : 0)
                    .animation(showsPress ? nil : .transition, value: showsPress)
                    .allowsHitTesting(false) //It overhangs the rows above and below: their taps stay theirs
            }
            .contentShape(.rect) //The whole cell takes the tap, not just the glyph
            .sensoryFeedback(trigger: showsPress) { _, showsPress in
                showsPress ? .impact(weight: .light) : nil
            }
            .onChange(of: configuration.isPressed) { _, isPressed in onPress?(isPressed) }
    }
}

//The delete key's glyph: a tag pointing left around a cross, every stroke 2.5pt. Drawn, because no SF Symbol
//has these corners; it is one filled shape, so it takes the key's foreground style
private struct DeleteGlyph: Shape {

    static let size = CGSize(width: 68.0 / 3, height: 18) //Geometry: the ink's own box, 68 × 54px at 3x

    func path(in rect: CGRect) -> Path {
        let line: CGFloat = 2.5
        let box = rect.insetBy(dx: line / 2, dy: line / 2) //The strokes' centre lines, so the ink ends on the rect's edges
        let shoulder = box.minX + 6.95 //Geometry: where the point's two slopes meet the flat edges
        let cross = CGPoint(x: box.maxX - 7.75, y: box.midY) //Geometry: the centre of the square the tag's body makes
        let arm: CGFloat = 2.75 //Geometry: with the round caps, an 8pt cross

        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: box.midY))
        path.addLine(to: CGPoint(x: shoulder, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.addLine(to: CGPoint(x: shoulder, y: box.maxY))
        path.closeSubpath()
        for slope: CGFloat in [1, -1] { //The cross's two strokes
            path.move(to: CGPoint(x: cross.x - arm, y: cross.y - arm * slope))
            path.addLine(to: CGPoint(x: cross.x + arm, y: cross.y + arm * slope))
        }
        return path.strokedPath(StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }
}

#Preview {
    @Previewable @State var code = ""
    VStack {
        EnterOTP(code: $code)
            .frame(maxHeight: .infinity)
        DigitKeyboard(text: $code, maxLength: 6)
    }
    .background(Color.appCanvas)
}
