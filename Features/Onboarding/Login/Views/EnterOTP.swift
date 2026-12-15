//
//  EnterOTP.swift
//  Scoop
//
//  Created by Art Ostin on 03/08/2025.
//

import SwiftUI

 struct EnterOTP: View {
     
     //Injected
     @Binding var code: String //Typed by the DigitKeyboard its screen hosts: the slots only draw it

     var body: some View {
         HStack(spacing: Spacing.xl) {
             ForEach(0..<6, id: \.self) { index in
                 ZStack {
                     Text(digit(at: index).isEmpty ? "\u{00A0}" : digit(at: index)) //Bug fix of offseting down when start typing
                         .font(.title)
                     Rectangle()
                         .frame(width: 24, height: 1)
                         .foregroundStyle(Color.textPlaceholder)
                         .offset(y: 24)

                     if code.count == index {
                         BlinkingCursor()
                     }
                 }
             }
         }
     }
     
     private func digit(at index: Int) -> String {
         guard index < code.count else { return "" }
         let start = code.index(code.startIndex, offsetBy: index)
         return String(code[start])
     }
     
     struct BlinkingCursor: View { //Shared with the Birthday step's slots
         @State private var isVisible = true

         var body: some View {
             Rectangle()
                 .fill(Color.accent)
                 .frame(width: 2, height: 24)
                 .opacity(isVisible ? 1 : 0)
                 .onAppear {
                     withAnimation(.easeInOut(duration: 0.4).repeatForever(autoreverses: true)) {
                         isVisible.toggle()
                     }
                 }
         }
     }
 }
