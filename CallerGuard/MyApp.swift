import SwiftUI

@main struct MyApp: App {
    @StateObject private var blocks = BlockStore()
    @StateObject private var settings = AppSettings()
    @State private var showSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(blocks)
                    .environmentObject(settings)

                if showSplash {
                    SplashView()
                        .environmentObject(settings)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .preferredColorScheme(settings.theme.colorScheme)
            .environment(\.locale, settings.language.locale)
            .task {
                try? await Task.sleep(for: .milliseconds(3100))
                withAnimation(.easeOut(duration: 0.35)) {
                    showSplash = false
                }
            }
        }
    }
}

struct SplashView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var appear = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.20, blue: 0.48),
                    Color(red: 0.05, green: 0.11, blue: 0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                Image("LaunchIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 20, y: 10)

                VStack(spacing: 6) {
                    Text(AppInfo.displayName)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(settings.text("Call & Prefix Blocker"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .scaleEffect(appear ? 1.0 : 0.88)
            .opacity(appear ? 1.0 : 0.0)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                    appear = true
                }
            }
        }
    }
}
