//
//  NiyamiApp.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import SwiftUI
import CoreText

@main
struct NiyamiApp: App {
    init() { Self.registerFonts() }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }

    /// Register the bundled Urbanist font so `Font.custom("Urbanist", …)` resolves.
    private static func registerFonts() {
        let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        if !urls.isEmpty {
            CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
        }
    }
}
