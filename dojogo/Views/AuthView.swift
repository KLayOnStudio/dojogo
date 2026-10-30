import SwiftUI

struct AuthView: View {
    @StateObject private var authViewModel = AuthViewModel()
    @State private var showGuestInfo = false
    @State private var frameIndex = 0
    private let frames = (1...9).map { "SakuraLoading\($0)" }
    private let animTimer = Timer.publish(every: 0.12, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.1, green: 0.12, blue: 0.2).ignoresSafeArea()

                // Animated background
                Image(frames[frameIndex])
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geometry.size.width)
                    .onReceive(animTimer) { _ in
                        frameIndex = (frameIndex + 1) % frames.count
                    }

                VStack(spacing: 0) {
                    Spacer()

                    VStack(spacing: 16) {
                        // Sign Up Button
                        Button(action: {
                            authViewModel.signUp()
                        }) {
                            Text("SIGN UP")
                                .font(.pixelifyButtonLarge)
                                .foregroundColor(.black)
                                .frame(maxWidth: min(geometry.size.width * 0.7, 280))
                                .frame(height: 56)
                                .background(Color.green)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 0)
                                        .stroke(Color.white, lineWidth: 3)
                                )
                        }
                        .disabled(authViewModel.isLoading)

                        // Sign In Button
                        Button(action: {
                            authViewModel.signIn()
                        }) {
                            Text("SIGN IN")
                                .font(.pixelifyButtonLarge)
                                .foregroundColor(.black)
                                .frame(maxWidth: min(geometry.size.width * 0.7, 280))
                                .frame(height: 56)
                                .background(Color.yellow)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 0)
                                        .stroke(Color.white, lineWidth: 3)
                                )
                        }
                        .disabled(authViewModel.isLoading)

                        // Try It Button (Guest Mode)
                        Button(action: {
                            showGuestInfo = true
                        }) {
                            Text("TRY IT")
                                .font(.pixelifyButton)
                                .foregroundColor(.white)
                                .frame(maxWidth: min(geometry.size.width * 0.7, 280))
                                .frame(height: 48)
                                .background(Color.white.opacity(0.15))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 0)
                                        .stroke(Color.white.opacity(0.5), lineWidth: 2)
                                )
                        }
                        .disabled(authViewModel.isLoading)
                    }
                    .padding(.horizontal, 20)
                    .overlay(alignment: .bottom) {
                        // Opacity toggle (not a conditional insertion) so this
                        // doesn't change the VStack's intrinsic height and
                        // shift the buttons when loading starts/stops.
                        Text("LOADING...")
                            .font(.pixelifyCaption)
                            .foregroundColor(.white)
                            .opacity(authViewModel.isLoading ? 1 : 0)
                            .offset(y: 40)
                    }

                    if let errorMessage = authViewModel.errorMessage {
                        Text(errorMessage)
                            .font(.pixelifySmall)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                            .padding(.top, 24)
                    }

                    Spacer()
                        .frame(height: geometry.size.height * 0.15)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        #if DEBUG
        .onAppear {
            // Simulator testing: launch with -autoGuest to skip straight to the map
            if ProcessInfo.processInfo.arguments.contains("-autoGuest") && !authViewModel.isAuthenticated {
                // Wait until this screen can present the map
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { authViewModel.enterGuestMode() }
            }
        }
        #endif
        .fullScreenCover(isPresented: $authViewModel.isAuthenticated) {
            MainMapView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showGuestInfo) {
            GuestInfoView()
                .environmentObject(authViewModel)
        }
    }
}
