import Foundation
import Combine

class NoiseCancellationViewModel: ObservableObject {
    // Published properties for UI binding
    @Published var isActive: Bool = false
    @Published var noiseLevel: Float = 0.0
    @Published var canStart: Bool = false
    @Published var statusMessage: String = "Ready"
    @Published var selectedMicrophone: AudioDevice?
    @Published var selectedHeadphones: AudioDevice?
    @Published var latencyMs: Double = 0.0
    
    // Service dependencies
    private let deviceManager = AudioDeviceManager()
    private let noiseCancellationEngine = NoiseCancellationEngine()
    
    // Reactive properties from services
    @Published var availableInputDevices: [AudioDevice] = []
    @Published var availableOutputDevices: [AudioDevice] = []
    @Published var hasWiredHeadphones: Bool = false
    @Published var hasPermission: Bool = false
    
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        setupBindings()
        checkInitialState()
    }
    
    private func setupBindings() {
        // Bind device manager state
        deviceManager.$inputDevices
            .receive(on: DispatchQueue.main)
            .assign(to: \.availableInputDevices, on: self)
            .store(in: &cancellables)
        
        deviceManager.$outputDevices
            .receive(on: DispatchQueue.main)
            .assign(to: \.availableOutputDevices, on: self)
            .store(in: &cancellables)
        
        deviceManager.$hasWiredHeadphones
            .receive(on: DispatchQueue.main)
            .assign(to: \.hasWiredHeadphones, on: self)
            .store(in: &cancellables)
        
        deviceManager.$canPerformNoiseCancellation
            .receive(on: DispatchQueue.main)
            .assign(to: \.canStart, on: self)
            .store(in: &cancellables)
        
        // Bind noise cancellation engine state
        noiseCancellationEngine.$isActive
            .receive(on: DispatchQueue.main)
            .assign(to: \.isActive, on: self)
            .store(in: &cancellables)
        
        noiseCancellationEngine.$noiseLevel
            .receive(on: DispatchQueue.main)
            .assign(to: \.noiseLevel, on: self)
            .store(in: &cancellables)
        
        noiseCancellationEngine.$latencyMs
            .receive(on: DispatchQueue.main)
            .assign(to: \.latencyMs, on: self)
            .store(in: &cancellables)
        
        // Update status message based on state
        Publishers.CombineLatest4(
            deviceManager.$canPerformNoiseCancellation,
            noiseCancellationEngine.$isActive,
            $hasPermission,
            $hasWiredHeadphones
        )
        .map { canPerform, isActive, hasPermission, hasHeadphones in
            self.generateStatusMessage(
                canPerform: canPerform,
                isActive: isActive,
                hasPermission: hasPermission,
                hasHeadphones: hasHeadphones
            )
        }
        .receive(on: DispatchQueue.main)
        .assign(to: \.statusMessage, on: self)
        .store(in: &cancellables)
        
        // Update selected devices
        deviceManager.$selectedInputDevice
            .receive(on: DispatchQueue.main)
            .assign(to: \.selectedMicrophone, on: self)
            .store(in: &cancellables)
        
        deviceManager.$selectedOutputDevice
            .receive(on: DispatchQueue.main)
            .assign(to: \.selectedHeadphones, on: self)
            .store(in: &cancellables)
    }
    
    private func checkInitialState() {
        Task {
            await requestMicrophonePermission()
        }
    }
    
    private func generateStatusMessage(canPerform: Bool, isActive: Bool, hasPermission: Bool, hasHeadphones: Bool) -> String {
        if !hasPermission {
            return "Microphone permission required"
        }
        
        if !hasHeadphones {
            return "Connect wired headphones to begin"
        }
        
        if !canPerform {
            return "Audio setup incomplete"
        }
        
        if isActive {
            return "Active noise cancellation running"
        }
        
        return "Ready to start noise cancellation"
    }
    
    // MARK: - User Actions
    
    func toggleNoiseCancellation() {
        if isActive {
            stopNoiseCancellation()
        } else {
            startNoiseCancellation()
        }
    }
    
    func startNoiseCancellation() {
        guard canStart && hasPermission else {
            statusMessage = "Cannot start: check audio setup and permissions"
            return
        }
        
        statusMessage = "Starting noise cancellation..."
        
        // Pass the selected microphone device to the engine
        print("🎯 Starting noise cancellation with selected microphone: \(selectedMicrophone?.name ?? "None")")
        noiseCancellationEngine.startNoiseCancellation(inputDevice: selectedMicrophone)
        
        // Calibrate after a short delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.noiseCancellationEngine.calibrateNoiseCancellation()
        }
        
        // Measure latency
        noiseCancellationEngine.measureLatency()
    }
    
    func stopNoiseCancellation() {
        statusMessage = "Stopping noise cancellation..."
        noiseCancellationEngine.stopNoiseCancellation()
    }
    
    func refreshDevices() {
        deviceManager.discoverDevices()
    }
    
    func selectInputDevice(_ device: AudioDevice) {
        deviceManager.selectInputDevice(device)
    }
    
    func selectOutputDevice(_ device: AudioDevice) {
        deviceManager.selectOutputDevice(device)
    }
    
    func requestMicrophonePermission() async {
        let granted = await deviceManager.requestMicrophonePermission()
        DispatchQueue.main.async {
            self.hasPermission = granted
        }
    }
    
    func calibrateNoiseCancellation() {
        guard isActive else { return }
        noiseCancellationEngine.calibrateNoiseCancellation()
    }
    
    // MARK: - Computed Properties
    
    var preferredMicrophone: AudioDevice? {
        return deviceManager.preferredMicrophone
    }
    
    var preferredHeadphones: AudioDevice? {
        return deviceManager.preferredHeadphones
    }
    
    var isEngineRunning: Bool {
        return noiseCancellationEngine.isEngineRunning
    }
    
    var inputAvailable: Bool {
        return noiseCancellationEngine.inputAvailable
    }
    
    var noiseLevelDb: Float {
        // Convert RMS to dB
        return 20 * log10(max(noiseLevel, 0.000001))
    }
    
    var formattedLatency: String {
        return String(format: "%.1f ms", latencyMs)
    }
    
    var formattedNoiseLevel: String {
        return String(format: "%.1f dB", noiseLevelDb)
    }
    
    // MARK: - Device Status
    
    var deviceStatusSummary: String {
        let micCount = availableInputDevices.count
        let headphoneCount = availableOutputDevices.filter { $0.isWiredHeadphones }.count
        
        return "Microphones: \(micCount) • Headphones: \(headphoneCount)"
    }
    
    var isSetupComplete: Bool {
        return hasPermission && hasWiredHeadphones && !availableInputDevices.isEmpty
    }
} 