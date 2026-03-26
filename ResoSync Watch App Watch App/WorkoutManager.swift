import Foundation
import HealthKit
import Combine
import FirebaseDatabase
import WatchKit

class WorkoutManager: NSObject, ObservableObject {
    
    let healthStore = HKHealthStore()
    var session: HKWorkoutSession?
    var builder: HKLiveWorkoutBuilder?
    
    @Published var myHeartRate: Double = 0
    @Published var partnerHeartRate: Double = 0
    @Published var syncScore: Double = 0
    @Published var targetBPM: Double = 0 // Keeping this just for UI display if you want it
    
    var userID = "user1"
    
    private var dbRef: DatabaseReference = Database.database(url: "https://resosync-default-rtdb.firebaseio.com/").reference()
    
    private var partnerHRHandle: UInt?
    private var lastFirebaseUpdateTime = Date()
    
    // Kuramoto Engine Variables
    private var myPhase: Double = 0
    private var partnerPhase: Double = 0
    private var kuramotoTimer: Timer?
    private let couplingStrength: Double = 0.3 // Tweak this between 0.1 and 0.6 to change how fast they sync
    
    func requestAuthorization() {
        let typesToShare: Set = [HKQuantityType.workoutType()]
        let typesToRead: Set = [
            HKQuantityType.quantityType(forIdentifier: .heartRate)!
        ]
        healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead) { success, error in
            if let error = error { print("Authorization error: \(error)") }
        }
    }

    func startWorkout() {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .indoor
        
        do {
            session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            builder = session?.associatedWorkoutBuilder()
        } catch {
            print("Failed to create session: \(error)")
            return
        }
        
        session?.delegate = self
        builder?.delegate = self
        builder?.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        
        let startDate = Date()
        session?.startActivity(with: startDate)
        builder?.beginCollection(withStart: startDate) { success, error in
            print("Workout started: \(success)")
        }
        
        listenToPartnerHeartRate()
        startKuramotoLoop()
    }
    
    func stopWorkout() {
        session?.end()
        builder?.endCollection(withEnd: Date()) { _, _ in }
        
        kuramotoTimer?.invalidate()
        kuramotoTimer = nil

        if let handle = partnerHRHandle {
            let partnerID = userID == "user1" ? "user2" : "user1"
            dbRef.child("heartRates").child(partnerID).removeObserver(withHandle: handle)
            partnerHRHandle = nil
        }
    }

    func sendHeartRate(_ bpm: Double) {
        let now = Date()
        // Throttle to save battery and network bandwidth
        if now.timeIntervalSince(lastFirebaseUpdateTime) >= 2.0 {
            dbRef.child("heartRates").child(userID).setValue(bpm)
            lastFirebaseUpdateTime = now
        }
    }
    
    func listenToPartnerHeartRate() {
        let partnerID = userID == "user1" ? "user2" : "user1"
        partnerHRHandle = dbRef.child("heartRates").child(partnerID).observe(.value) { snapshot in
            if let bpm = snapshot.value as? Double {
                DispatchQueue.main.async {
                    self.partnerHeartRate = bpm
                }
            }
        }
    }

    func startKuramotoLoop() {
        let dt = 0.05 // 50ms loop for smooth simulation and accurate haptics
        
        kuramotoTimer = Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { _ in
            guard self.myHeartRate > 0 && self.partnerHeartRate > 0 else { return }
            
            let myOmega = (self.myHeartRate / 60.0) * 2 * Double.pi
            let partnerOmega = (self.partnerHeartRate / 60.0) * 2 * Double.pi
            
            // Remember the phase before we step forward in time
            let previousPhase = self.myPhase
            
            // Kuramoto Physics Step
            self.myPhase += myOmega * dt + self.couplingStrength * sin(self.partnerPhase - self.myPhase) * dt
            self.partnerPhase += partnerOmega * dt + self.couplingStrength * sin(self.myPhase - self.partnerPhase) * dt
            
            // Calculate Sync Score for UI
            let phaseDiff = abs(self.myPhase - self.partnerPhase)
            let normalizedDiff = phaseDiff.truncatingRemainder(dividingBy: 2 * Double.pi)
            
            // Update UI variables on the main thread
            DispatchQueue.main.async {
                self.syncScore = max(0, 100 - (normalizedDiff / Double.pi) * 100)
                // Optional: calculate the effective BPM to show on screen
                let targetOmega = myOmega + self.couplingStrength * sin(self.partnerPhase - self.myPhase)
                self.targetBPM = max(40, min(180, (targetOmega / (2 * Double.pi)) * 60.0))
            }
            
            // THE HAPTIC TRIGGER: Did we just complete a full 2π circle?
            if floor(self.myPhase / (2 * Double.pi)) > floor(previousPhase / (2 * Double.pi)) {
                DispatchQueue.main.async {
                    WKInterfaceDevice.current().play(.click)
                }
            }
        }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}
    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        for type in collectedTypes {
            guard let quantityType = type as? HKQuantityType else { return }
            let statistics = workoutBuilder.statistics(for: quantityType)
            
            if quantityType == HKQuantityType.quantityType(forIdentifier: .heartRate) {
                let bpm = statistics?.mostRecentQuantity()?.doubleValue(for: .init(from: "count/min")) ?? 0
                DispatchQueue.main.async {
                    self.myHeartRate = bpm
                    self.sendHeartRate(bpm)
                }
            }
        }
    }
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
