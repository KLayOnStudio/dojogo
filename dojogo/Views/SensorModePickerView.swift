import SwiftUI
import Combine

/// The sensor manager only when the sensor is available: creating it starts Bluetooth.
private final class SensorBox: ObservableObject {
    let manager: ShinaiSensorManager?
    private var forward: AnyCancellable?
    init() {
        manager = SensorMode.sensorAvailable ? ShinaiSensorManager.shared : nil
        forward = manager?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

struct SensorModePickerView: View {
    @Binding var isPresented: Bool
    @State private var selected: SensorMode = LocalStorageService.shared.getLastSensorMode()
    @State private var showSensorSetup = false
    @StateObject private var box = SensorBox()
    /// Only read once .sensor is selected, which needs the sensor available.
    private var sensor: ShinaiSensorManager { box.manager! }
    let onConfirm: (SensorMode) -> Void

    /// The shinai sensor must be connected before a session can use it.
    private var canConfirm: Bool { selected != .sensor || sensor.isConnected }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 24) {
                    Text("HOW ARE YOU\nHOLDING YOUR PHONE?")
                        .font(.pixelifyHeadline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)

                    VStack(spacing: 10) {
                        ForEach(SensorMode.allCases, id: \.self) { mode in
                            let comingSoon = mode == .sensor && !SensorMode.sensorAvailable
                            Button(action: { selected = mode }) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(mode.displayName)
                                            .font(.pixelifyBodyBold)
                                        Text(mode.detail)
                                            .font(.pixelify(size: 11))
                                            .opacity(0.7)
                                    }
                                    Spacer()
                                    if comingSoon {
                                        Text("COMING SOON")
                                            .font(.pixelify(size: 10, weight: .bold))
                                            .foregroundColor(.black)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(Color.white.opacity(0.5))
                                    } else {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 0)
                                            .stroke(selected == mode ? Color.yellow : Color.white.opacity(0.4), lineWidth: 1)
                                            .frame(width: 20, height: 20)
                                        if selected == mode {
                                            Rectangle()
                                                .fill(Color.yellow)
                                                .frame(width: 12, height: 12)
                                        }
                                    }
                                    }
                                }
                                .foregroundColor(selected == mode ? .white : .white.opacity(0.6))
                                .padding(.horizontal, 20)
                                .padding(.vertical, 16)
                                .background(selected == mode ? Color.white.opacity(0.08) : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 0)
                                        .stroke(selected == mode ? Color.yellow : Color.white.opacity(0.15), lineWidth: selected == mode ? 2 : 1)
                                )
                                .opacity(comingSoon ? 0.4 : 1)
                            }
                            .disabled(comingSoon)
                        }
                    }
                    .padding(.horizontal, 32)

                    if selected == .sensor {
                        sensorStatus
                            .padding(.horizontal, 32)
                    }
                }

                Spacer()

                Button(action: {
                    guard canConfirm else { return }
                    LocalStorageService.shared.saveLastSensorMode(selected)
                    isPresented = false
                    onConfirm(selected)
                }) {
                    Text("CONFIRM")
                        .font(.pixelifyBodyBold)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Color.yellow)
                        .overlay(
                            RoundedRectangle(cornerRadius: 0)
                                .stroke(Color.white, lineWidth: 2)
                        )
                        .opacity(canConfirm ? 1 : 0.35)
                }
                .disabled(!canConfirm)
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
            }
        }
        .onAppear {
            if selected == .sensor { sensor.connectRemembered() }
        }
        .onChange(of: selected) { _, mode in
            if mode == .sensor { sensor.connectRemembered() }
        }
        .sheet(isPresented: $showSensorSetup) {
            SensorDebugView()
        }
    }

    private var sensorStatus: some View {
        Button(action: { showSensorSetup = true }) {
            HStack(spacing: 10) {
                Circle()
                    .fill(sensor.isConnected ? Color.green : Color.white.opacity(0.3))
                    .frame(width: 8, height: 8)
                Text(sensor.isConnected
                     ? sensor.summary + (sensor.isConnected(.tsuka) ? "" : " · 1 SENSOR")
                     : sensor.onlyOptionalConnected ? "CONNECT MAIN (TSUBA)" : "NOT CONNECTED")
                    .font(.pixelify(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(sensor.isConnected ? "TEST" : "CONNECT")
                    .font(.pixelify(size: 12, weight: .bold))
                    .foregroundColor(.yellow)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white.opacity(0.2), lineWidth: 1))
        }
    }
}
