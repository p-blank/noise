import Foundation
import AVFoundation

struct AudioDevice: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let type: AudioDeviceType
    let isInput: Bool
    let isOutput: Bool
    let hasBuiltInMicrophone: Bool
    
    enum AudioDeviceType {
        case builtInMicrophone
        case builtInSpeaker
        case headphones
        case headset // headphones with microphone
        case externalMicrophone
        case externalSpeaker
        case unknown
    }
    
    init(id: String, name: String, type: AudioDeviceType, isInput: Bool, isOutput: Bool, hasBuiltInMicrophone: Bool) {
        self.id = id
        self.name = name
        self.type = type
        self.isInput = isInput
        self.isOutput = isOutput
        self.hasBuiltInMicrophone = hasBuiltInMicrophone
    }
    
    var displayName: String {
        switch type {
        case .builtInMicrophone:
            return "Built-in Microphone"
        case .builtInSpeaker:
            return "Built-in Speakers"
        case .headphones:
            return "Headphones"
        case .headset:
            return "Headset"
        case .externalMicrophone:
            return "External Microphone"
        case .externalSpeaker:
            return "External Speaker"
        case .unknown:
            return name
        }
    }
    
    var isWiredHeadphones: Bool {
        return type == .headphones || type == .headset
    }
    
    var canCancelNoise: Bool {
        // Can cancel noise if we have both input and output capability
        // or if it's a headset/headphones with a separate microphone available
        return isWiredHeadphones && (hasBuiltInMicrophone || type == .headset)
    }
} 