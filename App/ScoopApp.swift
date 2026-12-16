//
//  ScoopApp.swift
//  Scoop
//
//  Created by Art Ostin on 28/05/2025.
//

import SwiftUI
import Firebase

@main
struct ScoopApp: App {
    
    private let dep: AppDependencies
    @State private var router = AppRouter()
    
    init() {
        FirebaseApp.configure()
        UINavigationBar.applyScoopAppearance() //Key allows my customNavigation
        self.dep = AppDependencies()
        dep.session.userStream()
    }
    
    var body: some Scene {
        WindowGroup {            
            RootView()
                .environment(dep)
                .environment(router)
        }
    }
}


struct ScreenA: View {
    
    var body: some View {
        NavigationStack {
            NavigationLink("Open B") {
                ScreenB()
            }
            .navigationTitle("A Screen")
        }
    }
}

struct ScreenB: View {
    var body: some View {
        Text("Screen B")
            .navigationTitle("B Screen")
    }
}
