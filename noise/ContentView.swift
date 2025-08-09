//
//  ContentView.swift
//  noise
//
//  Created by Jai Raj Srivastava on 11/07/25.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = NoiseCancellationViewModel()
    
    var body: some View {
        VStack(spacing: 20) {
            headerView
            
            statusView
            
            if viewModel.isSetupComplete {
                controlsView
                deviceSelectionView
                metricsView
            } else {
                setupView
            }
            
            Spacer()
            
            deviceStatusView
        }
        .padding()
        .frame(width: 400, height: 500)
        .background(Color(.windowBackgroundColor))
    }
    
    private var headerView: some View {
        HStack {
            Image(systemName: "headphones")
                .font(.title)
                .foregroundColor(.blue)
            
            VStack(alignment: .leading) {
                Text("Noise Cancellation")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("Active noise control for wired headphones")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
    }
    
    private var statusView: some View {
        HStack {
            Circle()
                .fill(viewModel.isActive ? .green : .gray)
                .frame(width: 8, height: 8)
            
            Text(viewModel.statusMessage)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(viewModel.isActive ? .primary : .secondary)
            
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.controlBackgroundColor))
        .cornerRadius(8)
    }
    
    private var controlsView: some View {
        VStack(spacing: 16) {
            // Main toggle button
            Button(action: {
                viewModel.toggleNoiseCancellation()
            }) {
                HStack {
                    Image(systemName: viewModel.isActive ? "stop.fill" : "play.fill")
                    Text(viewModel.isActive ? "Stop Noise Cancellation" : "Start Noise Cancellation")
                }
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(viewModel.isActive ? .red : .blue)
                .cornerRadius(10)
            }
            .disabled(!viewModel.canStart)
            
            // Secondary controls
            if viewModel.isActive {
                HStack {
                    Button("Calibrate") {
                        viewModel.calibrateNoiseCancellation()
                    }
                    .buttonStyle(.bordered)
                    
                    Spacer()
                    
                    Button("Refresh Devices") {
                        viewModel.refreshDevices()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
    
    private var deviceSelectionView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio Devices")
                .font(.headline)
            
            VStack(alignment: .leading, spacing: 8) {
                // Input device selection
                HStack {
                    Text("Microphone:")
                        .font(.subheadline)
                        .frame(width: 90, alignment: .leading)
                    
                    Picker("Input Device", selection: Binding(
                        get: { viewModel.selectedMicrophone },
                        set: { newValue in
                            if let device = newValue {
                                viewModel.selectInputDevice(device)
                            }
                        }
                    )) {
                        ForEach(viewModel.availableInputDevices, id: \.id) { device in
                            HStack {
                                deviceIcon(for: device)
                                Text(device.name)
                            }
                            .tag(device as AudioDevice?)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                // Output device selection
                HStack {
                    Text("Output:")
                        .font(.subheadline)
                        .frame(width: 90, alignment: .leading)
                    
                    Picker("Output Device", selection: Binding(
                        get: { viewModel.selectedHeadphones },
                        set: { newValue in
                            if let device = newValue {
                                viewModel.selectOutputDevice(device)
                            }
                        }
                    )) {
                        ForEach(viewModel.availableOutputDevices, id: \.id) { device in
                            HStack {
                                deviceIcon(for: device)
                                Text(device.name)
                            }
                            .tag(device as AudioDevice?)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                // Configuration recommendation
                if let input = viewModel.selectedMicrophone, let output = viewModel.selectedHeadphones {
                    configurationRecommendation(input: input, output: output)
                }
            }
        }
        .padding()
        .background(Color(.controlBackgroundColor))
        .cornerRadius(8)
    }
    
    private func deviceIcon(for device: AudioDevice) -> some View {
        Image(systemName: iconName(for: device))
            .foregroundColor(iconColor(for: device))
    }
    
    private func iconName(for device: AudioDevice) -> String {
        switch device.type {
        case .builtInMicrophone:
            return "mic.fill"
        case .builtInSpeaker:
            return "speaker.wave.2.fill"
        case .headphones:
            return "headphones"
        case .headset:
            return "headphones"
        case .externalMicrophone:
            return "mic.circle"
        case .externalSpeaker:
            return "speaker.circle"
        case .unknown:
            return "questionmark.circle"
        }
    }
    
    private func iconColor(for device: AudioDevice) -> Color {
        switch device.type {
        case .builtInMicrophone, .builtInSpeaker:
            return .blue
        case .headphones, .headset:
            return .green
        case .externalMicrophone, .externalSpeaker:
            return .orange
        case .unknown:
            return .gray
        }
    }
    
    private func configurationRecommendation(input: AudioDevice, output: AudioDevice) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if input.type == .builtInMicrophone && output.type == .headphones {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Optimal for noise cancellation")
                        .font(.caption)
                        .foregroundColor(.green)
                }
            } else if input.type == .headset && output.type == .headset {
                HStack {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(.blue)
                    Text("Using headset mic and speakers")
                        .font(.caption)
                        .foregroundColor(.blue)
                }
            } else {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text("For best results, use built-in mic + external headphones")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(.top, 4)
    }

    private var metricsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Audio Metrics")
                .font(.headline)
            
            HStack {
                VStack(alignment: .leading) {
                    Text("Noise Level")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(viewModel.formattedNoiseLevel)
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.medium)
                }
                
                Spacer()
                
                VStack(alignment: .trailing) {
                    Text("Latency")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(viewModel.formattedLatency)
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.medium)
                }
            }
            
            // Noise level indicator
            ProgressView(value: min(abs(viewModel.noiseLevelDb) / 60.0, 1.0))
                .progressViewStyle(LinearProgressViewStyle())
                .tint(viewModel.isActive ? .green : .gray)
        }
        .padding()
        .background(Color(.controlBackgroundColor))
        .cornerRadius(8)
    }
    
    private var setupView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Setup Required")
                .font(.headline)
            
            VStack(alignment: .leading, spacing: 8) {
                setupItemView(
                    title: "Microphone Permission",
                    isComplete: viewModel.hasPermission,
                    action: {
                        Task {
                            await viewModel.requestMicrophonePermission()
                        }
                    }
                )
                
                setupItemView(
                    title: "Wired Headphones",
                    isComplete: viewModel.hasWiredHeadphones,
                    action: nil
                )
                
                setupItemView(
                    title: "Audio Input Available",
                    isComplete: !viewModel.availableInputDevices.isEmpty,
                    action: {
                        viewModel.refreshDevices()
                    }
                )
            }
        }
        .padding()
        .background(Color(.controlBackgroundColor))
        .cornerRadius(8)
    }
    
    private func setupItemView(title: String, isComplete: Bool, action: (() -> Void)?) -> some View {
        HStack {
            Image(systemName: isComplete ? "checkmark.circle.fill" : "circle")
                .foregroundColor(isComplete ? .green : .gray)
            
            Text(title)
                .font(.body)
            
            Spacer()
            
            if let action = action, !isComplete {
                Button("Fix") {
                    action()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
    
    private var deviceStatusView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Device Status")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Text(viewModel.deviceStatusSummary)
                .font(.caption)
                .foregroundColor(.secondary)
            
            if let microphone = viewModel.selectedMicrophone {
                Text("🎤 \(microphone.displayName)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            if let headphones = viewModel.selectedHeadphones {
                Text("🎧 \(headphones.displayName)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }
}

#Preview {
    ContentView()
}
