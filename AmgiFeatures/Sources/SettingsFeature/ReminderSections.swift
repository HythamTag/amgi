//
//  ReminderSections.swift
//  SettingsFeature
//

import AppShared
import DecksFeature
import Dependencies
import SubjectsFeature
import SwiftUI
import Theme
import UIKit

/// One reminder a day, and only when there is something to do. A part of the
/// page about studying.
struct ReminderSections: View {
    let store: FolderStore

    @AppStorage(StudyReminder.key) private var data = Data()
    @State private var next: ReminderNote?
    @State private var isDenied = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Dependency(\.collectionStore) private var collection

    private var reminder: StudyReminder { StudyReminder(data: data) }

    private struct LoadKey: Equatable {
        let data: Data
        let generation: Int
        let isActive: Bool
    }

    @ViewBuilder
    var body: some View {
        Section {
            Toggle(L("Remind Me to Study"), isOn: isOn)
                .accessibilityIdentifier("reminder.on")
                // On the row: a list would begin it once for each section.
                .task(id: LoadKey(data: data, generation: collection.generation, isActive: scenePhase == .active)) { await load() }
            if reminder.isOn {
                DatePicker(L("At"), selection: time, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("reminder.time")
            }
            if isDenied { denied }
        } header: {
            Text("Reminder", bundle: .module)
        } footer: {
            Text("Once a day. It stays silent when all cards are done, on your free days, and on the day of an exam.", bundle: .module)
        }
        if reminder.isOn, !isDenied { preview }
    }

    @ViewBuilder
    private var denied: some View {
        Text("Notifications for this app are off in the settings of the iPad.", bundle: .module)
            .foregroundStyle(palette.textSecondary)
        Button(L("Open Notification Settings")) {
            guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }

    private var preview: some View {
        Section {
            if let next {
                HStack(alignment: .top, spacing: AmgiSpacing.md) {
                    SettingsIconTile(systemImage: "rectangle.on.rectangle", tone: .accent)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(next.title)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(palette.textPrimary)
                        Text(next.text)
                            .foregroundStyle(palette.textSecondary)
                        Text(next.date.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textTertiary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reminder.next")
            } else {
                Text("Nothing in the next two weeks: no card is waiting.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            }
        } header: {
            Text("The Next One", bundle: .module)
        }
    }

    private var isOn: Binding<Bool> {
        Binding {
            reminder.isOn
        } set: { new in
            guard new else { return change { $0.isOn = false } }
            Task {
                // On only when it may: a switch that is on but silent would
                // be a promise it can't keep.
                isDenied = await !StudyReminders().askPermission()
                if !isDenied { change { $0.isOn = true } }
            }
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: .now) ?? .now
        } set: { new in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
            change {
                $0.hour = parts.hour ?? 18
                $0.minute = parts.minute ?? 0
            }
        }
    }

    private func change(_ edit: (inout StudyReminder) -> Void) {
        var new = reminder
        edit(&new)
        data = new.data
    }

    private func load() async {
        guard reminder.isOn else {
            next = nil
            return
        }
        isDenied = await !StudyReminders().isAllowed()
        next = (try? await StudyReminders().coming(reminder, days: store.plan.days, exams: store.reminderExams))?.first
    }
}
