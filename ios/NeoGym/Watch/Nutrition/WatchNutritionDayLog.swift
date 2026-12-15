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
                            WatchSlotToggle(time: slot.label, status: "Logged", kcal: slot.totals.kcal, expanded: expanded) {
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
                WatchSlotToggle(time: slot.label, status: "Planned", kcal: slot.totals.kcal, expanded: expanded) {
                    expanded.toggle()
                }
            } else {
                WatchSlotHeading(time: slot.label, status: "Planned", kcal: slot.totals.kcal)
                    .padding([.horizontal, .top], 9)
            }
            if !overlap || expanded {
                details.padding([.horizontal, .bottom], 9)
            }
        }
        .monospacedDigit()
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(WatchPalette.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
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
                Text("Log \(slot.label)").frame(minHeight: 44)
            }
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
    let status: String
    let kcal: Double
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 5) {
                WatchSlotHeading(time: time, status: status, kcal: kcal)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WatchPalette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Hide items" : "Show items")
    }
}

private struct WatchSlotHeading: View {
    let time: String
    let status: String
    let kcal: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                titleLine
                titleLine.font(.caption2.width(.condensed))
                VStack(alignment: .leading, spacing: 2) {
                    Text(time).fontWeight(.semibold)
                    Text(status).foregroundStyle(WatchPalette.accentSoftText)
                }
            }
            Text("\(NutritionMacroText.whole(kcal)) kcal")
                .foregroundStyle(WatchPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.caption)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var titleLine: some View {
        HStack(spacing: 4) {
            Text(time).fontWeight(.semibold).fixedSize()
            Spacer(minLength: 0)
            Text(status).foregroundStyle(WatchPalette.accentSoftText).fixedSize()
        }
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
