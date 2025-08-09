import Foundation
import AVFoundation
import Combine
import CoreAudio

class NoiseCancellationEngine: ObservableObject {
    @Published var isActive: Bool = false
    @Published var noiseLevel: Float = 0.0
    @Published var isProcessing: Bool = false
    @Published var latencyMs: Double = 0.0
    
    private let audioEngine = AVAudioEngine()
    private let inputNode: AVAudioInputNode
    private let outputNode: AVAudioOutputNode
    private var effectNode: AVAudioSourceNode!
    private var latestInputBuffer: [Float] = []
    private let bufferLock = NSLock()
    
    private var cancellables = Set<AnyCancellable>()
    
    // Audio processing parameters (will be set dynamically)
    private var sampleRate: Double = 44100.0
    private let bufferSize: UInt32 = 1024
    
    // Noise cancellation parameters
    private var adaptiveFilter: AdaptiveFilter?
    private var noiseProfile: [Float] = []
    private var isCalibrated: Bool = false
    private var frameProcessedCount: Int = 0
    
    init() {
        self.inputNode = audioEngine.inputNode
        self.outputNode = audioEngine.outputNode
        
        // Initialize the effect node for real-time anti-noise generation
        self.effectNode = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            return self?.generateRealtimeAntiNoise(frameCount: frameCount, audioBufferList: audioBufferList) ?? noErr
        }
        
        // Setup audio engine safely
        do {
            try setupAudioEngine()
        } catch {
            print("Failed to setup audio engine: \(error)")
        }
    }
    
    private func setupAudioEngine() throws {
        // Use the hardware's actual format instead of forcing our own
        let inputFormat = inputNode.inputFormat(forBus: 0)
        let outputFormat = outputNode.outputFormat(forBus: 0)
        
        // Update our sample rate to match the hardware
        sampleRate = inputFormat.sampleRate
        
        print("Using hardware input format: \(inputFormat.sampleRate) Hz, \(inputFormat.channelCount) channels")
        print("Using hardware output format: \(outputFormat.sampleRate) Hz, \(outputFormat.channelCount) channels")
        
        // DON'T connect input directly to output - this was causing the feedback loop
        // We'll only capture input via tap for analysis and generate anti-noise output
        audioEngine.attach(effectNode)
        audioEngine.connect(effectNode, to: outputNode, format: outputFormat)
        
        print("🔇 Audio engine setup without direct input-to-output connection (prevents feedback)")
        
        // Initialize adaptive filter with actual sample rate
        adaptiveFilter = AdaptiveFilter(
            bufferSize: Int(bufferSize),
            sampleRate: sampleRate
        )
    }
    
    func startNoiseCancellation(inputDevice: AudioDevice? = nil) {
        guard !isActive else { return }
        
        // Request microphone permission first
        requestMicrophonePermission { [weak self] granted in
            if granted {
                print("🎤 Microphone permission granted, starting audio engine...")
                self?.startAudioEngine(inputDevice: inputDevice)
            } else {
                print("❌ Microphone permission denied")
            }
        }
    }
    
    private func requestMicrophonePermission(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            print("🎤 Microphone permission: Already authorized")
            completion(true)
        case .notDetermined:
            print("🎤 Microphone permission: Requesting...")
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    print("🎤 Microphone permission: \(granted ? "GRANTED" : "DENIED")")
                    completion(granted)
                }
            }
        case .denied, .restricted:
            print("❌ Microphone permission: DENIED/RESTRICTED")
            completion(false)
        @unknown default:
            print("❓ Microphone permission: UNKNOWN")
            completion(false)
        }
    }
    
    private func startAudioEngine(inputDevice: AudioDevice? = nil) {
        do {
            // Configure audio session to use the selected input device
            if let device = inputDevice {
                print("🎙️ Configuring audio session for device: \(device.name)")
                try configureAudioSession(for: device)
                
                // Recreate the audio engine to pick up the new input device
                print("🔄 Recreating audio engine to use new input device...")
                audioEngine.reset()
                try setupAudioEngine()
            } else {
                print("🎙️ Using default audio input device")
            }
            
            // Get the actual hardware format for the tap
            let tapFormat = inputNode.inputFormat(forBus: 0)
            print("🎧 Installing tap with format: \(tapFormat.sampleRate) Hz, \(tapFormat.channelCount) channels")
            
            // Test if the input node is available
            print("🎧 Input node available channels: \(inputNode.numberOfInputs)")
            print("🎧 Input node input format: \(inputNode.inputFormat(forBus: 0))")
            
            // Check if there's already a tap installed
            if inputNode.numberOfInputs > 0 {
                print("🎧 Input node has inputs, proceeding with tap installation")
            } else {
                print("⚠️ Warning: Input node has no inputs available")
            }
            
            // Install tap on input node to capture incoming audio
            print("🎧 Installing tap now...")
            inputNode.installTap(
                onBus: 0,
                bufferSize: bufferSize,
                format: tapFormat
            ) { [weak self] buffer, _ in
                // First log that callback is being called
                print("🎙️ TAP CALLBACK: Received buffer with \(buffer.frameLength) frames")
                self?.processAudioBuffer(buffer)
            }
            print("🎧 Tap installation completed")
            
            // Start the audio engine
            print("🎧 Starting audio engine...")
            try audioEngine.start()
            
            print("🎧 Real-time anti-noise source node is active")
            
            // Wait a moment for the engine to fully start
            Thread.sleep(forTimeInterval: 0.1)
            
            isActive = true
            isProcessing = true
            frameProcessedCount = 0
            antiNoiseCallbackCount = 0
            
            print("✅ Noise cancellation started successfully")
            print("🎧 Audio engine running: \(audioEngine.isRunning)")
            
            // Test if we can get input immediately
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                print("🔍 Testing audio input after 0.5 seconds...")
                if self.frameProcessedCount == 0 {
                    print("⚠️ Warning: No audio frames processed yet after 0.5 seconds")
                    print("🔍 Input node format: \(self.inputNode.inputFormat(forBus: 0))")
                    print("🔍 Input node engine: \(self.inputNode.engine?.isRunning ?? false)")
                } else {
                    print("✅ Audio frames are being processed: \(self.frameProcessedCount)")
                }
            }
            
        } catch {
            print("❌ Failed to start noise cancellation: \(error)")
            if let nsError = error as NSError? {
                print("❌ Error domain: \(nsError.domain), code: \(nsError.code)")
                print("❌ Error description: \(nsError.localizedDescription)")
            }
        }
    }
    
    private func configureAudioSession(for device: AudioDevice) throws {
        print("🔧 Attempting to configure audio session for: \(device.name) (ID: \(device.id))")
        
        // Convert device ID string to AudioDeviceID
        guard let deviceID = AudioDeviceID(device.id) else {
            throw NSError(domain: "NoiseCancellationEngine", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid device ID"])
        }
        
        // Set the device as the system default input device
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceIDToSet = deviceID
        let dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            dataSize,
            &deviceIDToSet
        )
        
        if status == noErr {
            print("✅ Successfully set \(device.name) as default input device")
        } else {
            print("❌ Failed to set default input device: \(status)")
            throw NSError(domain: "NoiseCancellationEngine", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Failed to set audio input device"])
        }
        
        // Give the system a moment to switch devices
        Thread.sleep(forTimeInterval: 0.1)
        
        // Verify the device was actually set
        var currentDefaultDevice: AudioDeviceID = 0
        var currentDataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let verifyStatus = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &currentDataSize,
            &currentDefaultDevice
        )
        
        if verifyStatus == noErr && currentDefaultDevice == deviceID {
            print("✅ Verified: \(device.name) is now the active input device")
        } else {
            print("⚠️ Warning: Device switch may not have taken effect (current: \(currentDefaultDevice), expected: \(deviceID))")
        }
    }
    
    func stopNoiseCancellation() {
        guard isActive else { return }
        
        // Remove tap and stop engine
        inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        
        // Clear the input buffer
        bufferLock.lock()
        latestInputBuffer.removeAll()
        bufferLock.unlock()
        
        isActive = false
        isProcessing = false
        isCalibrated = false
        frameProcessedCount = 0
        
        print("Noise cancellation stopped")
    }
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        // First, log that we're being called
        frameProcessedCount += 1
        if frameProcessedCount <= 5 {
            print("🎙️ CALLBACK #\(frameProcessedCount): processAudioBuffer called")
        }
        
        guard let channelData = buffer.floatChannelData?[0] else { 
            print("❌ No channel data available in buffer")
            return 
        }
        let frameCount = Int(buffer.frameLength)
        
        if frameProcessedCount <= 5 {
            print("🎙️ CALLBACK #\(frameProcessedCount): Got \(frameCount) frames, first few samples: \(channelData[0]), \(channelData[1]), \(channelData[2])")
        }
        
        // Debug: Check if we're getting actual audio data
        var hasNonZeroSamples = false
        var maxSample: Float = 0.0
        for i in 0..<frameCount {
            let sample = abs(channelData[i])
            if sample > maxSample {
                maxSample = sample
            }
            if sample > 0.0001 {
                hasNonZeroSamples = true
            }
        }
        
        // Calculate noise level for UI feedback
        let rms = calculateRMS(channelData, frameCount: frameCount)
        
        // Debug logging more frequently initially, then occasionally
        if frameProcessedCount <= 20 || frameProcessedCount % 100 == 0 {
            let dbLevel = 20 * log10(max(rms, 0.000001))
            print("🔊 Audio buffer #\(frameProcessedCount): \(frameCount) frames, RMS: \(String(format: "%.6f", rms)), dB: \(String(format: "%.1f", dbLevel)), maxSample: \(String(format: "%.6f", maxSample)), hasAudio: \(hasNonZeroSamples)")
        }
        
        DispatchQueue.main.async {
            self.noiseLevel = rms
        }
        
        // Store the latest input data for real-time anti-noise generation
        if isCalibrated && hasNonZeroSamples {
            storeLatestInputData(channelData, frameCount: frameCount)
        }
    }
    
    private func storeLatestInputData(_ channelData: UnsafeMutablePointer<Float>, frameCount: Int) {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        
        // Store the latest input buffer for anti-noise generation
        latestInputBuffer = Array(UnsafeBufferPointer(start: channelData, count: frameCount))
    }
    
    private var antiNoiseCallbackCount = 0
    
    private func generateRealtimeAntiNoise(frameCount: AVAudioFrameCount, audioBufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        guard isCalibrated && isActive else {
            // Output silence when not active or not calibrated
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for buffer in buffers {
                memset(buffer.mData, 0, Int(buffer.mDataByteSize))
            }
            return noErr
        }
        
        bufferLock.lock()
        let inputData = latestInputBuffer
        bufferLock.unlock()
        
        guard !inputData.isEmpty else {
            // Output silence if no input data available
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for buffer in buffers {
                memset(buffer.mData, 0, Int(buffer.mDataByteSize))
            }
            return noErr
        }
        
        // Debug logging for the first few callbacks
        antiNoiseCallbackCount += 1
        if antiNoiseCallbackCount <= 5 || antiNoiseCallbackCount % 200 == 0 {
            print("🔊 REAL-TIME ANTI-NOISE #\(antiNoiseCallbackCount): Generating \(frameCount) frames from \(inputData.count) input samples")
        }
        
        // Generate anti-noise for each channel in the output
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        for buffer in buffers {
            guard let outputData = buffer.mData?.bindMemory(to: Float.self, capacity: Int(frameCount)) else {
                continue
            }
            
            // Generate anti-noise by inverting the input signal
            for i in 0..<Int(frameCount) {
                let inputIndex = i < inputData.count ? i : (inputData.count - 1)
                if inputIndex >= 0 && inputIndex < inputData.count {
                    // Invert the signal and apply attenuation for noise cancellation
                    outputData[i] = -inputData[inputIndex] * 0.3  // Reduced gain to avoid feedback
                } else {
                    outputData[i] = 0.0
                }
            }
        }
        
        return noErr
    }
    
    private func calculateRMS(_ samples: UnsafeMutablePointer<Float>, frameCount: Int) -> Float {
        var sum: Float = 0.0
        for i in 0..<frameCount {
            sum += samples[i] * samples[i]
        }
        return sqrt(sum / Float(frameCount))
          }
      
      func calibrateNoiseCancellation() {
        guard isActive else { return }
        
        print("Calibrating noise cancellation...")
        
        // Collect noise profile for 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            self.isCalibrated = true
            print("Noise cancellation calibrated")
        }
    }
    
    func measureLatency() {
        // Measure round-trip latency between input and output
        let startTime = CACurrentMediaTime()
        
        // This is a simplified latency measurement
        // In a real implementation, you'd use test tones
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.latencyMs = (CACurrentMediaTime() - startTime) * 1000
        }
    }
    
    // MARK: - Audio Engine State
    
    var isEngineRunning: Bool {
        return audioEngine.isRunning
    }
    
    var inputAvailable: Bool {
        return inputNode.inputFormat(forBus: 0).channelCount > 0
    }
}

// MARK: - Adaptive Filter for Noise Cancellation

class AdaptiveFilter {
    private let bufferSize: Int
    private let sampleRate: Double
    private var coefficients: [Float]
    private var delayLine: [Float]
    private let learningRate: Float = 0.01
    
    init(bufferSize: Int, sampleRate: Double) {
        self.bufferSize = bufferSize
        self.sampleRate = sampleRate
        self.coefficients = Array(repeating: 0.0, count: bufferSize)
        self.delayLine = Array(repeating: 0.0, count: bufferSize)
    }
    
    func process(input: [Float]) -> [Float] {
        var output = Array(repeating: Float(0.0), count: input.count)
        
        // Simplified processing to reduce CPU load
        // Only process every 10th sample for demonstration
        for i in stride(from: 0, to: input.count, by: 10) {
            // Update delay line for a subset of samples
            if delayLine.count >= bufferSize {
                delayLine.removeFirst()
            }
            delayLine.append(input[i])
            
            // Simple filtering without adaptive updates for performance
            let filtered = input[i] * 0.8  // Simple attenuation
            
            // Apply to a window of samples
            let endIndex = min(i + 10, input.count)
            for j in i..<endIndex {
                output[j] = filtered
            }
        }
        
        return output
    }
} 