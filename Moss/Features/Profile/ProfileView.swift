import CoreLocation
import SwiftData
import SwiftUI

/// Lifetime totals and preferences.
struct ProfileView: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<WalkRecord> { $0.isCompleted == true }) private var walks: [WalkRecord]
    @State private var showsReminder = false
    @State private var confirmsErase = false

    var body: some View {
        @Bindable var settings = AppSettings.shared

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(size: 54)
                        TextField("Your name", text: $settings.name)
                            .font(.title3.weight(.semibold))
                            .textContentType(.name)
                            .submitLabel(.done)
                    }
                    .padding(.vertical, 4)
                }

                Section("All time") {
                    LifetimeTotals(totals: WalkTotals(walks))
                }

                Section("Preferences") {
                    Picker("Units", selection: $settings.units) {
                        ForEach(UnitSystem.allCases) { Text($0.label).tag($0) }
                    }
                    Button { showsReminder = true } label: {
                        LabeledContent("Walk reminder", value: settings.reminder.summary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Picker("Map", selection: $settings.mapLayer) {
                        ForEach(MapLayer.allCases) { Text($0.label).tag($0) }
                    }
                    LocationRow()
                    NavigationLink {
                        OfflineMapsView()
                    } label: {
                        LabeledContent("Offline maps", value: app.offlineMaps.totalBytes.formatted(.byteCount(style: .file)))
                    }
                }

                Section {
                    LabeledContent("Backup", value: app.sync.statusDescription)
                    if let last = app.sync.lastSyncedAt, app.sync.isConfigured {
                        LabeledContent("Last synced", value: last.formatted(.relative(presentation: .named)))
                    }
                    if app.sync.isConfigured {
                        Button("Sync now") { Task { await app.sync.syncNow() } }
                    }
                    Button("Delete all walks", role: .destructive) { confirmsErase = true }
                        .disabled(walks.isEmpty)
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Walks, notes and photos are stored on this phone.")
                }

                Section {
                    NavigationLink("About MOSS") { AboutView() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.mossPaper)
            .navigationTitle("Profile")
            .sheet(isPresented: $showsReminder) { ReminderSheet() }
            .alert("Delete all walks?", isPresented: $confirmsErase) {
                Button("Delete all", role: .destructive) { app.deleteAllWalks() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every walk, note and photo in MOSS will be deleted, including a walk you saved for later. This can't be undone.")
            }
        }
    }
}

private struct LifetimeTotals: View {
    let totals: WalkTotals

    var body: some View {
        let distance = Format.distanceParts(totals.distanceMeters)
        let time = Format.durationParts(totals.durationSeconds)
        let elevation = Format.elevationParts(totals.elevationGainMeters)
        VStack(spacing: 18) {
            HStack(spacing: 0) {
                StatCell(value: "\(totals.walks)", unit: "", label: "Walks", foreground: .mossInk)
                StatCell(value: distance.value, unit: distance.unit, label: "Distance", foreground: .mossInk)
                StatCell(value: time.value, unit: time.unit, label: "Time", foreground: .mossInk)
            }
            HStack(spacing: 0) {
                StatCell(value: "\(totals.trails)", unit: "", label: "Trails", foreground: .mossInk)
                StatCell(value: elevation.value, unit: elevation.unit, label: "Climbed", foreground: .mossInk)
                StatCell(value: "\(totals.discoveries)", unit: "", label: "Discoveries", foreground: .mossInk)
            }
        }
        .padding(.vertical, 10)
    }
}

private struct LocationRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if app.location.authorization == .notDetermined {
                Task { _ = await app.location.requestAuthorization() }
            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        } label: {
            LabeledContent("Location", value: status)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var status: String {
        switch app.location.authorization {
        case .authorizedAlways, .authorizedWhenInUse: "On"
        case .notDetermined: "Not set up"
        default: "Off"
        }
    }
}

extension WalkReminder {
    /// "Saturday, 9:00 AM" or "Off".
    var summary: String {
        guard isOn else { return "Off" }
        let calendar = Calendar.current
        let day = calendar.standaloneWeekdaySymbols[(weekday - 1) % 7]
        return "\(day), \(time.formatted(date: .omitted, time: .shortened))"
    }

    /// The reminder's time on an arbitrary day, for pickers.
    var time: Date {
        get { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            hour = parts.hour ?? 9
            minute = parts.minute ?? 0
        }
    }
}

/// Sets the weekly walk reminder. Opened from Profile and the bell on Explore.
struct ReminderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft = AppSettings.shared.reminder
    @State private var isDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Weekly reminder", isOn: $draft.isOn)
                        .tint(Color(hex: 0x6E8B57))
                    if draft.isOn {
                        Picker("Day", selection: $draft.weekday) {
                            ForEach(weekdays, id: \.self) { weekday in
                                Text(Calendar.current.standaloneWeekdaySymbols[weekday - 1]).tag(weekday)
                            }
                        }
                        DatePicker("Time", selection: $draft.time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("A nudge to get outside, once a week.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.mossPaper)
            .navigationTitle("Walk reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                }
            }
            .alert("Notifications are off", isPresented: $isDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Turn on notifications for MOSS in Settings to get a reminder.")
            }
        }
        .presentationDetents([.medium])
    }

    /// 1...7 starting from the user's first day of the week.
    private var weekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    private func save() async {
        if await ReminderScheduler.apply(draft) {
            AppSettings.shared.reminder = draft
            dismiss()
        } else {
            AppSettings.shared.reminder.isOn = false
            isDenied = true
        }
    }
}
