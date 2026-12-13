//
//  VicesAndMediaRows.swift
//  Scoop
//
//  Created by Art Ostin on 13/08/2026.
//

import SwiftUI

//The raw values are the answers as the Vices editor stores them
enum ViceStatus: String {
    case yes = "Yes", no = "No", occasionally = "Occasionally"
}

//The four vice icons, each wearing its answer as a mark in its bottom-trailing corner
struct VicesRow: View {

    //Injected
    let drinking: ViceStatus?
    let smoking: ViceStatus?
    let marijuana: ViceStatus?
    let drugs: ViceStatus?

    private var items: [(name: String, icon: String, status: ViceStatus?)] {
        [("Drinking", "ScoopDrinkIcon", drinking), ("Smoking", "ScoopCigaretteIcon", smoking),
         ("Marijuana", "ScoopWeedIcon", marijuana), ("Drugs", "ScoopDrugIcon", drugs)]
    }

    var body: some View {
        HStack(spacing: Spacing.sm) {
            ForEach(items, id: \.icon) { item in
                ViceItem(icon: item.icon, status: item.status)
                    .accessibilityLabel("\(item.name): \(item.status?.rawValue ?? "No answer")")
            }
        }
    }
}

struct ViceItem: View {

    //Injected
    let icon: String
    let status: ViceStatus?

    //Local view state
    private let iconSize: CGFloat = 18
    private let boxSize: CGFloat = 25 //The icon plus the mark's overhang past its corner

    //A yes or an occasionally wears the mark's own grey; a no, or no answer yet, steps right back
    private var iconColor: Color {
        switch status {
        case .yes, .occasionally: .textSecondary
        case .no, nil: .textPlaceholder.opacity(0.75) //A tad under the lightest text token
        }
    }

    var body: some View {
        Image(icon)
            .resizable()
            .scaledToFit()
            .frame(width: iconSize, height: iconSize)
            .foregroundStyle(iconColor)
            .padding(2.5) //Geometry: seats the icon in the box the mark is measured in
            .frame(width: boxSize, height: boxSize, alignment: .topLeading)
            .mask { cutOut }
            .overlay {
                if let status {
                    ViceMark(status: status)
                        .stroke(Color.textSecondary, style: ViceMark.stroke(ViceMark.lineWidth)) //A step under the row titles, so nothing in the answer column is black
                }
            }
    }

    //Everything but a band around the mark, so the icon stops short of it instead of running underneath
    private var cutOut: some View {
        ZStack {
            Rectangle()
            if let status {
                ViceMark(status: status)
                    .stroke(style: ViceMark.stroke(ViceMark.lineWidth + 2 * ViceMark.gap))
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }
}

//The tick, squiggle or cross, drawn about a centre 5pt in from the box's bottom-trailing corner
struct ViceMark: Shape {
    let status: ViceStatus

    static let lineWidth: CGFloat = 1.3 //The line the icons themselves are drawn in
    static let gap: CGFloat = 1.1 //The clear band the mark cuts out of the icon on each side

    static func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch status {
        case .yes:
            path.move(to: CGPoint(x: -3.3, y: 0.2))
            path.addLine(to: CGPoint(x: -1.1, y: 2.6))
            path.addLine(to: CGPoint(x: 3.3, y: -2.8))
        case .occasionally:
            path.move(to: CGPoint(x: -3.8, y: 0.7))
            path.addCurve(to: .zero, control1: CGPoint(x: -2.8, y: -1.8), control2: CGPoint(x: -1, y: -1.8))
            path.addCurve(to: CGPoint(x: 3.8, y: -0.7), control1: CGPoint(x: 1, y: 1.8), control2: CGPoint(x: 2.8, y: 1.8))
        case .no:
            path.move(to: CGPoint(x: -2.6, y: -2.6))
            path.addLine(to: CGPoint(x: 2.6, y: 2.6))
            path.move(to: CGPoint(x: 2.6, y: -2.6))
            path.addLine(to: CGPoint(x: -2.6, y: 2.6))
        }
        return path.offsetBy(dx: rect.maxX - 5, dy: rect.maxY - 5)
    }
}

#Preview {
    VStack(spacing: Spacing.lg) {
        VicesRow(drinking: .yes, smoking: .no, marijuana: .occasionally, drugs: .no)
        VicesRow(drinking: .occasionally, smoking: .yes, marijuana: .no, drugs: .yes)
        VicesRow(drinking: .no, smoking: .occasionally, marijuana: .yes, drugs: nil)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.appCanvas)
}
