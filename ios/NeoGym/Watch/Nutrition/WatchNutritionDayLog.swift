import NeoGymKit
import SwiftUI

struct WatchNutritionDayLog: View {
    let payload: DailyIntakePayload
    let day: String
    let changeDay: (Int) -> Void
    let present: (NutritionPresentation.Screen) -> Void
    let log: (WatchNutritionChange) -> Void
    let refresh: () -> Void

    // The parent keys this view by date. Sample the clock once per visit,
    // not when a row scrolls into view or a sheet closes.
    @State var openingTime = IntakeGrouping.currentTimeInputValue()
    @State private var loggedOverrides: [String: Bool] = [:]

    var body: some View {
        let items = NutritionTimeline.items(day: payload.day, selectedPlan: payload.selectedPlan)
        let next = NutritionTimeline.nextPlannedId(items)
        let closest = NutritionTimeline.closestLoggedId(items, to: openingTime)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 7) {
                dateBar
                if items.isEmpty {
                    Text("Nothing logged yet")
                        .foregroundStyle(WatchPalette.textSecondary)
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
                ForEach(items) { item in
                    switch item {
                    case .logged(let slot):
                        let expanded = loggedOverrides[item.id] ?? (closest == item.id)
                        VStack(alignment: .leading, spacing: 5) {
                            WatchSlotToggle(time: slot.label, kcal: slot.totals.kcal,
                                            detail: NutritionTimeline.itemNames(item), logged: true,
                                            expanded: expanded) {
                                loggedOverrides[item.id] = !expanded
                            }
                            .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14))
                            if expanded { loggedRows(slot) }
                        }
                        .id(item.id)
                    case .planned(let slot, let overlap):
                        WatchPlannedSlot(slot: slot, overlap: overlap, next: next == item.id, log: log)
                    }
                }
                Button { present(.add) } label: {
                    Label("Food or meal", systemImage: "plus").frame(minHeight: 44)
                }
                .buttonStyle(.watchCapsule(.primary))
                planButton
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise").frame(minHeight: 44)
                }
                .buttonStyle(.watchCapsule())
            }
            .padding(.horizontal, 2)
        }
    }

    private var dateBar: some View {
        HStack(spacing: 0) {
            dayButton("chevron.left", "Previous day", -1)
            if day == "Today" {
                Text(day).frame(maxWidth: .infinity)
            } else {
                Button { changeDay(0) } label: {
                    VStack(spacing: 0) {
                        Text(day)
                        Text("Today").font(.caption2).foregroundStyle(WatchPalette.accentText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityLabel("\(day), return to today")
            }
            dayButton("chevron.right", "Next day", 1)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .monospacedDigit()
        .font(.body.weight(.medium))
        .buttonStyle(.plain)
    }

    private func dayButton(_ icon: String, _ label: String, _ offset: Int) -> some View {
        Button { changeDay(offset) } label: {
            Image(systemName: icon)
                .foregroundStyle(WatchPalette.accentText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var planButton: some View {
        Button { present(.plan) } label: {
            WatchNutritionRow(
                title: payload.selectedPlan?.name ?? "Choose plan",
                detail: payload.selectedPlan == nil ? "Optional" : "Change day plan",
                icon: "calendar"
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func loggedRows(_ slot: IntakeTimeSlot) -> some View {
        ForEach(slot.mealGroups, id: \.id) { group in
            if let meal = payload.day?.nutritionLogMeals.first(where: { $0.id == group.id }) {
                Button { present(.edit(.group(meal))) } label: {
                    WatchNutritionRow(title: meal.name, detail: NutritionMacroText.itemCount(group.entryCount),
                                      icon: "fork.knife")
                }
                .buttonStyle(.plain)
            }
        }
        ForEach(slot.entries.filter { $0.kind == .standalone }, id: \.entry.id) { row in
            if let entry = payload.day?.nutritionLogEntries.first(where: { $0.id == row.entry.id }) {
                Button { present(.edit(.entry(entry))) } label: { WatchNutritionRow(entry: entry) }
                    .buttonStyle(.plain)
            }
        }
    }
}

struct WatchPlannedSlot: View {
    let slot: NutritionPlanTimeSlot<NutritionPlanEntry>
    let overlap: Bool
    let next: Bool
    let log: (WatchNutritionChange) -> Void
    @State private var confirming = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if overlap {
                // Same time as logged food: one quiet line under the logged card.
                Button { expanded.toggle() } label: {
                    HStack(spacing: 5) {
                        ViewThatFits(in: .horizontal) {
                            Text("Also planned · \(NutritionMacroText.whole(slot.totals.kcal)) kcal").fixedSize()
                            Text("Planned · \(NutritionMacroText.whole(slot.totals.kcal)) kcal").fixedSize()
                            Text("Planned").fixedSize()
                        }
                        .font(.caption)
                        .foregroundStyle(WatchPalette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WatchPalette.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 9)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Also planned at \(slot.label), \(NutritionMacroText.whole(slot.totals.kcal)) kilocalories")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(expanded ? "Hide planned items" : "Show planned items")
            } else {
                WatchSlotHeading(time: slot.label, kcal: slot.totals.kcal, detail: "Planned", logged: false)
                    .padding([.horizontal, .top], 9)
            }
            if !overlap || expanded {
                details.padding([.horizontal, .bottom], 9)
            }
        }
        .monospacedDigit()
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(WatchPalette.strongBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .allowsHitTesting(false)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(slot.entries) { entry in
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.displayLabel).font(.body.weight(.medium))
                    Group {
                        switch entry {
                        case .food(let food):
                            Text("\(NutritionMath.formatEditableDecimal(food.grams)) g")
                        case .meal(let meal):
                            Text("Meal · \(NutritionMacroText.itemCount(meal.meal?.mealIngredients.count ?? 0))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(WatchPalette.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            WatchMacroCaption(totals: slot.totals)
            Button {
                if overlap { confirming = true }
                else { log(.logSlot(slot, confirmedOverlap: false)) }
            } label: {
                Text("Log").frame(minHeight: 44)
            }
            .accessibilityLabel("Log \(slot.label)")
            .buttonStyle(.watchCapsule(next && !overlap ? .primary : .secondary))
            .confirmationDialog("Log at \(slot.label)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Add planned items") { log(.logSlot(slot, confirmedOverlap: true)) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(NutritionTimeline.plannedSlotConfirmationMessage(slot))
            }
        }
    }
}

private struct WatchSlotToggle: View {
    let time: String
    let kcal: Double
    let detail: String
    let logged: Bool
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                WatchSlotHeading(time: time, kcal: kcal, detail: detail, logged: logged)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WatchPalette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Hide items" : "Show items")
    }
}

/// Time and kcal on the first line; what the slot holds (or "Planned") below.
/// Logged slots carry a check glyph; the solid/dashed card is the other cue.
private struct WatchSlotHeading: View {
    let time: String
    let kcal: Double
    let detail: String
    let logged: Bool

    private var kcalText: String { "\(NutritionMacroText.whole(kcal)) kcal" }

    var body: some View {
        // 40 mm: when time and kcal cannot share a line, kcal leads the second.
        ViewThatFits(in: .horizontal) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    timeLabel
                    Spacer(minLength: 4)
                    Text(kcalText).foregroundStyle(WatchPalette.textSecondary).fixedSize()
                }
                detailLabel(detail)
            }
            VStack(alignment: .leading, spacing: 2) {
                timeLabel
                if logged {
                    Text("\(kcalText) · \(detail)").foregroundStyle(WatchPalette.textSecondary).lineLimit(1)
                } else {
                    Text(kcalText).foregroundStyle(WatchPalette.textSecondary).lineLimit(1)
                    detailLabel(detail)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.caption)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(time), \(logged ? "Logged" : "Planned"), "
            + (logged ? "\(detail), " : "") + "\(NutritionMacroText.whole(kcal)) kilocalories")
        .accessibilityAddTraits(.isHeader)
    }

    private var timeLabel: some View {
        HStack(spacing: 4) {
            if logged {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(WatchPalette.accentSoftText)
            }
            Text(time).fontWeight(.semibold).fixedSize()
        }
    }

    private func detailLabel(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(logged ? WatchPalette.textSecondary : WatchPalette.accentSoftText)
            .lineLimit(1)
    }
}

struct WatchMacroCaption: View {
    let totals: MacroTotals

    var body: some View {
        Text(NutritionMacroText.entryCaption(amount: nil, totals: totals))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(WatchPalette.textSecondary)
            .accessibilityLabel(NutritionMacroText.entryAccessibility(amount: nil, totals: totals))
    }
}

struct WatchNutritionRow: View {
    let title: String
    let detail: String
    var icon: String?

    init(title: String, detail: String, icon: String? = nil) {
        self.title = title
        self.detail = detail
        self.icon = icon
    }

    init(entry: NutritionLogEntry) {
        let kcal = NutritionMath.loggedEntryMacroTotals(entry.loggedSnapshot).kcal
        self.init(title: entry.snapshotFoodName,
                  detail: "\(NutritionMath.formatEditableDecimal(entry.grams)) g · \(NutritionMacroText.whole(kcal)) kcal")
    }

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).foregroundStyle(WatchPalette.accentSoftText)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(WatchPalette.textSecondary).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                .foregroundStyle(WatchPalette.textSecondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 44)
        .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
