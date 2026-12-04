import SwiftUI

/// Each protected action needs a fresh, uninterrupted hold or an accessible
/// adult-reading challenge. Activating a control is not itself approval.
struct ParentalGateView: View {
    let onPass: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var l10n: L10n
    @State private var progress: CGFloat = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var holdID: UUID?
    @State private var passed = false
    @State private var visible = false
    @State private var challenge: Int?
    @State private var answer = ""
    @State private var wrongAnswer = false
    @AccessibilityFocusState(for: .voiceOver) private var promptFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 44))
                    .accessibilityHidden(true)
                Text(L10n.t("gate_title")).font(.title2.bold())
                if let challenge {
                    Text(L10n.t("gate_code_prompt", spelledOut(challenge)))
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("parentGatePrompt")
                        .accessibilityFocused($promptFocused)
                        .onAppear { promptFocused = true }
                    if wrongAnswer {
                        Text(L10n.t("gate_code_wrong")).foregroundStyle(.orange)
                    }
                    TextField(L10n.t("gate_code_input"), text: $answer)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.t("gate_code_check")) { checkAnswer() }
                        .disabled(answer.isEmpty)
                } else {
                    Text(L10n.t("gate_body"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    holdButton
                    Button(L10n.t("gate_code_start")) { newChallenge() }
                        .disabled(holdID != nil)
                }
                Button(L10n.t("done")) { dismiss() }
                    .disabled(holdID != nil)
                    .accessibilityIdentifier("parentGateCancel")
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.09, green: 0.09, blue: 0.13).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(holdID != nil)
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            resetVerification()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { resetVerification() }
        }
    }

    private var holdButton: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 10)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(L10n.t("gate_hold"))
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(18)
            HoldSurface(onStart: startHold, onCancel: cancelHold)
        }
        .frame(width: 148, height: 148)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("gate_hold"))
        .accessibilityIdentifier("parentGateHold")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { newChallenge() }
    }

    private var canVerify: Bool {
        visible && !passed && scenePhase == .active && UIApplication.shared.applicationState == .active
    }

    private func startHold() {
        guard canVerify, holdID == nil, challenge == nil else { return }
        let id = UUID()
        let clock = ContinuousClock()
        let start = clock.now
        holdID = id
        holdTask = Task { @MainActor in
            do {
                for step in 1...30 {
                    try await clock.sleep(until: start.advanced(by: .milliseconds(step * 100)))
                    guard !Task.isCancelled, holdID == id, canVerify else { return }
                    progress = CGFloat(step) / 30
                }
                passGate()
            } catch {
                // Cancellation is expected on touch-up, interruption or dismissal.
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        holdID = nil
        progress = 0
    }

    private func resetVerification() {
        cancelHold()
        challenge = nil
        answer = ""
        wrongAnswer = false
    }

    private func newChallenge() {
        guard canVerify, holdID == nil else { return }
        challenge = Int.random(in: 1_000...9_999)
        answer = ""
        wrongAnswer = false
    }

    private func spelledOut(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: l10n.language == "en" ? "en_GB" : l10n.language)
        formatter.numberStyle = .spellOut
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }

    private func checkAnswer() {
        guard canVerify, let challenge else { return }
        let digits = answer.compactMap(\.wholeNumberValue)
        guard digits.count == 4, digits.count == answer.count,
              digits.allSatisfy({ (0...9).contains($0) }),
              digits.map(String.init).joined() == String(challenge) else {
            answer = ""
            wrongAnswer = true
            UIAccessibility.post(notification: .announcement, argument: L10n.t("gate_code_wrong"))
            return
        }
        passGate()
    }

    private func passGate() {
        guard canVerify else { return }
        passed = true
        resetVerification()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onPass()
        dismiss()
    }
}

/// Raw touch tracking delivers cancellation as well as release. Moving
/// outside the circle cancels; only a fresh touch can start a new hold.
private struct HoldSurface: UIViewRepresentable {
    let onStart: () -> Void
    let onCancel: () -> Void

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.onStart = onStart
        view.onCancel = onCancel
    }

    final class Surface: UIView {
        var onStart: (() -> Void)?
        var onCancel: (() -> Void)?
        private weak var touch: UITouch?

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            UIBezierPath(ovalIn: bounds).contains(point)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard touch == nil, let first = touches.first else { return }
            touch = first
            onStart?()
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch, touches.contains(touch) else { return }
            let samples = event?.coalescedTouches(for: touch) ?? []
            guard !point(inside: touch.location(in: self), with: event) ||
                  samples.contains(where: { !point(inside: $0.location(in: self), with: event) }) else { return }
            end(touches)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }

        private func end(_ touches: Set<UITouch>) {
            guard let touch, touches.contains(touch) else { return }
            self.touch = nil
            onCancel?()
        }
    }
}

/// Consume a successful challenge only after its sheet has closed. Dismissing
/// without verification never produces a destination.
enum ParentDestination: Equatable {
    case paywall
    case restorePurchases
    case enableReminder
    case external(URL)

    static let privacy = Self.external(URL(string: "https://thecurtain.online/app-privacy/")!)
    static let terms = Self.external(URL(string: "https://thecurtain.online/app-terms/")!)
}

extension View {
    func parentGate(_ request: Binding<ParentDestination?>, onPaywall: @escaping () -> Void = {},
                    onReminder: @escaping () -> Void = {}) -> some View {
        modifier(ParentGatePresentation(request: request, onPaywall: onPaywall, onReminder: onReminder))
    }
}

private struct ParentGatePresentation: ViewModifier {
    @Binding var request: ParentDestination?
    let onPaywall: () -> Void
    let onReminder: () -> Void
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var store: StoreManager
    @State private var authorised: ParentDestination?

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { request != nil },
            set: { if !$0 { request = nil } }
        ), onDismiss: {
            let destination = authorised
            authorised = nil
            request = nil
            switch destination {
            case .paywall: onPaywall()
            case .enableReminder: onReminder()
            case .restorePurchases:
                Task { await store.restoreFromDrawer() }
            case .external(let url): openURL(url)
            case nil: break
            }
        }) {
            ParentalGateView { authorised = request }
        }

    }
}
