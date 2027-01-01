//
//  CountdownDetailsView.swift
//  touchtime
//
//  Created on 23/08/2026.
//

import SwiftUI
import UIKit
import PhotosUI

/// Countdown details: a form used to create a new countdown or edit an
/// existing one, with a live preview card, a title plus a calendar date
/// picker.
struct CountdownDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(CountdownStore.self) private var countdownStore
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @AppStorage("use24HourFormat") private var use24HourFormat = false
    /// Scheduled messages are a Lifetime feature: without it the row is
    /// locked and opens the store. So is adding a countdown past the free
    /// limit (see `hasReachedFreeLimit`).
    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    // Time Display settings from the countdown sheet, used by the Share menu.
    @AppStorage("countdownShowYears") private var showYears = false
    @AppStorage("countdownShowMonths") private var showMonths = false
    @AppStorage("countdownShowDays") private var showDays = true

    let onSave: (String, Date, String?, Data?, CountdownItem.PhotoCrop?, Bool, CountdownItem.RepeatFrequency, Date?, WorldClock?, Int, CountdownItem.ReminderKind, CountdownItem.LinkedContact?, String?, Date?) -> Void
    let onDelete: (() -> Void)?
    private let original: CountdownItem?
    /// A countdown shared from another phone, opened to be added here. It
    /// has no bottom bar: Share, Pause and Pin come once it is added.
    private let isReceived: Bool

    @State private var title: String
    @State private var targetDate: Date
    @State private var emoji: String?
    @State private var photoData: Data?
    @State private var photoCrop: CountdownItem.PhotoCrop?
    @State private var isPinned: Bool
    @State private var repeatFrequency: CountdownItem.RepeatFrequency
    @State private var reminderEnabled: Bool
    @State private var reminderTime: Date
    /// The city whose clock the reminder time is set on; nil for local.
    @State private var reminderCity: WorldClock?
    @State private var reminderLeadDays: Int
    @State private var reminderKind: CountdownItem.ReminderKind
    /// The one contact linked to this countdown; nil until one is picked.
    @State private var contact: CountdownItem.LinkedContact?
    /// Message for the contact, typed in the row under theirs; the Message
    /// button opens Messages with it filled in. Cleared with the contact.
    @State private var scheduledMessage: String
    /// When counting was paused, set from the bottom bar; nil while it
    /// counts. Kept as is while the date changes, and saved only while it
    /// still holds (see `draftPausedAt`).
    @State private var pausedAt: Date?
    @State private var showDiscardDialog = false
    @State private var showCoverPicker = false
    @State private var showContactPicker = false
    @State private var showLifetimeStore = false
    @State private var showShareImageSheet = false
    @State private var showNotificationPermissionAlert = false
    @State private var showAlarmPermissionAlert = false
    @State private var showReminderTimeSheet = false
    // Custom repeat sheet: the wheels edit these and confirm applies them
    // to `repeatFrequency`, so cancelling leaves the frequency untouched.
    @State private var showCustomRepeatSheet = false
    @State private var customRepeatInterval = 2
    @State private var customRepeatUnit: CountdownItem.RepeatFrequency.Unit = .week
    /// Bumped on every emoji pick in the cover sheet; the preview card
    /// plays one particle burst per change.
    @State private var emojiParticleBurst = 0
    /// Bottom of the preview card in `detailsFormSpace`, where the cover
    /// glow behind the form fades out. Nil until the card is laid out.
    @State private var previewCardBottom: CGFloat?
    /// True once the form has scrolled up from its top: the Preview header
    /// blurs out rather than riding up under the preview card.
    @State private var isFormScrolled = false
    /// The text field holding the keyboard, if any. Set to nil to drop the
    /// keyboard before a sheet or picker comes up.
    @FocusState private var focusedField: FocusedField?

    /// The editor's text fields.
    private enum FocusedField {
        case title
        case scheduledMessage
    }

    // Space page state: the page currently swiped to, plus the entry
    // sheets behind the Space add button.
    // A nil scroll target lets the pager start at its leading edge without
    // issuing a scroll-to-id while the sheet is still establishing its size.
    @State private var scrolledTab: EditorTab? = nil
    @State private var showAddNoteSheet = false
    @State private var showSpacePhotoPicker = false
    @State private var spacePhotoItems: [PhotosPickerItem] = []
    /// Set once Face ID lets the user into a locked Space, and kept while the
    /// editor stays open, through swipes to the Detail page and back. Going
    /// out of the app clears it; closing the editor drops it.
    @State private var isSpaceUnlocked = false
    /// Face ID is up for the Space; another request waits it out.
    @State private var isUnlockingSpace = false
    /// Why Face ID couldn't be set up for the Space, shown in an alert.
    @State private var spaceLockIssue: SpaceLock.SetupIssue?

    /// Pages of the editor for an existing countdown.
    private enum EditorTab: CaseIterable {
        case detail
        case space
    }

    private var isEditing: Bool {
        original != nil
    }

    /// This countdown's Space opens only with Face ID.
    private var isSpaceLockEnabled: Bool {
        guard let original else { return false }
        return CountdownSpaceStore.shared.isLocked(original.id)
    }

    /// The Space page is behind its lock right now.
    private var isSpaceLocked: Bool {
        isSpaceLockEnabled && !isSpaceUnlocked
    }

    /// A new countdown past the free limit, without Lifetime: the add
    /// button opens the store instead. The countdown sheet doesn't open
    /// the editor then, but a countdown shared from another phone does.
    private var hasReachedFreeLimit: Bool {
        !isEditing && !hasLifetimeAccess && countdownStore.countdowns.count >= CountdownStore.freeCountdownLimit
    }

    private var isShowingSpace: Bool {
        isEditing && selectedTab == .space
    }

    private var selectedTab: EditorTab {
        scrolledTab ?? .detail
    }

    /// Edits `countdown`, or creates a new countdown when it is nil. A new
    /// one starts from `draft` when given (a countdown shared from another
    /// phone), otherwise from the defaults.
    init(countdown: CountdownItem? = nil, draft: CountdownItem? = nil, onDelete: (() -> Void)? = nil, onSave: @escaping (String, Date, String?, Data?, CountdownItem.PhotoCrop?, Bool, CountdownItem.RepeatFrequency, Date?, WorldClock?, Int, CountdownItem.ReminderKind, CountdownItem.LinkedContact?, String?, Date?) -> Void) {
        self.onSave = onSave
        self.onDelete = onDelete
        self.original = countdown
        self.isReceived = countdown == nil && draft != nil
        let initial = countdown ?? draft
        _title = State(initialValue: initial?.title ?? "")

        // New countdowns default to tomorrow at 10:00 AM.
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
        let defaultDate = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        _targetDate = State(initialValue: initial?.targetDate ?? defaultDate)

        // Every countdown has a cover: a new one starts with a random common
        // event emoji.
        let hasCover = initial?.emoji != nil || initial?.photoData != nil
        _emoji = State(initialValue: hasCover ? initial?.emoji : CountdownCoverEmojis.random)
        _photoData = State(initialValue: initial?.photoData)
        _photoCrop = State(initialValue: initial?.photoCrop)
        _isPinned = State(initialValue: initial?.isPinned ?? false)
        _repeatFrequency = State(initialValue: initial?.repeatFrequency ?? .never)

        // Reminders default to 9:00 AM local time on the day of the event.
        let defaultReminderTime = CountdownItem.storedReminderTime(hour: 9, minute: 0, in: nil) ?? .now
        _reminderEnabled = State(initialValue: initial?.reminderTime != nil)
        _reminderTime = State(initialValue: initial?.reminderTime ?? defaultReminderTime)
        _reminderCity = State(initialValue: initial?.reminderCity)
        _reminderLeadDays = State(initialValue: initial?.reminderLeadDays ?? 0)
        _reminderKind = State(initialValue: initial?.reminderKind ?? .notification)
        _contact = State(initialValue: initial?.contact)
        _scheduledMessage = State(initialValue: initial?.scheduledMessage ?? "")
        _pausedAt = State(initialValue: initial?.pausedAt)
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The reminder time as currently configured in the form; nil when off.
    private var draftReminderTime: Date? {
        reminderEnabled ? reminderTime : nil
    }

    /// The reminder city as currently configured; nil (local time) when
    /// the reminder is off.
    private var draftReminderCity: WorldClock? {
        reminderEnabled ? reminderCity : nil
    }

    /// Lead days as currently configured; 0 (event day) when the reminder
    /// is off.
    private var draftReminderLeadDays: Int {
        reminderEnabled ? reminderLeadDays : 0
    }

    /// Notification or alarm as currently configured; back to the default
    /// notification when the reminder is off.
    private var draftReminderKind: CountdownItem.ReminderKind {
        reminderEnabled ? reminderKind : .notification
    }

    /// Whether the linked contact can be texted: they have a phone number,
    /// so the Message button shows. The scheduled message row, which only
    /// exists to feed that button, comes and goes with it.
    private var canMessageContact: Bool {
        contact?.phoneNumber != nil
    }

    /// The scheduled message as currently written, trimmed like the title;
    /// nil when it is empty or there is no contact with a number to text.
    private var draftScheduledMessage: String? {
        guard canMessageContact else { return nil }
        let trimmed = scheduledMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Alert Type menu binding. Picking a type asks for that type's
    /// permission and goes back to the previous type when it is denied.
    /// The revert writes the state directly (not through this setter), so
    /// it never asks again: with both permissions denied, an onChange-based
    /// check would bounce between the two types forever.
    private var reminderKindBinding: Binding<CountdownItem.ReminderKind> {
        Binding(
            get: {
                reminderKind
            },
            set: { kind in
                guard kind != reminderKind else { return }
                let previousKind = reminderKind
                reminderKind = kind
                triggerHaptic()
                guard reminderEnabled else { return }
                ensureReminderAuthorization(for: kind) {
                    reminderKind = previousKind
                }
            }
        )
    }

    /// Checkmark of an Alert Type menu option. Checking it picks that type
    /// through `reminderKindBinding`; unchecking the current type does
    /// nothing, as in a picker.
    private func reminderKindOptionBinding(_ kind: CountdownItem.ReminderKind) -> Binding<Bool> {
        Binding(
            get: {
                reminderKind == kind
            },
            set: { isOn in
                if isOn {
                    reminderKindBinding.wrappedValue = kind
                }
            }
        )
    }

    /// The selectable "remind me X days before" choices.
    private static let reminderLeadDayOptions = [1, 2, 3, 7]

    /// Menu label for a lead-day option, e.g. "1 Day" / "3 Days".
    private func leadDaysLabel(_ days: Int) -> String {
        days == 1
            ? String(localized: "1 Day")
            : String(format: String(localized: "%d Days"), days)
    }

    /// Subtitle under an Alert Type option. Only Alarm has one: people
    /// know what a notification does, not how an alarm differs from it.
    private func reminderKindSubtitle(_ kind: CountdownItem.ReminderKind) -> String? {
        switch kind {
        case .notification: nil
        case .alarm: String(localized: "Rings even in Silent mode or Focus")
        }
    }

    /// A reminder time as the section writes it, honouring the 24-hour
    /// format setting.
    private func formattedReminderTime(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        if use24HourFormat {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "h:mm a"
            formatter.amSymbol = "am"
            formatter.pmSymbol = "pm"
        }
        return formatter.string(from: date)
    }

    /// Reminder time for the footer, on the reminder city's clock.
    private var reminderTimeString: String {
        formattedReminderTime(reminderTime, in: CountdownItem.reminderStorageTimeZone(for: reminderCity))
    }

    /// When the reminder goes off: its time on the reminder city's clock,
    /// on the reminder day.
    private var reminderDate: Date {
        var calendar = Calendar.current
        calendar.timeZone = CountdownItem.reminderStorageTimeZone(for: reminderCity)
        let time = calendar.dateComponents([.hour, .minute], from: reminderTime)
        return CountdownItem.reminderDate(on: reminderDay, hour: time.hour ?? 9, minute: time.minute ?? 0, in: reminderCity) ?? reminderTime
    }

    /// Reminder time for the Time row, on the device's clock: when a time
    /// set on another city's clock goes off here on the reminder day.
    private var reminderLocalTimeString: String {
        formattedReminderTime(reminderDate, in: .current)
    }

    /// Days between the reminder day and the day the reminder goes off
    /// here: -1 when a time set on a clock ahead is the day before, as in
    /// the reminder time sheet's capsule.
    private var reminderLocalDayOffset: Int {
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: reminderDay),
            to: calendar.startOfDay(for: reminderDate)
        ).day ?? 0
    }

    /// The reminder time as the footer reads it: "9:00 am", or "9:00 am
    /// Tokyo time" when it is set on another city's clock.
    private var reminderFooterTime: String {
        guard let reminderCity else { return reminderTimeString }
        return String(format: String(localized: "%@ %@ time"), reminderTimeString, reminderCity.localizedCityName)
    }

    /// The day the reminder falls on: the (next) event day, less the lead
    /// days. The Time row and the reminder time sheet work out the local
    /// time on it.
    private var reminderDay: Date {
        Calendar.current.date(byAdding: .day, value: -reminderLeadDays, to: effectiveTargetDate) ?? effectiveTargetDate
    }

    /// Reminder section footer: what arrives (notification or alarm), at
    /// what time, and on which day relative to the event.
    @ViewBuilder
    private var reminderFooter: some View {
        switch reminderKind {
        case .notification:
            if reminderLeadDays == 0 {
                Text("Get a notification at \(reminderFooterTime) on the day of the event.")
            } else if reminderLeadDays == 1 {
                Text("Get a notification at \(reminderFooterTime), 1 day before the event.")
            } else {
                Text("Get a notification at \(reminderFooterTime), \(reminderLeadDays) days before the event.")
            }
        case .alarm:
            if reminderLeadDays == 0 {
                Text("Get an alarm at \(reminderFooterTime) on the day of the event.")
            } else if reminderLeadDays == 1 {
                Text("Get an alarm at \(reminderFooterTime), 1 day before the event.")
            } else {
                Text("Get an alarm at \(reminderFooterTime), \(reminderLeadDays) days before the event.")
            }
        }
    }

    private var hasChanges: Bool {
        guard let original else { return false }
        return trimmedTitle != original.title
            || targetDate != original.targetDate
            || emoji != original.emoji
            || photoData != original.photoData
            || photoCrop != original.photoCrop
            || isPinned != original.isPinned
            || repeatFrequency != original.repeatFrequency
            || draftReminderTime != original.reminderTime
            || draftReminderCity != original.reminderCity
            || draftReminderLeadDays != original.reminderLeadDays
            || draftReminderKind != original.reminderKind
            || contact != original.contact
            || draftScheduledMessage != original.scheduledMessage
            || draftPausedAt != original.pausedAt
    }

    /// What the countdown counts to right now: the picked date, rolled
    /// forward to the next occurrence when it repeats. Drives the preview
    /// card and the Share menu.
    private var effectiveTargetDate: Date {
        CountdownItem.nextOccurrence(of: targetDate, frequency: repeatFrequency, after: Date())
    }

    /// True once the event day is behind today, as the countdown sheet's
    /// Happened filter and the preview card's left arrow read it. Repeating
    /// countdowns roll forward, so they never count as happened. Follows
    /// the form live: picking a past date hides the Reminder section,
    /// since nothing is left to be reminded of.
    private var hasHappened: Bool {
        CountdownShare.dayDifference(from: Date(), to: effectiveTargetDate) < 0
    }

    /// `date` if it can pause the countdown as currently set: one that
    /// never repeats and whose day was already behind the pause day. Nil
    /// otherwise, so a pause drops away while the date is moved past it
    /// (or the countdown is set to repeat) and comes back if that change
    /// is undone, like the Reminder settings.
    private func validPause(_ date: Date?) -> Date? {
        guard let date, repeatFrequency == .never,
              CountdownShare.dayDifference(from: date, to: targetDate) < 0 else { return nil }
        return date
    }

    /// The pause as it will be saved, and as the preview card, the Pause
    /// menu and the Share menu show it.
    private var draftPausedAt: Date? {
        validPause(pausedAt)
    }

    /// Paused state behind the bottom bar's Pause button, which pauses,
    /// and the toggle in the menu it opens once paused, which resumes.
    /// Pausing again before the editor closes resumes the saved pause, so
    /// switching it off and on again keeps the count it was frozen at
    /// instead of freezing today's.
    private var pauseBinding: Binding<Bool> {
        Binding(
            get: {
                draftPausedAt != nil
            },
            set: { isPaused in
                triggerHaptic()
                withAnimation(.spring()) {
                    pausedAt = isPaused ? (validPause(original?.pausedAt) ?? Date()) : nil
                }
            }
        )
    }

    /// Selectable range: a century either side of today keeps the year
    /// picker within sensible bounds.
    private var targetDateRange: ClosedRange<Date> {
        let calendar = Calendar.current
        let now = Date()
        let lowerBound = calendar.date(byAdding: .year, value: -100, to: now) ?? now
        let upperBound = calendar.date(byAdding: .year, value: 100, to: now) ?? now
        return lowerBound...upperBound
    }

    /// The Detail page's coordinate space, shared by the preview card and the
    /// cover glow that ends at it.
    nonisolated private static let detailsFormSpace = "countdown-details-form"

    /// The Detail page: the countdown form with the live preview card
    /// pinned above it.
    private var detailsForm: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SystemIconImage(systemName: "textformat.alt", topColor: .gray, bottomColor: .gray, style: .plain)
                        .accessibilityHidden(true)

                    TextField(String(localized: "Event Name"), text: $title)
                        .focused($focusedField, equals: .title)

                    if !title.isEmpty && focusedField == .title {
                        Button {
                            triggerHaptic()
                            title = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .transition(.blurReplace)
                    }
                }
                .animation(.spring(), value: !title.isEmpty && focusedField == .title)
            } header: {
                let label = Text(String(localized: "Preview"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .textCase(.uppercase)

                // The hidden copy holds the header's height while the label
                // is out, so the rows don't move up into its place
                ZStack {
                    label.hidden()
                    if !isFormScrolled {
                        label.transition(.blurReplace)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
                .animation(.spring(), value: isFormScrolled)
            }

            Section {
                DatePicker(
                    selection: $targetDate,
                    in: targetDateRange,
                    displayedComponents: [.date]
                ) {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "calendar", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text(String(localized: "Date"))
                    }
                }
                .datePickerStyle(.compact)
            }

            // Repeat: the presets, then Custom below a divider, which
            // opens the interval sheet. A Menu rather than a menu-style
            // Picker so the list can end in an action; the label copies
            // the picker's value-plus-chevron look.
            Section {
                HStack {
                    HStack(spacing: 12) {
                        SystemIconImage(systemName: "repeat", topColor: .gray, bottomColor: .gray, style: .plain)
                        Text(String(localized: "Repeat"))
                    }

                    Spacer()

                    Menu {
                        ForEach(CountdownItem.RepeatFrequency.presets, id: \.self) { frequency in
                            Button {
                                triggerHaptic()
                                repeatFrequency = frequency
                            } label: {
                                if repeatFrequency == frequency {
                                    Label(frequency.displayName, systemImage: "checkmark.circle")
                                } else {
                                    Text(frequency.displayName)
                                }
                            }
                        }

                        Divider()

                        Button {
                            triggerHaptic()
                            presentCustomRepeatSheet()
                        } label: {
                            if repeatFrequency.isCustom {
                                // Checked, with the chosen cadence as the subtitle.
                                Label(String(localized: "Custom"), systemImage: "checkmark.circle")
                                Text(repeatFrequency.displayName)
                            } else {
                                Text(String(localized: "Custom"))
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(repeatFrequency.displayName)
                                .contentTransition(.numericText())
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote.weight(.semibold))
                        }
                        .animation(.spring(), value: repeatFrequency)
                    }
                    // The label takes the tint, as the menu picker did.
                    .tint(.secondary)
                }
            }

            // Reminder: only while the event is still ahead. A past one-off
            // countdown has nothing to remind of (the scheduler skips it
            // anyway), so the section goes away; the settings stay in state
            // so moving the date back to the future brings them back as
            // they were.
            if !hasHappened {
                Section {
                    TouchTimeToggle(isOn: $reminderEnabled) {
                        HStack(spacing: 12) {
                            SystemIconImage(systemName: "bell.fill", topColor: .gray, bottomColor: .gray, style: .plain)
                            Text(String(localized: "Reminder"))
                        }
                    }

                    if reminderEnabled {
                        HStack(spacing: 8) {
                            Text(String(localized: "Time"))

                            Spacer()

                            // Lead-day menu: remind 1/2/3/7 days before the
                            // event; picking the current option again goes
                            // back to the event day.
                            Menu {
                                Section(String(localized: "Before")) {
                                    ForEach(Self.reminderLeadDayOptions, id: \.self) { days in
                                        Button {
                                            triggerHaptic()
                                            reminderLeadDays = reminderLeadDays == days ? 0 : days
                                        } label: {
                                            if reminderLeadDays == days {
                                                Label(leadDaysLabel(days), systemImage: "checkmark.circle")
                                            } else {
                                                Text(leadDaysLabel(days))
                                            }
                                        }
                                    }
                                }
                            } label: {
                                // Blue once a lead time is set, so the shift
                                // away from the event day is visible at a glance.
                                Image(systemName: "arrow.left")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(reminderLeadDays > 0 ? .blue : .white)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        Circle().fill(
                                            reminderLeadDays > 0
                                                ? Color.blue.opacity(0.15)
                                                : Color(UIColor.tertiarySystemFill)
                                        )
                                    )
                                    .contentShape(Circle())
                            }

                            reminderTimeButton
                        }

                        // How the reminder arrives: a notification, or an
                        // alarm scheduled through the app's Alarms (AlarmKit).
                        // A Menu rather than a menu-style Picker, whose
                        // options show no subtitle; like Repeat, the label
                        // copies the picker's value-plus-chevron look.
                        HStack {
                            Text(String(localized: "Alert Type"))

                            Spacer()

                            Menu {
                                ForEach(CountdownItem.ReminderKind.allCases, id: \.self) { kind in
                                    // Toggles keep the picker's checkmark. Name and
                                    // subtitle as separate views: the menu shows
                                    // the second as the subtitle.
                                    Toggle(isOn: reminderKindOptionBinding(kind)) {
                                        Text(kind.displayName)
                                        if let subtitle = reminderKindSubtitle(kind) {
                                            Text(subtitle)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(reminderKind.displayName)
                                        .contentTransition(.numericText())
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.footnote.weight(.semibold))
                                }
                                .animation(.spring(), value: reminderKind)
                            }
                            // The label takes the tint, as the menu picker did.
                            .tint(.secondary)
                        }
                    }
                } footer: {
                    if reminderEnabled {
                        reminderFooter
                    }
                }
                .animation(.spring(), value: reminderEnabled)
            }

            // Connect Contacts: one contact per countdown. The pick row
            // becomes the contact row (avatar, name, Message / Call) once
            // someone is linked, with the scheduled message row under it
            // when they have a number to text.
            Section {
                if let contact {
                    contactRow(contact)
                    if canMessageContact {
                        scheduledMessageRow
                    }
                } else {
                    Button {
                        presentContactPicker()
                    } label: {
                        HStack(spacing: 12) {
                            SystemIconImage(systemName: "person.fill", topColor: .gray, bottomColor: .gray, style: .plain)
                            Text(String(localized: "Select Contact..."))
                                .foregroundStyle(.white)
                        }
                    }
                }
            } footer: {
                if canMessageContact {
                    Text(String(localized: "Tap Message to open your scheduled message, ready to send."))
                } else {
                    Text(String(localized: "Link a contact to message or call them from this countdown."))
                }
            }
            .animation(.spring(), value: contact)
        }
        // The Reminder section slides in and out as the date picker
        // crosses today, rather than snapping.
        .animation(.spring(), value: hasHappened)
        // Same margins as the preview card's padding
        .formRowMargins(16)
        .verticalBarFormTopMargin(20)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 0
        } action: { _, isScrolled in
            isFormScrolled = isScrolled
        }
        // The cover glows across the top, as the local sky does behind Home,
        // fading out by the preview card's bottom so the rows stay clear
        .scrollContentBackground(.hidden)
        .background {
            GeometryReader { proxy in
                ZStack(alignment: .top) {
                    Color(UIColor.systemGroupedBackground)
                    if let previewCardBottom {
                        let glowTop = proxy.frame(in: .named(Self.detailsFormSpace)).minY
                        CountdownCoverFill(emoji: emoji, photoData: photoData, photoCrop: photoCrop)
                            .topGlow(height: max(previewCardBottom - glowTop, 0))
                            // In the pager the glow holds still and fades out
                            // toward the Space page: sliding with this page,
                            // its edge cut across the screen mid-swipe
                            .visualEffect { [isPaged = original != nil] content, proxy in
                                let slide = isPaged ? proxy.frame(in: .scrollView(axis: .horizontal)).minX : 0
                                return content
                                    .offset(x: -slide)
                                    .opacity(1 - min(abs(slide) / max(proxy.size.width, 1), 1))
                            }
                    }
                }
            }
            .ignoresSafeArea()
        }
        // Live preview of this countdown, sticky above the form like the
        // time card in DetailsSheet: the rows scroll under its glass. No
        // spacing: the form's own top margin keeps the Preview header off
        // the card's edge.
        .safeAreaInset(edge: .top, spacing: 0) {
            CountdownPreviewCard(
                title: trimmedTitle,
                targetDate: effectiveTargetDate,
                emoji: emoji,
                photoData: photoData,
                photoCrop: photoCrop,
                isRepeating: repeatFrequency != .never,
                pausedAt: draftPausedAt,
                isPinned: isPinned,
                emojiParticleBurst: emojiParticleBurst
            ) {
                triggerHaptic()
                // Drop the keyboard before the picker comes up
                focusedField = nil
                showCoverPicker = true
            }
            .formRowWidthPadding(16)
            .padding(.top, 8)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .named(Self.detailsFormSpace)).maxY
            } action: { bottom in
                previewCardBottom = bottom
            }
        }
        .coordinateSpace(.named(Self.detailsFormSpace))
        // Dismiss-keyboard button floating above the keyboard while the
        // scheduled message is being typed: its return key inserts a line
        // break, so this is how the keyboard goes away without tapping
        // elsewhere. (The event name field's return key dismisses on its
        // own.) A safe area inset rather than a keyboard toolbar item: on
        // iOS 26 the toolbar sets its glass flush against the keyboard and
        // padding only enlarges the capsule, whereas here the gap is ours.
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            if focusedField == .scheduledMessage {
                dismissKeyboardButton
                    .padding(.trailing, 16)
                    .padding(.bottom, 12)
                    .transition(.identity)
            }
        }
        .animation(.spring(), value: focusedField == .scheduledMessage)
    }

    /// The reminder time in the Time row, as tall as the lead-day button
    /// beside it: the local time, after a location arrow when it is set
    /// on another city's clock (the footer names the city), and before
    /// the day shift ("-1d") when it goes off here on another day. Opens
    /// the reminder time sheet, whose title switches cities.
    private var reminderTimeButton: some View {
        Button {
            presentReminderTimeSheet()
        } label: {
            HStack(spacing: 4) {
                if reminderCity != nil {
                    Image(systemName: "location.fill")
                        .font(.footnote.weight(.semibold))
                        .transition(.blurReplace)
                }

                // The smaller day shift sits on the time's baseline, while
                // the arrow stays centred on the time.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(reminderLocalTimeString)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    if reminderLocalDayOffset != 0 {
                        Text(String(format: "%+d", reminderLocalDayOffset) + String(localized: "d"))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                            .transition(.blurReplace)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(Color(UIColor.tertiarySystemFill)))
            .contentShape(Capsule())
            .animation(.spring(), value: reminderLocalTimeString)
            .animation(.spring(), value: reminderCity != nil)
            .animation(.spring(), value: reminderLocalDayOffset)
        }
        .buttonStyle(.plain)
    }

    /// Round blue glass button that drops the keyboard, tinted like the
    /// Set Alarm capsule in CityTimeAdjustmentSheet.
    private var dismissKeyboardButton: some View {
        Button {
            triggerHaptic()
            focusedField = nil
        } label: {
            Image(systemName: "keyboard.chevron.compact.down.fill")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.blue).interactive())
        .accessibilityLabel(String(localized: "Dismiss Keyboard"))
    }

    /// Under the contact row: the message to send them, typed right in
    /// the row. The field grows with the text so a longer message wraps
    /// instead of scrolling, and clears like the Event Name field.
    /// Without Lifetime the row is a locked title that opens the store,
    /// like the locked rows in Settings.
    @ViewBuilder
    private var scheduledMessageRow: some View {
        if hasLifetimeAccess {
            HStack {
                TextField(String(localized: "Scheduled Message"), text: $scheduledMessage, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focusedField, equals: .scheduledMessage)

                if !scheduledMessage.isEmpty && focusedField == .scheduledMessage {
                    Button {
                        triggerHaptic()
                        scheduledMessage = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .transition(.blurReplace)
                }
            }
            .animation(.spring(), value: !scheduledMessage.isEmpty && focusedField == .scheduledMessage)
        } else {
            Button {
                presentLifetimeStore()
            } label: {
                HStack {
                    Text(String(localized: "Scheduled Message"))

                    Spacer(minLength: 8)

                    Image(systemName: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    /// The linked contact: avatar and name, then Message and Call buttons
    /// when the contact has a phone number. The whole row is a button
    /// that opens the picker again to link someone else; the plain-styled
    /// Message / Call buttons inside take their own taps. Swiping the row
    /// unlinks the contact; a long press offers both in a context menu,
    /// along with making the contact's photo the cover when they have one.
    private func contactRow(_ contact: CountdownItem.LinkedContact) -> some View {
        Button {
            presentContactPicker()
        } label: {
            HStack(spacing: 12) {
                // Avatar and name live in stable ZStack slots and take the
                // contact as their identity, so linking someone else blurs
                // the old one out and the new one in, in place. Without the
                // slots the outgoing and incoming views would sit side by
                // side for the length of the transition.
                ZStack {
                    ContactAvatar(contact: contact)
                        .id(contact)
                        .transition(.blurReplace)
                }

                ZStack(alignment: .leading) {
                    Text(contact.name.isEmpty ? String(localized: "No Name") : contact.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .id(contact)
                        .transition(.blurReplace)
                }

                Spacer()

                if let phoneNumber = contact.phoneNumber {
                    // Messages opens with the scheduled message already typed
                    // (a Lifetime feature; locked, the number goes over alone).
                    contactActionButton(String(localized: "Message"), systemImage: "message.fill") {
                        openPhoneURL(scheme: "sms", number: phoneNumber, body: hasLifetimeAccess ? draftScheduledMessage : nil)
                    }

                    contactActionButton(String(localized: "Call"), systemImage: "phone.fill") {
                        openPhoneURL(scheme: "tel", number: phoneNumber)
                    }
                }
            }
        }
        // The row button would tint the name; keep it in the text colour.
        .foregroundStyle(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                removeContact()
            } label: {
                Label(String(localized: "Remove"), systemImage: "minus.circle.fill")
            }
        }
        .contextMenu {
            Button {
                presentContactPicker()
            } label: {
                Label(String(localized: "Change Contact"), systemImage: "person.crop.circle.badge.plus")
            }

            // Hidden while the photo already is the cover: using it again
            // would only throw away the framing set in the cover sheet.
            if let avatar = contact.thumbnailImageData, avatar != photoData {
                Button {
                    useAvatarAsCover(avatar)
                } label: {
                    Label(String(localized: "Use Avatar as Cover"), systemImage: "person.crop.circle")
                }
            }

            Divider()

            Menu {
                Button(role: .destructive) {
                    removeContact()
                } label: {
                    Label(String(localized: "Confirm Remove"), systemImage: "checkmark.circle.badge.xmark")
                }
            } label: {
                Label(String(localized: "Remove"), systemImage: "minus.circle")
            }
        }
    }

    /// Unlinks the contact; the row goes back to Select Contact and the
    /// scheduled message, which had no one left to go to, goes with it.
    private func removeContact() {
        triggerHaptic()
        contact = nil
        scheduledMessage = ""
    }

    /// Makes the contact's photo the cover, as a photo picked in the cover
    /// sheet would be: unframed, with the emoji kept underneath, so
    /// removing the photo there brings the emoji back.
    private func useAvatarAsCover(_ avatar: Data) {
        triggerHaptic()
        photoData = avatar
        photoCrop = nil
    }

    /// Round Message / Call button; `title` is its accessibility label.
    /// Blurs in and out as the linked contact gains or loses a phone number.
    private func contactActionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button {
            triggerHaptic()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(UIColor.tertiarySystemFill)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .transition(.blurReplace)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let original {
                    // Existing countdowns get a second page, the attachments
                    // space, reached by swiping. This is a SwiftUI paging
                    // scroll view rather than TabView(.page): the UIKit-backed
                    // pager pins its pages inside the safe area, so the form
                    // got clipped at the bars instead of scrolling under them.
                    GeometryReader { viewport in
                        // `viewport` sits inside the bars (and the keyboard), so
                        // its insets are what the pager below, which spans them,
                        // hands each page back as safe area. A page's background
                        // then runs under the bars while its rows clear them, as
                        // the form does when it is the root. Left to itself the
                        // horizontal scroll view keeps its content inside the
                        // safe area, so every page started at the bar's edge and
                        // drew a hard seam against the sheet background behind it.
                        // Pages span the side insets too (the folded iPhone Duo's
                        // vertical bar): a page only as wide as the space beside
                        // the bar leaves the next page showing under it.
                        let insets = viewport.safeAreaInsets
                        let pageWidth = viewport.size.width + insets.leading + insets.trailing
                        let pageHeight = viewport.size.height + insets.top + insets.bottom
                        ScrollView(.horizontal) {
                            // Keep both pages alive in a regular HStack. A lazy
                            // stack can cache the sheet's narrower source size
                            // from the presentation transition, leaving every
                            // Form row clipped to that stale width after the
                            // sheet has expanded to fill the screen.
                            HStack(alignment: .top, spacing: 0) {
                                detailsForm
                                    .safeAreaPadding(insets)
                                    .frame(width: pageWidth, height: pageHeight)
                                    .id(EditorTab.detail)

                                CountdownSpaceView(countdownID: original.id, isLocked: isSpaceLocked, unlock: unlockSpace)
                                    .safeAreaPadding(insets)
                                    .frame(width: pageWidth, height: pageHeight)
                                    .id(EditorTab.space)
                            }
                            .frame(
                                width: pageWidth * CGFloat(EditorTab.allCases.count),
                                height: pageHeight,
                                alignment: .leading
                            )
                            .scrollTargetLayout()
                            .scrollEdgeEffectHidden(false)
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollIndicators(.hidden)
                        .defaultScrollAnchor(.topLeading)
                        .scrollPosition(id: $scrolledTab, anchor: .topLeading)
                        // Only once the pager has come to rest on the Space,
                        // so a swipe that turns back halfway doesn't ask for
                        // Face ID.
                        .onScrollPhaseChange { _, phase in
                            guard phase == .idle, selectedTab == .space else { return }
                            unlockSpace()
                        }
                        // Under the bars and the keyboard alike: with the keyboard
                        // in the bottom inset, the form keeps the focused field
                        // above it the same way it does as the root.
                        .ignoresSafeArea()
                        // Behind both pages: the Space page leaves its own clear
                        // for the Detail page's cover glow to fade across
                        .background(Color(UIColor.systemGroupedBackground))
                        // The pager has no vertical content of its own, yet with
                        // its pages spanning the bar it painted its own top edge
                        // effect: a lighter band ending in a hard line at the
                        // bar's edge. Each page keeps its own edge effects (the
                        // HStack turns them back on) so rows still blur under
                        // the bar and the preview card.
                        .scrollEdgeEffectHidden(true, for: .vertical)
                    }
                } else {
                    detailsForm
                        .scrollEdgeEffectStyle(.soft, for: .top)
                }
            }
            // Landing on a page: haptic tick, and drop the keyboard so it
            // doesn't linger over the space.
            .onChange(of: selectedTab) { _, _ in
                triggerHaptic()
                focusedField = nil
            }
            .sheet(isPresented: $showCoverPicker) {
                CoverPickerSheet(selectedEmoji: $emoji, selectedPhotoData: $photoData, selectedPhotoCrop: $photoCrop) {
                    emojiParticleBurst += 1
                }
            }
            .sheet(isPresented: $showAddNoteSheet) {
                SpaceNoteEditor { text in
                    addSpaceAttachment(SpaceAttachment(kind: .text, text: text))
                }
            }
            // The system contact picker presents itself modally from this
            // invisible host (see ContactPicker) whenever the flag is set.
            .background {
                ContactPicker(isPresented: $showContactPicker) { picked in
                    triggerHaptic()
                    contact = picked
                }
            }
            .fullScreenCover(isPresented: $showLifetimeStore) {
                NavigationStack {
                    LifetimeStoreView()
                }
            }
            .fullScreenCover(isPresented: $showShareImageSheet) {
                CountdownShareAsImageView(
                    title: shareTitle,
                    targetDate: effectiveTargetDate,
                    emoji: emoji,
                    photoData: photoData,
                    photoCrop: photoCrop,
                    isRepeating: repeatFrequency != .never,
                    pausedAt: draftPausedAt
                )
            }
            .sheet(isPresented: $showCustomRepeatSheet) {
                CustomRepeatSheet(
                    interval: $customRepeatInterval,
                    unit: $customRepeatUnit,
                    onClose: {
                        triggerHaptic()
                        showCustomRepeatSheet = false
                    },
                    onConfirm: {
                        triggerHaptic()
                        repeatFrequency = .every(customRepeatInterval, customRepeatUnit)
                        showCustomRepeatSheet = false
                    }
                )
            }
            .sheet(isPresented: $showReminderTimeSheet) {
                ReminderTimeSheet(time: reminderTime, city: reminderCity, reminderDay: reminderDay) { time, city in
                    reminderTime = time
                    reminderCity = city
                }
            }
            .photosPicker(
                isPresented: $showSpacePhotoPicker,
                selection: $spacePhotoItems,
                maxSelectionCount: 10,
                matching: .images
            )
            .onChange(of: spacePhotoItems) { _, items in
                addSpacePhotos(items)
            }
            // Background interaction keeps the text fields tappable while
            // the picker is up: put the picker away when typing resumes.
            .onChange(of: focusedField) { _, field in
                if field != nil {
                    showCoverPicker = false
                }
            }
            // Turning the reminder on needs notification or alarm permission,
            // whichever the alert type uses; flip the toggle back off when
            // it is denied.
            .onChange(of: reminderEnabled) { _, enabled in
                triggerHaptic()
                guard enabled else { return }
                ensureReminderAuthorization(for: reminderKind) {
                    reminderEnabled = false
                }
            }
            .alert("Notifications Disabled", isPresented: $showNotificationPermissionAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow notifications in Settings to get countdown reminders.")
            }
            .alert(String(localized: "Alarm Permission Needed"), isPresented: $showAlarmPermissionAlert) {
                Button(String(localized: "Go to Settings")) {
                    AlarmSupport.openSystemSettings()
                }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "Allow alarm access in Settings to get countdown reminders as alarms."))
            }
            .alert(
                spaceLockIssue?.title ?? "",
                isPresented: Binding(
                    get: { spaceLockIssue != nil },
                    set: { isPresented in
                        if !isPresented {
                            spaceLockIssue = nil
                        }
                    }
                ),
                presenting: spaceLockIssue
            ) { issue in
                switch issue {
                case .notAllowed:
                    Button(String(localized: "Open Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                case .notEnrolled:
                    Button(String(localized: "OK"), role: .cancel) {}
                }
            } message: { issue in
                Text(issue.message)
            }
            // Out of the app, the Space locks again: the app switcher and
            // whoever opens the app next find it shut.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    isSpaceUnlocked = false
                }
            }
            .navigationTitle(isEditing ? "" : String(localized: "New Countdown"))
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear {
                // No explicit save button when editing: commit changes on dismiss.
                guard isEditing, hasChanges, !trimmedTitle.isEmpty else { return }
                onSave(trimmedTitle, targetDate, emoji, photoData, photoCrop, isPinned, repeatFrequency, draftReminderTime, draftReminderCity, draftReminderLeadDays, draftReminderKind, contact, draftScheduledMessage, draftPausedAt)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        triggerHaptic()
                        if !isEditing && !trimmedTitle.isEmpty {
                            showDiscardDialog = true
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .confirmationDialog(
                        String(localized: "Are you sure you want to discard this countdown?"),
                        isPresented: $showDiscardDialog,
                        titleVisibility: .visible
                    ) {
                        Button(String(localized: "Discard"), role: .destructive) {
                            triggerHaptic()
                            dismiss()
                        }
                    }
                }

                // Page dots where a segmented control would go. The principal
                // slot gets no shared glass on iPhone; it is hidden anyway so
                // the indicator's own capsule can never double up.
                if isEditing {
                    ToolbarItem(placement: .principal) {
                        pageIndicator
                    }
                    .sharedBackgroundVisibility(.hidden)
                }

                // Nothing to add to a locked Space until it is unlocked.
                if !(isShowingSpace && isSpaceLocked) {
                    ToolbarItem(placement: .topBarTrailing) {
                        if isShowingSpace {
                            spaceAddMenu
                        } else if isEditing {
                            Menu {
                                if let original {
                                    // "Created on ..." as the section header so it
                                    // renders in the small secondary menu style.
                                    Section(String(format: String(localized: "Created on %@"), original.createdAt.formatted(.dateTime.year().month().day().locale(locale)))) {
                                        Menu {
                                            Button(role: .destructive) {
                                                onDelete?()
                                                dismiss()
                                            } label: {
                                                Label(String(localized: "Confirm Remove"), systemImage: "checkmark.circle.badge.xmark")
                                            }
                                        } label: {
                                            Label(String(localized: "Remove"), systemImage: "minus.circle")
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                        } else if hasReachedFreeLimit {
                            Button {
                                presentLifetimeStore()
                            } label: {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.black)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.yellow)
                            .accessibilityLabel(String(localized: "Upgrade to add more countdowns"))
                        } else {
                            Button(role: .confirm) {
                                saveAndDismiss()
                            } label: {
                                Image(systemName: "plus")
                                    .foregroundStyle(.white)
                            }
                            .disabled(trimmedTitle.isEmpty)
                        }
                    }
                }

                // Bottom bar, off the Space page: Share on the leading side,
                // Pause and Pin sharing one glass capsule on the trailing side.
                // A received countdown gets none of it until it is added.
                if !isShowingSpace && !isReceived {
                    ToolbarItem(placement: .bottomBar) {
                        shareMenu
                    }

                    ToolbarSpacer(.flexible, placement: .bottomBar)

                    // Only a countdown that has happened counts up, so only
                    // it has a count to pause.
                    if hasHappened {
                        ToolbarItem(placement: .bottomBar) {
                            pauseButton
                        }
                    }

                    ToolbarItem(placement: .bottomBar) {
                        pinButton
                    }
                }
            }
        }
        .interactiveDismissDisabled(!isEditing && !trimmedTitle.isEmpty)
    }

    /// Two dots standing in for the system page indicator, sized like a
    /// UIPageControl (7pt dots, 9pt gap) on a glass capsule. Tapping flips
    /// to the other page.
    ///
    /// The glass carries a heavy dark tint. Liquid Glass flips to a light
    /// appearance the moment bright content (a photo, the preview card)
    /// scrolls under the bar; the system buttons do the same, but their
    /// glyphs are big enough to survive it while 7pt white dots washed out.
    /// At 0.6 the capsule stays dark enough over pure white for the dots
    /// to keep their contrast, and still reads as glass over dark content.
    ///
    /// The dots are explicitly white, not `.primary`: inside a glass effect
    /// `Color.primary` is re-resolved through the glass's own content
    /// environment whenever the toolbar is re-hosted (which happens every
    /// time the presenting view re-renders, e.g. Home's minute tick), and
    /// came back as a mid grey. The app is dark-only and the capsule is
    /// dark-tinted, so white is the right colour in every case anyway.
    private var pageIndicator: some View {
        Button {
            withAnimation {
                scrolledTab = selectedTab == .detail ? .space : .detail
            }
        } label: {
            HStack(spacing: 9) {
                ForEach(EditorTab.allCases, id: \.self) { tab in
                    Circle()
                        .fill(tab == selectedTab ? Color.white : Color.white.opacity(0.25))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassEffect(.regular.tint(.black.opacity(0.1)).interactive())
            .animation(.spring(duration: 0.25), value: selectedTab)
        }
        .buttonStyle(.plain)
    }

    /// Add button shown in place of the more menu on the Space page:
    /// saves a note or photos into the space. At the bottom, Face ID for
    /// the space: set up the first time, then a toggle that turns it off
    /// once Face ID confirms.
    private var spaceAddMenu: some View {
        Menu {
            Section(String(localized: "Add New")) {
                Button {
                    triggerHaptic()
                    showAddNoteSheet = true
                } label: {
                    Label(String(localized: "Notes"), systemImage: "quote.opening")
                }

                Button {
                    triggerHaptic()
                    showSpacePhotoPicker = true
                } label: {
                    Label(String(localized: "Images"), systemImage: "photo")
                }
            }

            if let biometry = SpaceLock.biometry {
                Divider()

                if isSpaceLockEnabled {
                    Toggle(isOn: spaceLockBinding) {
                        Label(biometry.name, systemImage: biometry.systemImage)
                    }
                } else {
                    Button {
                        setUpSpaceLock()
                    } label: {
                        Label(String(format: String(localized: "Set Up %@"), biometry.name), systemImage: biometry.systemImage)
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
        }
    }

    /// The Face ID toggle in the add menu once the Space is locked. It
    /// stays on until `turnOffSpaceLock()` gets past Face ID; turning it on
    /// goes through `setUpSpaceLock()`.
    private var spaceLockBinding: Binding<Bool> {
        Binding(
            get: {
                isSpaceLockEnabled
            },
            set: { isOn in
                guard !isOn else { return }
                turnOffSpaceLock()
            }
        )
    }

    /// Takes the Face ID lock off the Space, from the add menu's toggle.
    private func turnOffSpaceLock() {
        guard let original else { return }
        triggerHaptic()
        Task {
            guard await SpaceLock.turnOff() else { return }
            CountdownSpaceStore.shared.setLocked(false, for: original.id)
        }
    }

    /// Locks the Space with Face ID, from the add menu. It stays open until
    /// it is next left, since Face ID has just recognised the user.
    private func setUpSpaceLock() {
        guard let original else { return }
        triggerHaptic()
        Task {
            switch await SpaceLock.setUp() {
            case .locked:
                isSpaceUnlocked = true
                CountdownSpaceStore.shared.setLocked(true, for: original.id)
            case .cancelled:
                break
            case .unavailable(let issue):
                spaceLockIssue = issue
            }
        }
    }

    /// Asks for Face ID to open the locked Space: when the pager comes to
    /// rest on it, and from the Unlock button on its locked page.
    private func unlockSpace() {
        guard isSpaceLocked, !isUnlockingSpace else { return }
        isUnlockingSpace = true
        Task {
            let isUnlocked = await SpaceLock.unlock()
            isUnlockingSpace = false
            guard isUnlocked else { return }
            withAnimation(.spring()) {
                isSpaceUnlocked = true
            }
        }
    }

    /// Saves one attachment into this countdown's space.
    private func addSpaceAttachment(_ attachment: SpaceAttachment) {
        guard let original else { return }
        withAnimation(.spring()) {
            CountdownSpaceStore.shared.add(attachment, to: original.id)
        }
        triggerHaptic()
    }

    /// Downsamples and saves every picked photo, then clears the selection
    /// so the picker starts empty next time.
    private func addSpacePhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let processed = CountdownSpaceStore.downsampledJPEGData(from: data) else { continue }
                addSpaceAttachment(SpaceAttachment(kind: .image, imageData: processed))
            }
            spacePhotoItems = []
        }
    }

    /// Title used when sharing; the placeholder stands in for an empty one.
    private var shareTitle: String {
        trimmedTitle.isEmpty ? String(localized: "Event Name") : trimmedTitle
    }

    /// Share menu in the bottom bar, sharing the countdown as it is
    /// currently edited (unsaved values included).
    private var shareMenu: some View {
        Menu {
            Button {
                triggerHaptic()
                UIPasteboard.general.string = CountdownShare.copyText(
                    title: shareTitle,
                    targetDate: effectiveTargetDate,
                    now: draftPausedAt ?? Date(),
                    showYears: showYears,
                    showMonths: showMonths,
                    showDays: showDays
                )
            } label: {
                Label(String(localized: "Copy as Text"), systemImage: "quote.opening")
            }
            Button {
                triggerHaptic()
                // Drop the keyboard before the sheet comes up
                focusedField = nil
                showShareImageSheet = true
            } label: {
                Label(String(localized: "Share as Image"), systemImage: "camera.macro")
            }
            Divider()
            ShareLink(item: sharedCountdown, preview: SharePreview(shareTitle, image: Image("TouchTimeAppIcon"))) {
                // Title, subtitle and icon as separate views: a menu item
                // shows no subtitle from a Label.
                Text(String(localized: "Share Countdown"))
                Text(String(localized: "Touch Time Users"))
                Image(systemName: "sharedwithyou")
            }
        } label: {
            Label(String(localized: "Share"), systemImage: "square.and.arrow.up") // Editor Share
        }
    }

    /// The countdown as currently edited, as a file that opens in Touch
    /// Time on another phone, ready to be added there.
    private var sharedCountdown: SharedCountdown {
        SharedCountdown(
            title: trimmedTitle,
            targetDate: targetDate,
            repeatFrequency: repeatFrequency,
            emoji: emoji,
            photoData: photoData,
            photoCrop: photoCrop
        )
    }

    /// Pause in the bottom bar: a tap pauses the count. Once paused it is
    /// filled and opens a menu instead, with the day it paused and the
    /// toggle that resumes it.
    @ViewBuilder
    private var pauseButton: some View {
        if let draftPausedAt {
            Menu {
                // "Paused on ..." as the section header so it renders in
                // the small secondary menu style, like "Created on ...".
                Section(String(format: String(localized: "Paused on %@"), draftPausedAt.formatted(.dateTime.year().month().day().locale(locale)))) {
                    Toggle(isOn: pauseBinding) {
                        Label(String(localized: "Paused"), systemImage: "pause.circle")
                    }
                }
            } label: {
                Image(systemName: "pause.fill")
            }
            .accessibilityLabel(String(localized: "Paused"))
        } else {
            Button {
                pauseBinding.wrappedValue = true
            } label: {
                Image(systemName: "pause")
            }
            .accessibilityLabel(String(localized: "Pause"))
        }
    }

    /// Pin in the bottom bar, filled while the countdown is pinned. Pinned
    /// countdowns also appear on the Home screen.
    private var pinButton: some View {
        Button {
            triggerHaptic()
            withAnimation(.spring()) {
                isPinned.toggle()
            }
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(isPinned ? String(localized: "Unpin") : String(localized: "Pin"))
    }

    /// Opens the custom repeat sheet with the wheels on the current cadence:
    /// a custom value as is, a preset as "every 1" of its unit, and Never
    /// as every 2 weeks (every 1 week would just be the Weekly preset).
    private func presentCustomRepeatSheet() {
        let period = repeatFrequency.period ?? (count: 2, unit: .week)
        customRepeatInterval = period.count
        customRepeatUnit = period.unit
        // Drop the keyboard before the sheet comes up
        focusedField = nil
        showCustomRepeatSheet = true
    }

    /// Asks for the permission a reminder of `kind` needs (notifications or
    /// alarms). When it is denied, `onDenied` undoes the change that needed
    /// it and the matching Settings alert comes up.
    private func ensureReminderAuthorization(for kind: CountdownItem.ReminderKind, onDenied: @escaping () -> Void) {
        Task {
            let granted = await CountdownReminderManager.shared.requestAuthorization(for: kind)
            guard !granted else { return }
            onDenied()
            switch kind {
            case .notification:
                showNotificationPermissionAlert = true
            case .alarm:
                showAlarmPermissionAlert = true
            }
        }
    }

    /// Opens the reminder time sheet from the Time row.
    private func presentReminderTimeSheet() {
        triggerHaptic()
        // Drop the keyboard before the sheet comes up
        focusedField = nil
        showReminderTimeSheet = true
    }

    /// Opens the system contact picker to link (or replace) the contact.
    private func presentContactPicker() {
        triggerHaptic()
        // Drop the keyboard before the sheet comes up
        focusedField = nil
        showContactPicker = true
    }

    /// Opens the Lifetime store from the locked scheduled message row or
    /// add button.
    private func presentLifetimeStore() {
        triggerHaptic()
        // Drop the keyboard before the sheet comes up
        focusedField = nil
        showLifetimeStore = true
    }

    /// RFC 3986's unreserved characters. Everything else in a message body
    /// is percent-encoded, so spaces, line breaks, `&`, `+` and non-ASCII
    /// text all reach Messages intact.
    private static let urlBodyAllowedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    /// Hands the number to Messages (`sms:`) or Phone (`tel:`). Contacts
    /// stores numbers with spaces, dashes and brackets, so only the digits
    /// (plus a leading +, and * / # for service codes) go into the URL.
    /// A `body` (Messages only) follows the number as `&body=`, which is
    /// the separator iOS reads the prefilled text from rather than RFC
    /// 5724's `?body=`; Messages then opens with it already typed.
    private func openPhoneURL(scheme: String, number: String, body: String? = nil) {
        let dialable = number.filter { $0.isNumber || "+*#".contains($0) }
        guard !dialable.isEmpty else { return }
        var urlString = "\(scheme):\(dialable)"
        if let body, let encodedBody = body.addingPercentEncoding(withAllowedCharacters: Self.urlBodyAllowedCharacters) {
            urlString += "&body=\(encodedBody)"
        }
        guard let url = URL(string: urlString) else { return }
        openURL(url)
    }

    private func saveAndDismiss() {
        triggerHaptic()
        onSave(trimmedTitle, targetDate, emoji, photoData, photoCrop, isPinned, repeatFrequency, draftReminderTime, draftReminderCity, draftReminderLeadDays, draftReminderKind, contact, draftScheduledMessage, draftPausedAt)
        dismiss()
    }

    private func triggerHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }
}

/// Live preview card for a countdown, styled after the Settings preview
/// card: a happened/happening arrow (or a repeat symbol for repeating
/// countdowns, a pause symbol for paused ones) top-left, event title
/// bottom-left, the count as a large bare number on the right, and a
/// complication-sized emoji in the middle whose dominant colour fills the
/// card. Also reused on the Home screen; without `onEmojiTap` the emoji is
/// display-only.
struct CountdownPreviewCard: View {
    let title: String
    let targetDate: Date
    let emoji: String?
    /// Downsampled photo shown in the centre badge instead of the emoji,
    /// with a blurred copy as the card background.
    var photoData: Data? = nil
    /// How the photo is framed in the badge; nil shows it centred.
    var photoCrop: CountdownItem.PhotoCrop? = nil
    /// Reference "now" for the count; the Home screen passes the scrubbed
    /// time so the number follows Slide to Adjust.
    var now: Date = Date()
    /// True for repeating countdowns; swaps the top-left arrow for a
    /// repeat symbol.
    var isRepeating: Bool = false
    /// Set while the countdown is paused: the count holds as of this date
    /// instead of following `now`, and a pause symbol takes the top-left
    /// arrow's place.
    var pausedAt: Date? = nil
    /// Shows a pin after the date, top-right, where the countdown sheet's
    /// compact rows have theirs. Off on Home, where every card is pinned.
    var isPinned: Bool = false
    /// Marks the day itself, while the card reads "Today": the colours of the
    /// blurred photo behind it flow slowly around each other, or a grid of the
    /// emoji slides up the emoji's colour, both moving by this clock. Only set
    /// for the pinned cards on Home.
    var driftClock: DriftClock? = nil
    /// Bumped by the editor whenever an emoji is picked in the cover
    /// sheet; each change spawns one particle burst in the card background.
    var emojiParticleBurst: Int = 0
    var onEmojiTap: (() -> Void)? = nil

    @Environment(\.colorScheme) private var systemColorScheme

    // Time Display settings from the countdown sheet: the count is in the
    // largest unit switched on.
    @AppStorage("countdownShowYears") private var showYears = false
    @AppStorage("countdownShowMonths") private var showMonths = false

    /// Derived directly from the current emoji (with a cache) so the card
    /// never renders a stale colour when it is reused with new data.
    private var emojiColor: Color? {
        guard let emoji else { return nil }
        return Self.cachedDominantColor(of: emoji)
    }

    private var photoImage: UIImage? {
        guard let photoData else { return nil }
        return Self.cachedImage(from: photoData, crop: photoCrop)
    }

    private var calendar: Calendar {
        Calendar.current
    }

    /// The date the count is measured from: `now`, or the pause date while
    /// paused, which holds the count where it stopped.
    private var countingDate: Date {
        pausedAt ?? now
    }

    /// Whole calendar days from the reference date to the target date;
    /// negative once the event has happened.
    private var dayDifference: Int {
        calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: countingDate),
            to: calendar.startOfDay(for: targetDate)
        ).day ?? 0
    }

    private var hasHappened: Bool {
        dayDifference < 0
    }

    private var isToday: Bool {
        dayDifference == 0
    }

    /// Top-left symbol: repeat for repeating countdowns, pause while
    /// paused, otherwise an arrow back (happened) or ahead (happening).
    private var statusSymbol: String {
        if isRepeating {
            return "repeat"
        }
        if pausedAt != nil {
            return "pause"
        }
        return hasHappened ? "arrow.left" : "arrow.right"
    }

    /// In whole years, months or days: the largest unit switched on in Time
    /// Display, or a smaller one while there isn't a whole one of it.
    private var count: CountdownCount {
        CountdownUnit(showYears: showYears, showMonths: showMonths)
            .count(from: countingDate, to: targetDate)
    }

    private var bigText: String {
        count.value == 0 ? String(localized: "Today") : "\(abs(count.value))"
    }

    /// Localized compact unit after the count: "y", "mo" or "d" in English,
    /// "年", "个月" or "天" in Chinese.
    static func unitSymbol(for unit: CountdownUnit) -> String {
        switch unit {
        case .years: String(localized: "y")
        case .months: String(localized: "mo")
        case .days: String(localized: "d")
        }
    }

    private var unitText: String {
        Self.unitSymbol(for: count.unit)
    }

    /// PingFang ideographs sink ~0.1em below the Latin baseline (measured
    /// ~1.8pt at 20pt), so a CJK unit needs a lift to sit visually on the
    /// digits' baseline the way a Latin one does.
    private var unitBaselineOffset: CGFloat {
        unitText.unicodeScalars.contains { $0.properties.isIdeographic } ? 1.8 : 0
    }

    /// The centre badge is present in the editor (always a button) or on
    /// Home when an emoji or photo is set. Without it the title can use
    /// the full width, matching the city rows.
    private var hasCenterBadge: Bool {
        onEmojiTap != nil || emoji != nil || photoData != nil
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 4) {
                // Repeat symbol (repeating) / pause (paused) / happened (left
                // arrow) / happening (right arrow) top-left, countdown date
                // top-right
                HStack {
                    Image(systemName: statusSymbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .blendMode(.plusLighter)
                        .contentTransition(.symbolEffect(.replace))

                    Spacer()

                    // Date with the pin tucked close to it
                    HStack(spacing: 4) {
                        Text(targetDate, format: .dateTime.year().month().day())
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .blendMode(.plusLighter)
                            .contentTransition(.numericText())

                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .blendMode(.plusLighter)
                                .transition(.blurReplace)
                        }
                    }
                }

                // Event title bottom-left, count bottom-right
                HStack(alignment: .lastTextBaseline) {
                    Text(title.isEmpty ? String(localized: "Event Name") : title)
                        .font(.headline)
                        .foregroundStyle(title.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: hasCenterBadge ? 120 : .infinity, alignment: .leading)
                        .blendMode(title.isEmpty ? .plusLighter : .normal)
                        .contentTransition(.numericText())
                        .animation(.spring(), value: title)

                    Spacer()

                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text(bigText)
                            .font(.system(size: 36))
                            .fontWeight(.light)
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .contentTransition(.numericText())

                        // Unit, hidden when the card reads "Today"
                        if count.value != 0 {
                            Text(unitText)
                                .font(.system(size: 20, weight: .regular, design: .rounded))
                                .baselineOffset(unitBaselineOffset)
                                .transition(.blurReplace)
                        }
                    }
                }
            }
            .padding()
            .padding(.bottom, -4)
            .background {
                ZStack {
                    if let photoImage {
                        // Blurred copy of the badge photo instead of the flat
                        // emoji colour; darkened a touch for text contrast.
                        BlurredPhotoView(photo: photoImage, clock: driftClock, isToday: isToday)
                            .overlay(Color.black.opacity(0.25))
                            // Filled, the photo's frame runs far past the
                            // card's top and bottom, over whatever sits there.
                            .accessibilityHidden(true)
                    } else if let emojiColor {
                        // The grid goes in an overlay: the stack would put it
                        // behind the colour to fade it out, out of sight.
                        emojiColor
                            .overlay {
                                if isToday, let driftClock, let emoji {
                                    EmojiGridView(emoji: emoji, clock: driftClock)
                                }
                            }
                    }

                    // Editor-only: cover-emoji particles float up the card
                    // background whenever an emoji is picked in the cover
                    // sheet. Mounted regardless of the current cover so the
                    // burst that sets the first emoji still plays.
                    if onEmojiTap != nil {
                        EmojiParticlesView(emoji: emoji, burst: emojiParticleBurst)
                    }
                }
            }
            .clipShape(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            // Clipping only hides the photo where it runs past the card; it
            // would still take the taps there, which in the editor land on
            // the Event Name field below.
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .glassEffect(
                .clear,
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )

            // Complication-sized emoji or photo in the middle; a button
            // only when a tap action is provided (i.e. inside the editor).
            // In display-only mode the badge disappears with its content.
            if let onEmojiTap {
                Button(action: onEmojiTap) {
                    // Not interactive: that glass answers every touch within
                    // its bounds, whatever lies on top, so the badge would
                    // swell under a tap on the brush, which stays still.
                    centerBadge
                        .glassEffect(.clear)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottomTrailing) {
                    editCoverButton(action: onEmojiTap)
                        // Centred on the badge's rim rather than inside it,
                        // so it covers less of the emoji or photo.
                        .padding([.bottom, .trailing], -4)
                }
            } else if emoji != nil || photoData != nil {
                centerBadge
                    .glassEffect(.clear)
            }
        }
        // The flat colour fill / photo stays mid-dark, so force white text.
        .environment(\.colorScheme, emojiColor == nil && photoImage == nil ? systemColorScheme : .dark)
        .animation(.spring(), value: bigText)
        .animation(.spring(), value: hasHappened)
        .animation(.spring(), value: isRepeating)
        .animation(.spring(), value: pausedAt)
        .animation(.spring(), value: isPinned)
        .animation(.spring(), value: emoji)
        .animation(.spring(), value: photoData)
        .animation(.spring(), value: photoCrop)
    }

    // A ZStack (not a Group) so the frame and the glass effect belong to a
    // stable container and only the glyph inside transitions on change.
    private var centerBadge: some View {
        ZStack {
            if let photoImage, let photoData {
                // Distinct identity per photo so swapping one for another
                // replaces the badge content instead of keeping the old one.
                Image(uiImage: photoImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())
                    .id(photoData)
                    .transition(.identity)
            } else if let emoji {
                // Distinct identity per emoji so switching one for another
                // plays the blur replace instead of swapping instantly.
                Text(emoji)
                    .font(.system(size: 36))
                    .id(emoji)
                    .transition(.identity)
            } else {
                Image(systemName: "face.smiling.inverse")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.secondary)
                    .transition(.identity)
            }
        }
        .frame(width: 64, height: 64)
    }

    /// Small brush button on the badge's lower right, in clear glass like the
    /// badge, showing that the cover can be changed. Does the same as tapping
    /// the badge, and stays still under a press.
    private func editCoverButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "paintbrush.pointed.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(EditCoverButtonStyle())
        .glassEffect(.clear)
        .accessibilityLabel(String(localized: "Cover"))
    }

    /// Decoded badge photos, cut to their framing, memoised because the
    /// card re-renders every second on the Home screen. Wiped when it grows
    /// past a handful of entries so abandoned photos don't pile up in
    /// memory.
    private static var imageCache: [ImageCacheKey: UIImage] = [:]

    private struct ImageCacheKey: Hashable {
        let data: Data
        let crop: CountdownItem.PhotoCrop?
    }

    /// The photo as the badge shows it: decoded, and cut to `crop` when
    /// there is one. Without a crop this is the full photo, which is also
    /// what the cover sheet's editor starts from.
    static func cachedImage(from data: Data, crop: CountdownItem.PhotoCrop? = nil) -> UIImage? {
        let key = ImageCacheKey(data: data, crop: crop)
        if let cached = imageCache[key] {
            return cached
        }
        guard let decoded = UIImage(data: data) else { return nil }
        let image = crop.map { $0.croppedImage(from: decoded) } ?? decoded
        if imageCache.count > 12 {
            imageCache.removeAll()
        }
        imageCache[key] = image
        return image
    }

    /// The emoji's dominant vibrant colour, memoised per emoji. The analysis
    /// itself lives in Shared/EmojiDominantColor.swift so the Countdown
    /// widget paints the exact same colour behind the same emoji.
    static func cachedDominantColor(of emoji: String) -> Color? {
        EmojiDominantColor.cached(for: emoji)?.color
    }
}

/// The preview card's brush button, which doesn't answer a press: the plain
/// style would dim the brush.
private struct EditCoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

/// The countdown's cover as a fill, the way the preview card fills with it:
/// the emoji's dominant colour, or the photo blurred.
private struct CountdownCoverFill: View {
    let emoji: String?
    let photoData: Data?
    let photoCrop: CountdownItem.PhotoCrop?

    var body: some View {
        ZStack {
            if let photoData, let photo = CountdownPreviewCard.cachedImage(from: photoData, crop: photoCrop) {
                Color.clear
                    .overlay {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .blur(radius: 60, opaque: true)
            } else if let emoji, let color = CountdownPreviewCard.cachedDominantColor(of: emoji) {
                color
            }
        }
        .animation(.spring(), value: emoji)
        .animation(.spring(), value: photoData)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Round avatar for a linked contact: the photo thumbnail when the contact
/// has one, otherwise their initials (or a person symbol when there are
/// none) on a neutral fill, like the monograms in Contacts.
private struct ContactAvatar: View {
    let contact: CountdownItem.LinkedContact
    var size: CGFloat = 40

    private var photo: UIImage? {
        guard let data = contact.thumbnailImageData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        ZStack {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color(UIColor.tertiarySystemFill))

                if contact.initials.isEmpty {
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.45, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    Text(contact.initials)
                        .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 4)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// Horizontal padding that keeps the preview card as wide as the form rows
/// below it. Next to a vertical bar (iPhone Duo) the form drops that side's
/// margin down to the safe area, so the card gives up its padding there too.
@available(iOS 27.1, *)
private struct FormRowWidthPadding: ViewModifier {
    let length: CGFloat
    @Environment(\.toolbarVerticalEdge) private var verticalBarEdge

    func body(content: Content) -> some View {
        content
            .padding(.leading, verticalBarEdge == .leading ? 0 : length)
            .padding(.trailing, verticalBarEdge == .trailing ? 0 : length)
    }
}

/// The form rows' horizontal margins, set to match the preview card's
/// padding: inside the attachments pager the form otherwise gave up most of
/// its trailing margin (unfolded iPhone Duo). Next to a vertical bar that
/// side keeps the form's own margin, which the card follows.
@available(iOS 27.1, *)
private struct FormRowMargins: ViewModifier {
    let length: CGFloat
    @Environment(\.toolbarVerticalEdge) private var verticalBarEdge

    func body(content: Content) -> some View {
        content
            .contentMargins(.leading, verticalBarEdge == .leading ? nil : length, for: .scrollContent)
            .contentMargins(.trailing, verticalBarEdge == .trailing ? nil : length, for: .scrollContent)
    }
}

/// Next to a vertical bar (folded iPhone Duo) the form drops the space it
/// otherwise keeps above its first section, leaving the first row almost
/// against the preview card. A top margin gives some of it back.
@available(iOS 27.1, *)
private struct VerticalBarFormTopMargin: ViewModifier {
    let length: CGFloat
    @Environment(\.toolbarVerticalEdge) private var verticalBarEdge

    func body(content: Content) -> some View {
        content.contentMargins(.top, verticalBarEdge == nil ? nil : length, for: .scrollContent)
    }
}

private extension View {
    @ViewBuilder
    func formRowWidthPadding(_ length: CGFloat) -> some View {
        if #available(iOS 27.1, *) {
            modifier(FormRowWidthPadding(length: length))
        } else {
            padding(.horizontal, length)
        }
    }

    @ViewBuilder
    func formRowMargins(_ length: CGFloat) -> some View {
        if #available(iOS 27.1, *) {
            modifier(FormRowMargins(length: length))
        } else {
            contentMargins(.horizontal, length, for: .scrollContent)
        }
    }

    @ViewBuilder
    func verticalBarFormTopMargin(_ length: CGFloat) -> some View {
        if #available(iOS 27.1, *) {
            modifier(VerticalBarFormTopMargin(length: length))
        } else {
            self
        }
    }
}
