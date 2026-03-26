//
//  ContentView.swift
//  ResoSync Watch App Watch App
//
//  Created by yuta on 2026/03/24.
//

import SwiftUI

struct ContentView: View {
    
    @StateObject var workoutManager = WorkoutManager()
    @State private var userSelected = false
    
    var body: some View {
        if !userSelected {
            // User Selection Screen
            VStack(spacing: 16) {
                Text("あなたは？")
                    .font(.headline)
                
                Button("User 1") {
                    workoutManager.userID = "user1"
                    userSelected = true
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                
                Button("User 2") {
                    workoutManager.userID = "user2"
                    userSelected = true
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
        } else {
            // Main Screen wrapped in ScrollView to prevent UI cutoff
            ScrollView {
                VStack(spacing: 12) {
                    Text("ResoSync")
                        .font(.headline)
                    
                    VStack {
                        Text("You")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Text("\(Int(workoutManager.myHeartRate)) BPM")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.red)
                    }
                    
                    VStack {
                        Text("Partner")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Text("\(Int(workoutManager.partnerHeartRate)) BPM")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.blue)
                    }
                    
                    VStack {
                        Text("Sync")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Text("\(Int(workoutManager.syncScore))%")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(.green)
                    }
                    
                    VStack {
                        Text("Target")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Text("\(Int(workoutManager.targetBPM)) BPM")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(.orange)
                    }
                    
                    VStack(spacing: 10) {
                        Button("Start") {
                            workoutManager.startWorkout()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        
                        Button("Stop") {
                            workoutManager.stopWorkout()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .onAppear {
                workoutManager.requestAuthorization()
            }
        }
    }
}


#Preview {
    ContentView()
}
