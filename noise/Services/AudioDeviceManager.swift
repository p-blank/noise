import Foundation
import AVFoundation
import Combine
import CoreAudio
import AudioToolbox

class AudioDeviceManager: ObservableObject {
    @Published var inputDevices: [AudioDevice] = []
    @Published var outputDevices: [AudioDevice] = []
    @Published var selectedInputDevice: AudioDevice?
    @Published var selectedOutputDevice: AudioDevice?
    @Published var hasWiredHeadphones: Bool = false
    @Published var canPerformNoiseCancellation: Bool = false
    
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        discoverDevices()
        setupDeviceChangeNotifications()
        autoSelectOptimalDevices()
    }
    
    private func setupDeviceChangeNotifications() {
        // Set up a less frequent timer to check for device changes
        // In a real implementation, we'd use system notifications
        Timer.publish(every: 10.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.discoverDevices()
            }
            .store(in: &cancellables)
    }
    
    func discoverDevices() {
        var discoveredInputDevices: [AudioDevice] = []
        var discoveredOutputDevices: [AudioDevice] = []
        
        // Get all audio devices
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize)
        
        guard status == noErr else {
            print("Failed to get audio devices data size: \(status)")
            return
        }
        
        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        
        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize, &deviceIDs)
        
        guard status == noErr else {
            print("Failed to get audio devices: \(status)")
            return
        }
        
        for deviceID in deviceIDs {
            if let device = createAudioDevice(from: deviceID) {
                if device.isInput {
                    discoveredInputDevices.append(device)
                }
                if device.isOutput {
                    discoveredOutputDevices.append(device)
                }
            }
        }
        
        // Only update and log if devices actually changed
        let inputChanged = inputDevices.count != discoveredInputDevices.count || 
                          inputDevices.map(\.id) != discoveredInputDevices.map(\.id)
        let outputChanged = outputDevices.count != discoveredOutputDevices.count || 
                           outputDevices.map(\.id) != discoveredOutputDevices.map(\.id)
        
        if inputChanged || outputChanged {
            inputDevices = discoveredInputDevices
            outputDevices = discoveredOutputDevices
            
            print("Device change detected: \(inputDevices.count) input devices and \(outputDevices.count) output devices")
        }
        
        // Update capabilities
        updateNoiseCancellationCapability()
    }
    
    private func createAudioDevice(from deviceID: AudioDeviceID) -> AudioDevice? {
        // Get device name
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(deviceID, &propertyAddress, 0, nil, &dataSize)
        guard status == noErr else { return nil }
        
        var deviceName: CFString?
        status = AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &dataSize, &deviceName)
        guard status == noErr, let name = deviceName else { return nil }
        
        // Check if device has input streams
        propertyAddress.mSelector = kAudioDevicePropertyStreams
        propertyAddress.mScope = kAudioDevicePropertyScopeInput
        
        var inputDataSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(deviceID, &propertyAddress, 0, nil, &inputDataSize)
        let hasInput = inputDataSize > 0
        
        // Check if device has output streams
        propertyAddress.mScope = kAudioDevicePropertyScopeOutput
        var outputDataSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(deviceID, &propertyAddress, 0, nil, &outputDataSize)
        let hasOutput = outputDataSize > 0
        
        // Determine device type based on name and capabilities
        let deviceType = determineDeviceType(name: name as String, hasInput: hasInput, hasOutput: hasOutput)
        
        return AudioDevice(
            id: String(deviceID),
            name: name as String,
            type: deviceType,
            isInput: hasInput,
            isOutput: hasOutput,
            hasBuiltInMicrophone: deviceType == .builtInMicrophone
        )
    }
    
    private func determineDeviceType(name: String, hasInput: Bool, hasOutput: Bool) -> AudioDevice.AudioDeviceType {
        let lowercaseName = name.lowercased()
        
        if lowercaseName.contains("built-in") {
            if hasInput && !hasOutput {
                return .builtInMicrophone
            } else if hasOutput && !hasInput {
                return .builtInSpeaker
            }
        }
        
        if (lowercaseName.contains("headphones") || lowercaseName.contains("airpods") || lowercaseName.contains("beats")) && !hasInput {
            return .headphones
        }
        
        if lowercaseName.contains("headset") || (lowercaseName.contains("headphones") && hasInput) {
            return .headset
        }
        
        if lowercaseName.contains("microphone") && hasInput {
            return .externalMicrophone
        }
        
        if hasInput && hasOutput {
            return .headset
        } else if hasInput {
            return .externalMicrophone
        } else if hasOutput {
            return .headphones
        }
        
        return .unknown
    }
    
    private func autoSelectOptimalDevices() {
        // Auto-select the best input device (prefer built-in microphone for noise cancellation)
        if selectedInputDevice == nil {
            selectedInputDevice = inputDevices.first { $0.type == .builtInMicrophone } ??
                                 inputDevices.first { $0.type == .headset } ??
                                 inputDevices.first
        }
        
        // Auto-select the best output device (prefer external headphones)
        if selectedOutputDevice == nil {
            selectedOutputDevice = outputDevices.first { $0.type == .headphones } ??
                                  outputDevices.first { $0.type == .headset } ??
                                  outputDevices.first { $0.type == .builtInSpeaker } ??
                                  outputDevices.first
        }
        
        print("Auto-selected devices:")
        print("  Input: \(selectedInputDevice?.name ?? "None")")
        print("  Output: \(selectedOutputDevice?.name ?? "None")")
    }
    
    private func updateNoiseCancellationCapability() {
        hasWiredHeadphones = outputDevices.contains { $0.isWiredHeadphones }
        
        // Can perform noise cancellation if we have:
        // 1. A microphone available AND
        // 2. An output device available
        canPerformNoiseCancellation = !inputDevices.isEmpty && !outputDevices.isEmpty
    }
    
    func selectInputDevice(_ device: AudioDevice) {
        selectedInputDevice = device
        print("🎤 Selected input device: \(device.name) (ID: \(device.id))")
    }
    
    func selectOutputDevice(_ device: AudioDevice) {
        selectedOutputDevice = device
        print("🎧 Selected output device: \(device.name) (ID: \(device.id))")
    }
    
    // MARK: - Noise Cancellation Helpers
    
    var preferredMicrophone: AudioDevice? {
        // Prefer headset microphone over built-in microphone
        return inputDevices.first { $0.type == .headset } ?? 
               inputDevices.first { $0.type == .builtInMicrophone }
    }
    
    var preferredHeadphones: AudioDevice? {
        // Prefer wired headphones/headset
        return outputDevices.first { $0.isWiredHeadphones } ??
               outputDevices.first { $0.isOutput }
    }
    
    func requestMicrophonePermission() async -> Bool {
        // For macOS, microphone permission is handled by the system
        // When AVAudioEngine starts, it will prompt for permission if needed
        // For now, we'll assume permission is granted
        return true
    }
} 