//
//  ResoSync_Watch_AppApp.swift
//  ResoSync Watch App Watch App
//
//  Created by yuta on 2026/03/24.
//

import SwiftUI
import FirebaseCore

@main
struct ResoSyncApp: App {
    
    init() {
        FirebaseApp.configure()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
