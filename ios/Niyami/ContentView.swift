//
//  ContentView.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI

/// App root: the multi-provider hub. Each service opens its own flow.
struct ContentView: View {
    var body: some View {
        ServicesHomeView()
            .tint(Theme.coral)
            .preferredColorScheme(.light)   // warm, editorial, light-first
    }
}
