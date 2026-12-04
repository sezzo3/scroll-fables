import SwiftUI

/// Bedtime sheet — the approved sleep features in one place:
///  · story-count timer (shared with the feed via SleepTimerStore — audit M4)
///  · sleep timer in MINUTES (app-lifetime store, survives language rebuilds — M3)
///  · Sleep Mode (dim overlay while audio keeps playing, incl. lock screen)
///  · parent bedtime reminder — LOCAL notification, scheduled on-device.
struct BedtimeSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var l10n: L10n
    @EnvironmentObject private var timerStore: SleepTimerStore
    @EnvironmentObject private var reminderStore: ReminderStore
    @AppStorage("sleepModeEnabled") private var sleepMode = false
    @State private var gateRequest: ParentDestination?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {

                    group(title: L10n.t("bedtime_menu_header")) {
                        capsulePicker(
                            // Owner 2026-11-24: count range extended to 10.
                            items: [(0, L10n.t("no_timer"))] + (1...10).map { ($0, $0 == 1 ? L10n.t("one_story") : L10n.t("n_stories", "\($0)")) },
                            selection: timerStore.storiesLeft
                        ) { timerStore.armStories($0) }
                    }

                    group(title: L10n.t("minutes_header")) {
                        capsulePicker(
                            // Owner 2026-11-24: 45 min … 2 h added.
                            items: [(0, L10n.t("no_timer")), (10, L10n.t("n_minutes", "10")),
                                    (20, L10n.t("n_minutes", "20")), (30, L10n.t("n_minutes", "30")),
                                    (45, L10n.t("n_minutes", "45")), (60, L10n.t("hour_1")),
                                    (90, L10n.t("hour_1_5")), (120, L10n.t("hour_2"))],
                            selection: timerStore.minutesLeft
                        ) { timerStore.armMinutes($0) }
                    }

                    group(title: L10n.t("sleep_mode")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(L10n.t("sleep_mode"), isOn: $sleepMode)
                                .font(.subheadline.weight(.medium))
                                .tint(.accentColor)
                            Text(L10n.t("sleep_mode_desc"))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }

                    group(title: L10n.t("reminder_header")) {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(L10n.t("reminder_enable"), isOn: Binding(
                                get: { reminderStore.enabled },
                                set: { enabled in
                                    if enabled { gateRequest = .enableReminder }
                                    else { reminderStore.disable() }
                                }
                            ))
                            .font(.subheadline.weight(.medium))
                            .tint(.accentColor)

                            if reminderStore.permissionDenied || reminderStore.schedulingFailed {
                                Text(L10n.t(reminderStore.permissionDenied ? "reminder_need_permission" : "reminder_schedule_failed"))
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            if reminderStore.enabled {
                                DatePicker("", selection: $reminderStore.time, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .font(.subheadline)
                            }
                        }
                    }

                    Button(L10n.t("done")) { dismiss() }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                        .padding(.top, 6)
                }
                .padding(20)
            }
            .navigationTitle(L10n.t("bedtime"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("done")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { reminderStore.refresh() }
        .parentGate($gateRequest, onReminder: { reminderStore.enableAfterParentApproval() })
    }

    // MARK: - Style helpers

    private func group(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .letterSpacing(1.2)
                .foregroundStyle(.white.opacity(0.55))
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }

    private func capsulePicker(items: [(Int, String)], selection: Int,
                               action: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.0) { value, label in
                    Button {
                        action(value)
                    } label: {
                        Text(label)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                value == selection ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.white.opacity(0.12)),
                                in: Capsule()
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
