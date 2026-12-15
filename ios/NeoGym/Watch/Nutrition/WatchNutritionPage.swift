import NeoGymKit
import SwiftUI

/// A short vertical page keeps the next pages close. Push the timeline before
/// handing the Crown a potentially long list of slots.
struct WatchNutritionPage: View {
    @ObservedObject var model: WatchNutritionModel
    @ObservedObject var account: WatchAccountModel
    var showsLog = false
    @State private var dayLogOpen = false
    @State private var presentation: NutritionPresentation?
    @State private var warning: String?
    @State private var saved = 0
    @State private var failed = 0

    private var day: String {
        model.date == model.selection.today ? "Today" : DateOnly.formatShort(model.date)
    }

    var body: some View {
        Group {
            if account.profileError != nil {
                WatchMessageView(title: "Check sign-in", message: "Refresh your account to open the log.") {
                    Image(systemName: "person.crop.circle")
                } actions: {
                    Button("Retry") { account.refresh() }.buttonStyle(.watchCapsule(.primary))
                }
            } else if case .failed(let message, _) = model.state {
                WatchMessageView(title: "Day log", message: message) {
                    Image(systemName: "arrow.clockwise")
                } actions: {
                    Button("Refresh") { reload() }.buttonStyle(.watchCapsule(.primary))
                }
            } else if let payload = model.state.value {
                content(payload)
                    .disabled(model.busy || account.isReadingProfile)
                    .overlay { if model.busy { ProgressView() } }
            } else {
                ProgressView("Opening log…")
            }
        }
        // Keep this destination mounted while changing days replaces the
        // summary with loading or retry UI.
        .navigationDestination(isPresented: $dayLogOpen) {
            WatchNutritionPage(model: model, account: account, showsLog: true)
                .navigationTitle("Day log")
                .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: model.date) { _, _ in presentation = nil }
        .sheet(item: $presentation) { sheet in
            NavigationStack {
                switch sheet.screen {
                case .add:
                    WatchNutritionPicker(model: model, day: day, submit: submit)
                case .edit(let item):
                    WatchNutritionEditor(draft: WatchNutritionDraft(item), day: day, submit: submit)
                case .plan:
                    WatchPlanPicker(model: model, day: day, submit: submit)
                }
            }
            .disabled(model.busy || account.isReadingProfile || model.state.errorMessage != nil)
            .overlay { if model.isSaving { ProgressView("Saving…") } }
            .interactiveDismissDisabled(model.isSaving)
            .tint(WatchPalette.accentText)
            .nutritionWarning($warning)
        }
        .nutritionWarning($warning, enabled: presentation == nil)
        .sensoryFeedback(.success, trigger: saved)
        .sensoryFeedback(.error, trigger: failed)
    }

    @ViewBuilder private func content(_ payload: DailyIntakePayload) -> some View {
        if showsLog {
            WatchNutritionDayLog(
                payload: payload, day: day,
                changeDay: { offset in
                    let date = offset == 0 ? DateOnly.todayLocalISO() : IntakeGrouping.addLocalDateDays(model.date, days: offset)
                    Task { await model.load(date: date) }
                },
                present: present, log: submit, refresh: reload
            )
            .id(model.date)
        } else {
            // Today suggests the open planned slot nearest the clock; other days the first.
            WatchNutritionOverview(
                payload: payload, day: day,
                now: model.date == model.selection.today ? IntakeGrouping.currentTimeInputValue() : nil,
                add: { present(.add) }, log: { dayLogOpen = true },
                logSlot: { submit(.logSlot($0, confirmedOverlap: false)) }
            )
        }
    }

    private func reload() { Task { await model.load() } }

    private func present(_ screen: NutritionPresentation.Screen) {
        presentation = NutritionPresentation(date: model.date, screen: screen)
    }

    private func submit(_ change: WatchNutritionChange) {
        let date = presentation?.date ?? model.date
        Task {
            if let message = await model.perform(change, for: date) {
                if model.state.errorMessage != nil { presentation = nil }
                warning = message
                failed += 1
            } else {
                presentation = nil
                saved += 1
            }
        }
    }
}

struct NutritionPresentation: Identifiable {
    enum Screen {
        case add
        case edit(WatchNutritionDraft.Item)
        case plan
    }

    let id = UUID()
    let date: String
    let screen: Screen
}

private extension View {
    func nutritionWarning(_ message: Binding<String?>, enabled: Bool = true) -> some View {
        alert("Check log", isPresented: Binding(
            get: { enabled && message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

struct WatchNutritionOverview: View {
    let payload: DailyIntakePayload
    let day: String
    /// Local "HH:mm" when the displayed date is today, otherwise nil.
    let now: String?
    let add: () -> Void
    let log: () -> Void
    let logSlot: (NutritionPlanTimeSlot<NutritionPlanEntry>) -> Void

    @ScaledMetric(relativeTo: .caption) private var smallLabel: CGFloat = 12

    var body: some View {
        GeometryReader { bounds in
            summary(compact: bounds.size.width < 180)
        }
    }

    private func summary(compact: Bool) -> some View {
        let eaten = payload.loggedTotals
        let goal = payload.targetTotals
        return ScrollView {
            VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(NutritionMacroText.whole(eaten.kcal))
                        .font(compact ? .title3.bold() : .title2.bold())
                    if let goal {
                        Text("/ \(NutritionMacroText.whole(goal.kcal))")
                            .foregroundStyle(WatchPalette.textSecondary)
                    }
                    Text("kcal").foregroundStyle(WatchPalette.textSecondary)
                }
                .font(.caption)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityElement(children: .combine)
                VStack(spacing: compact ? 2 : 4) {
                    macro("Protein", eaten.protein, goal?.protein, WatchPalette.chart1)
                    macro("Carbs", eaten.carbs, goal?.carbs, WatchPalette.carbs)
                    macro("Fat", eaten.fat, goal?.fat, WatchPalette.textSecondary)
                }
                .font(compact ? .system(size: smallLabel) : .caption)
                if let slot = NutritionTimeline.suggestedPlannedSlot(
                    NutritionTimeline.items(day: payload.day, selectedPlan: payload.selectedPlan), near: now
                ) {
                    nextSlot(slot)
                }
                HStack(spacing: 8) {
                    Button(action: log) {
                        Label(day == "Today" ? "Day log" : day, systemImage: "list.bullet")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.watchCapsule())
                    Button(action: add) {
                        Image(systemName: "plus").font(.headline)
                            .frame(width: 44, height: 44)
                            .background(WatchPalette.accentFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log food or meal for \(day)")
                }
                .padding(.horizontal, compact ? 6 : 8)
            }
            .padding(.horizontal, 4)
        }
    }

    /// One tap logs the suggested slot at its planned time. Only slots with
    /// nothing logged at their time are suggested, so no confirmation is needed.
    private func nextSlot(_ slot: NutritionPlanTimeSlot<NutritionPlanEntry>) -> some View {
        let names = slot.entries.map(\.displayLabel).joined(separator: ", ")
        let kcal = NutritionMacroText.whole(slot.totals.kcal)
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                ViewThatFits(in: .horizontal) {
                    Text("\(slot.label) · \(kcal) kcal").fixedSize()
                    Text(slot.label).fixedSize()
                }
                .font(.caption2)
                .foregroundStyle(WatchPalette.textSecondary)
                Text(names).font(.footnote.weight(.semibold)).lineLimit(1)
            }
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Planned at \(slot.label): \(names), \(kcal) kilocalories")
            Button { logSlot(slot) } label: {
                Text("Log")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 36)
                    .background(WatchPalette.accentFill, in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log \(slot.label) from plan")
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func macro(_ name: String, _ amount: Double, _ target: Double?, _ tint: Color) -> some View {
        let value = NutritionMacroText.whole(amount)
        let goal = target.map { NutritionMacroText.whole($0) }
        return VStack(spacing: 1) {
            HStack(spacing: 3) {
                Text(name).foregroundStyle(WatchPalette.textSecondary)
                Spacer(minLength: 0)
                Text(value).fontWeight(.semibold)
                if let goal { Text("/ \(goal)").foregroundStyle(WatchPalette.textSecondary) }
                Text("g").foregroundStyle(WatchPalette.textSecondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let target, target > 0 {
                GeometryReader { bounds in
                    Capsule().fill(WatchPalette.fill)
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint).frame(width: bounds.size.width * min(1, amount / target))
                        }
                }
                .frame(height: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value) grams" + (goal.map { " of \($0)" } ?? ""))
    }
}
