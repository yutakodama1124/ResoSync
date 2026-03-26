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
    @Published var targetBPM: Double = 0

    @Published var isRunning: Bool = false

    var userID = "user1"

    private var dbRef: DatabaseReference = Database.database(url: "https://resosync-default-rtdb.firebaseio.com/").reference()

    private var partnerHRHandle: UInt?
    private var lastFirebaseUpdateTime = Date()

    private var activePartnerID: String = ""

    // Kuramoto Engine 用
    private var myPhase: Double = 0
    private var partnerPhase: Double = 0
    private var kuramotoTimer: Timer?
    private let couplingStrength: Double = 0.3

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
        guard !isRunning else { return }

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

        isRunning = true
        listenToPartnerHeartRate()
        startKuramotoLoop()
    }

    func stopWorkout() {
        guard isRunning else { return }

        session?.end()
        builder?.endCollection(withEnd: Date()) { _, _ in }

        kuramotoTimer?.invalidate()
        kuramotoTimer = nil

        if let handle = partnerHRHandle {
            dbRef.child("heartRates").child(activePartnerID).removeObserver(withHandle: handle)
            partnerHRHandle = nil
        }

        isRunning = false
    }

    func sendHeartRate(_ bpm: Double) {
        let now = Date()
        if now.timeIntervalSince(lastFirebaseUpdateTime) >= 2.0 {
            dbRef.child("heartRates").child(userID).setValue(bpm)
            lastFirebaseUpdateTime = now
        }
    }

    func listenToPartnerHeartRate() {
        activePartnerID = userID == "user1" ? "user2" : "user1"
        partnerHRHandle = dbRef.child("heartRates").child(activePartnerID).observe(.value) { [weak self] snapshot in
            guard let self = self else { return }
            if let bpm = snapshot.value as? Double {
                DispatchQueue.main.async {
                    self.partnerHeartRate = bpm
                }
            }
        }
    }

    func startKuramotoLoop() {
        let twoPi = 2 * Double.pi
        let dt = 0.05

        kuramotoTimer = Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard self.myHeartRate > 0 && self.partnerHeartRate > 0 else { return }

            let myOmega      = (self.myHeartRate      / 60.0) * twoPi
            let partnerOmega = (self.partnerHeartRate / 60.0) * twoPi

            let previousPhase = self.myPhase

            // Kuramoto physics step
            self.myPhase      += myOmega      * dt + self.couplingStrength * sin(self.partnerPhase - self.myPhase)      * dt
            self.partnerPhase += partnerOmega * dt + self.couplingStrength * sin(self.myPhase      - self.partnerPhase) * dt

            self.myPhase      = self.myPhase.truncatingRemainder(dividingBy: twoPi)
            self.partnerPhase = self.partnerPhase.truncatingRemainder(dividingBy: twoPi)

            let phaseDiff = abs(self.myPhase - self.partnerPhase)

            let didCross = floor(previousPhase / twoPi) < floor((previousPhase + myOmega * dt + self.couplingStrength * sin(self.partnerPhase - self.myPhase) * dt) / twoPi + 1)
            let hapticFired = previousPhase > (twoPi - myOmega * dt * 2) && self.myPhase < myOmega * dt * 2

            DispatchQueue.main.async {
                self.syncScore = max(0, 100 - (phaseDiff / Double.pi) * 100)

                let targetOmega = myOmega + self.couplingStrength * sin(self.partnerPhase - self.myPhase)
                self.targetBPM = max(40, min(180, (targetOmega / twoPi) * 60.0))

                if hapticFired {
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
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                let bpm = statistics?.mostRecentQuantity()?.doubleValue(for: bpmUnit) ?? 0
                DispatchQueue.main.async {
                    self.myHeartRate = bpm
                    self.sendHeartRate(bpm)
                }
            }
        }
    }
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
