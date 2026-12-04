import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum FablePagePanEvent {
    case changed(CGFloat)
    case ended(translation: CGFloat, velocity: CGFloat)
    case cancelled
}

struct FableCard: View {
    let fable: Fable
    let locked: Bool
    let isCurrent: Bool
    let markedRead: Bool
    let onMarkRead: () -> Void
    let onTap: () -> Void
    let onPagePan: (FablePagePanEvent) -> Void
    @EnvironmentObject private var speech: SpeechService
    @ScaledMetric(relativeTo: .title2) private var storyTitleSize = 25.0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: fable.coverColors.map { Color(hex: $0) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    cover
                    title
                    content
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 90) // clear the page dots and swipe hint
                #if canImport(UIKit)
                .background(FablePagePan(isCurrent: isCurrent, onEvent: onPagePan)
                    .allowsHitTesting(false))
                #endif
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }

    @ViewBuilder private var cover: some View {
        if let cover = loadCover(fable.coverImage) {
            cover
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 300)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                .padding(.horizontal, 24)
                .accessibilityHidden(true)
        } else {
            Text(fable.coverEmoji)
                .font(.system(size: 64))
                .padding(.top, 8)
                .accessibilityHidden(true)
        }
    }

    private var title: some View {
        Text(fable.title)
            .font(.system(size: storyTitleSize, weight: .bold, design: .serif))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
    }

    @ViewBuilder private var content: some View {
        if locked {
            lockPanel
        } else {
            bodyText
        }
    }

    private func loadCover(_ name: String?) -> Image? {
        guard let name, let url = Bundle.main.url(forResource: name, withExtension: "jpg") else { return nil }
        #if os(iOS)
        if let ui = UIImage(contentsOfFile: url.path) { return Image(uiImage: ui) }
        #else
        if let ns = NSImage(contentsOfFile: url.path) { return Image(nsImage: ns) }
        #endif
        return nil
    }

    private var bodyText: some View {
        VStack(spacing: 16) {
            ForEach(Array(fable.body.enumerated()), id: \.offset) { _, para in
                Text(para)
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
            }

            moralPill

            Button(action: onMarkRead) {
                Label(L10n.t(markedRead ? "fable_marked_read" : "mark_fable_read"),
                      systemImage: markedRead ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .tint(.white)
            .disabled(markedRead || !isCurrent)

            // Narrator choice: persists via SpeechService (UserDefaults).
            HStack(spacing: 8) {
                voiceButton(key: "v1", label: L10n.t("female_voice"), icon: "person.wave.2")
                voiceButton(key: "v2", label: L10n.t("male_voice"), icon: "waveform")
            }

            Button {
                speech.speak(fableID: fable.id, text: fable.body.joined(separator: " "))
            } label: {
                Label(
                    speech.isSpeaking ? L10n.t("stop") : L10n.t("read_aloud"),
                    systemImage: speech.isSpeaking ? "stop.fill" : "speaker.wave.2.fill"
                )
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(.white.opacity(0.15), in: Capsule())
                .foregroundStyle(.white)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(speech.isSpeaking ? "Stop reading aloud" : "Read this fable aloud")
        }
    }

    private func voiceButton(key: String, label: String, icon: String) -> some View {
        let selected = speech.voiceKey == key
        // Selected adds ".fill" only when the base symbol supports it.
        let symbol = selected && !icon.hasSuffix(".fill") ? icon + ".fill" : icon
        return Button {
            if speech.voiceKey != key {
                speech.stop()          // switch narrator cleanly mid-story
                speech.voiceKey = key
            }
        } label: {
            Label(label, systemImage: symbol)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(selected ? .white.opacity(0.3) : .white.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.9 : 0.25), lineWidth: 1))
                .foregroundStyle(.white)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) narrator")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var moralPill: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.book.closed")
            Text(fable.moral)
        }
        .font(.subheadline.italic())
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.white.opacity(0.15), in: Capsule())
        .foregroundStyle(.white)
    }

    private var lockPanel: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.8))
            Text(L10n.t("locked_title"))
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(L10n.t("locked_body"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 8)
    }
}

#if canImport(UIKit)
/// A second pan on the native story scroll view. It may only begin if the
/// touch landed at the relevant edge, before this swipe can move the text.
private struct FablePagePan: UIViewRepresentable {
    let isCurrent: Bool
    let onEvent: (FablePagePanEvent) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ScrollProbe {
        let probe = ScrollProbe()
        probe.coordinator = context.coordinator
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: ScrollProbe, context: Context) {
        context.coordinator.isCurrent = isCurrent
        context.coordinator.onEvent = onEvent
        probe.attachIfPossible()
    }

    static func dismantleUIView(_ probe: ScrollProbe, coordinator: Coordinator) {
        probe.coordinator = nil
        coordinator.attach(to: nil)
    }

    final class ScrollProbe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfPossible()
        }

        func attachIfPossible() {
            var ancestor = window == nil ? nil : superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            coordinator?.attach(to: ancestor as? UIScrollView)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isCurrent = false
        var onEvent: ((FablePagePanEvent) -> Void)?
        private weak var scrollView: UIScrollView?
        private var startedAtTop = false
        private var startedAtBottom = false
        private var direction: CGFloat = 0
        private lazy var pan: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
            gesture.delegate = self
            gesture.maximumNumberOfTouches = 1
            gesture.cancelsTouchesInView = false
            return gesture
        }()

        func attach(to view: UIScrollView?) {
            guard view !== scrollView else { return }
            scrollView?.removeGestureRecognizer(pan)
            scrollView = view
            view?.addGestureRecognizer(pan)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isCurrent, let scrollView else { return false }
            let top = -scrollView.adjustedContentInset.top
            let bottom = max(top, scrollView.contentSize.height - scrollView.bounds.height
                             + scrollView.adjustedContentInset.bottom)
            let y = scrollView.contentOffset.y
            startedAtTop = y <= top + 1
            startedAtBottom = y >= bottom - 1
            return startedAtTop || startedAtBottom
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let velocity = pan.velocity(in: nil)
            guard isCurrent, abs(velocity.y) > abs(velocity.x) else { return false }
            direction = velocity.y > 0 ? 1 : -1
            return direction > 0 ? startedAtTop : startedAtBottom
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other === scrollView?.panGestureRecognizer
        }

        @objc private func handlePan() {
            guard isCurrent else { return }
            // Window coordinates stay stable as the pager moves the card.
            let y = pan.translation(in: nil).y
            let translation = max(0, direction * y) * direction
            switch pan.state {
            case .began, .changed:
                onEvent?(.changed(abs(translation) >= 20 ? translation : 0))
            case .ended:
                onEvent?(.ended(translation: translation, velocity: pan.velocity(in: nil).y))
            case .cancelled, .failed:
                onEvent?(.cancelled)
            default:
                break
            }
        }
    }
}
#endif

// MARK: - Hex colour support

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        let r: Double, g: Double, b: Double
        if s.count == 6, let v = UInt64(s, radix: 16) {
            r = Double((v >> 16) & 0xFF) / 255
            g = Double((v >> 8) & 0xFF) / 255
            b = Double(v & 0xFF) / 255
        } else {
            r = 0.2; g = 0.2; b = 0.3
        }
        self.init(red: r, green: g, blue: b)
    }
}
