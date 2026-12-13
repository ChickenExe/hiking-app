import SwiftUI

/// Shown once, on first launch: what MOSS is, location access, and trails nearby.
struct OnboardingView: View {
    private enum Step: Int, CaseIterable {
        case welcome, howItWorks, location, trails
    }

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .welcome

    var body: some View {
        ZStack {
            OnboardingBackdrop(isProminent: step == .welcome)
            VStack(spacing: 0) {
                StepDots(count: Step.allCases.count, current: step.rawValue)
                    .padding(.top, 12)
                switch step {
                case .welcome:
                    WelcomeStep { go(to: .howItWorks) }
                case .howItWorks:
                    HowItWorksStep { go(to: .location) }
                case .location:
                    LocationStep { go(to: .trails) }
                case .trails:
                    NearbyTrailsStep {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { AppSettings.shared.hasOnboarded = true }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .readableWidth()
            .transition(.opacity)
            .id(step)
        }
        .preferredColorScheme(.dark)
    }

    private func go(to next: Step) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { step = next }
    }
}

private struct OnboardingBackdrop: View {
    let isProminent: Bool

    var body: some View {
        ForestPlaceholder(seed: "welcome")
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: Color.mossForest.opacity(isProminent ? 0.1 : 0.82), location: 0),
                        .init(color: Color.mossForest.opacity(isProminent ? 0.55 : 0.92), location: 0.5),
                        .init(color: Color.mossForest, location: 0.85),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private struct StepDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color.mossLime : .white.opacity(0.3))
                    .frame(width: index == current ? 22 : 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

/// Headline, body and buttons, laid out the same on every step. The text scrolls when
/// large type doesn't fit; the buttons stay put.
private struct StepLayout<Content: View, Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 20) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Spacer(minLength: 24)
                        Text(title)
                            .font(.system(.largeTitle, weight: .semibold))
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                        Text(message)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.8))
                        content
                            .padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .bottomLeading)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 14) { actions }
        }
    }
}

private struct WelcomeStep: View {
    let onNext: () -> Void

    var body: some View {
        StepLayout(title: "Walks made for noticing", message: "Find a trail, follow it without getting lost, and keep what you see along the way.") {
            EmptyView()
        } actions: {
            Button("Get started", action: onNext)
                .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
        }
        .overlay(alignment: .topLeading) {
            Text("MOSS")
                .font(.system(size: 24, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(.white)
                .padding(.top, 24)
        }
    }
}

private struct HowItWorksStep: View {
    let onNext: () -> Void

    var body: some View {
        StepLayout(title: "How a walk works", message: "Put your phone away and look around. MOSS keeps track.") {
            VStack(alignment: .leading, spacing: 20) {
                FeatureRow(symbol: "binoculars.fill", title: "Discoveries", text: "Waterfalls, summits and other stops are ticked off as you reach them.")
                FeatureRow(symbol: "antenna.radiowaves.left.and.right.slash", title: "Works without signal", text: "Download a trail's map first and follow it anywhere.")
                FeatureRow(symbol: "book.fill", title: "Your journal", text: "Every walk is kept with its route, photos and notes.")
            }
        } actions: {
            Button("Continue", action: onNext)
                .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
        }
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.mossLime))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LocationStep: View {
    @Environment(AppModel.self) private var app
    let onNext: () -> Void

    var body: some View {
        StepLayout(title: "See where you are on the trail", message: "MOSS uses your location to guide you, find trails nearby and record your walks.") {
            VStack(alignment: .leading, spacing: 20) {
                FeatureRow(symbol: "lock.fill", title: "Your walks stay yours", text: "Routes and photos are kept on your phone.")
                FeatureRow(symbol: "location.fill", title: "Only when it's needed", text: "Location is used while the app is open and during a walk, even with the screen off.")
            }
        } actions: {
            Button("Continue") {
                Task {
                    _ = await app.location.requestAuthorization()
                    onNext()
                }
            }
            .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
        }
    }
}

private struct NearbyTrailsStep: View {
    private enum Outcome: Equatable {
        case searching, found(Int), nothing
    }

    @Environment(AppModel.self) private var app
    @State private var outcome: Outcome = .searching
    let onDone: () -> Void

    var body: some View {
        StepLayout(title: title, message: message) {
            VStack(alignment: .leading, spacing: 12) {
                switch outcome {
                case .searching:
                    ProgressView().tint(Color.mossLime).controlSize(.large)
                case .found:
                    ForEach(app.trails.found.prefix(3)) { PreviewTrail(name: $0.name, detail: $0.metaLine) }
                case .nothing:
                    ForEach(app.trails.trails.prefix(3)) { PreviewTrail(name: $0.name, detail: $0.metaLine) }
                }
            }
        } actions: {
            Button(outcome == .searching ? "Skip" : "Start exploring", action: onDone)
                .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
        }
        .task {
            guard app.location.isAuthorized, let here = await app.location.currentLocation() else {
                outcome = .nothing
                return
            }
            await app.trailSearch.search(near: here.coordinate)
            outcome = app.trailSearch.state == .finished ? .found(app.trails.found.count) : .nothing
        }
    }

    private var title: String {
        switch outcome {
        case .searching: "Looking for trails near you"
        case .found(let count): count == 1 ? "1 trail near you" : "\(count) trails near you"
        case .nothing: "You're ready to walk"
        }
    }

    private var message: String {
        switch outcome {
        case .searching: "This can take a few seconds."
        case .found: "They're waiting in Explore, closest first."
        case .nothing: "These trails on Mount Tamalpais come with the app. Use Find trails in Explore to add your own area."
        }
    }
}

private struct PreviewTrail: View {
    let name: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.headline).foregroundStyle(.white)
            Text(detail).font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.mossForestRaised))
        .accessibilityElement(children: .combine)
    }
}
