import NeoGymKit
import SwiftUI

struct WatchNutritionEditor: View {
    @State var draft: WatchNutritionDraft
    let day: String
    let submit: (WatchNutritionChange) -> Void
    @State private var confirmDelete = false
    @ScaledMetric(relativeTo: .caption) private var smallLabel: CGFloat = 12

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if day != "Today" {
                    Text(day).font(.caption).foregroundStyle(WatchPalette.accentSoftText)
                }
                heading
                if draft.editsAmount { amount }
                HStack(spacing: 6) {
                    if draft.editsTime {
                        NavigationLink {
                            WatchEatenTime(time: $draft.time)
                        } label: {
                            Text(IntakeGrouping.formatTimeOfDay(draft.time))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.watchCapsule())
                        .accessibilityLabel("Time eaten, \(IntakeGrouping.formatTimeOfDay(draft.time))")
                    }
                    Button { submit(.save(draft)) } label: {
                        Text(draft.isNew ? "Log" : "Save").frame(minHeight: 44)
                    }
                    .buttonStyle(.watchCapsule(.primary))
                    .disabled(!draft.canSave)
                }
                if !draft.editsTime {
                    Text("Time follows meal").font(.caption).foregroundStyle(WatchPalette.textSecondary)
                }
                ingredients
                if !draft.isNew { deleteButton }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle(draft.isNew ? "Log" : "Edit")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var heading: some View {
        let totals = draft.totals
        return VStack(spacing: 2) {
            if case .group = draft.item {
                TextField("Meal name", text: $draft.name)
            } else {
                Text(draft.name).font(.headline).multilineTextAlignment(.center)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { calories(totals); WatchMacroCaption(totals: totals) }
                // A compact line keeps time and Save above the 40 mm bezel.
                HStack(spacing: 5) {
                    Text("\(NutritionMacroText.whole(totals.kcal)) kcal").fontWeight(.semibold)
                    Text(NutritionMacroText.entryCaption(amount: nil, totals: totals))
                        .foregroundStyle(WatchPalette.textSecondary)
                }
                .font(.system(size: smallLabel))
                .monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(NutritionMacroText.whole(totals.kcal)) kilocalories, "
                    + NutritionMacroText.entryAccessibility(amount: nil, totals: totals))
                VStack(spacing: 1) { calories(totals); WatchMacroCaption(totals: totals) }
            }
        }
    }

    private func calories(_ totals: MacroTotals) -> some View {
        Text("\(NutritionMacroText.whole(totals.kcal)) kcal")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .accessibilityLabel("\(NutritionMacroText.whole(totals.kcal)) kilocalories")
    }

    private func canOpenIngredients(of meal: NutritionLogMeal) -> Bool {
        draft.name == meal.name && (meal.slotTime == nil || draft.time == IntakeGrouping.timeToInputValue(meal.slotTime))
    }

    @ViewBuilder private func ingredientHeader(_ meal: NutritionLogMeal) -> some View {
        if canOpenIngredients(of: meal) {
            Text("Foods in meal").font(.caption).foregroundStyle(WatchPalette.textSecondary)
                .accessibilityAddTraits(.isHeader)
        } else {
            WatchNote(text: "Save meal edits before changing foods.")
        }
    }

    private var amount: some View {
        HStack(spacing: 2) {
            adjustButton(-10)
            NavigationLink {
                WatchPortionPicker(grams: $draft.grams)
            } label: {
                HStack(spacing: 3) {
                    Text("\(draft.grams) g")
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WatchPalette.accentSoftText)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Amount, \(draft.grams) grams")
            .accessibilityHint("Adjust with the Digital Crown or enter grams")
            adjustButton(10)
        }
        .buttonStyle(.plain)
        .background(WatchPalette.card, in: Capsule())
    }

    private func adjustButton(_ step: Int) -> some View {
        let current = NutritionMath.parseMacroInput(draft.grams) ?? 0
        return Button {
            draft.grams = NutritionMath.formatEditableDecimal(.number(current + Double(step)))
        } label: {
            Image(systemName: step < 0 ? "minus" : "plus")
                .foregroundStyle(WatchPalette.accentSoftText)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .accessibilityLabel(step < 0 ? "Subtract 10 grams" : "Add 10 grams")
        .disabled(step < 0 && current <= 10)
    }

    @ViewBuilder private var ingredients: some View {
        if case .group(let meal) = draft.item {
            ingredientHeader(meal)
            ForEach(meal.nutritionLogEntries) { entry in
                NavigationLink {
                    WatchNutritionEditor(draft: WatchNutritionDraft(.entry(entry)), day: day, submit: submit)
                } label: {
                    WatchNutritionRow(entry: entry)
                }
                .buttonStyle(.plain)
                .disabled(!canOpenIngredients(of: meal))
            }
        }
        if case .meal(let meal) = draft.item {
            ForEach(meal.mealIngredients) { ingredient in
                WatchValueRow(label: ingredient.food?.name ?? "Food",
                              value: "\(NutritionMath.formatEditableDecimal(ingredient.grams)) g")
            }
        }
    }

    private var deleteButton: some View {
        let group: Bool
        let name: String
        if case .group(let meal) = draft.item {
            group = true
            name = meal.name
        } else {
            group = false
            name = draft.name
        }
        return Button("Delete", role: .destructive) { confirmDelete = true }
            .buttonStyle(.watchCapsule(.destructive))
            .confirmationDialog("Delete \(name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(group ? "Delete meal" : "Delete food", role: .destructive) { submit(.delete(draft.item)) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(group ? "Removes the meal and all its foods from this log." : "Removes only this food from the log.")
            }
    }
}

/// Keep time-of-day independent of the selected date, time zone and DST gaps.
struct WatchEatenTime: View {
    @Binding var time: String
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(time: Binding<String>) {
        _time = time
        let parts = time.wrappedValue.split(separator: ":").compactMap { Int($0) }
        let minutes = parts.count == 2 ? parts[0] * 60 + parts[1] : 0
        _date = State(initialValue: Date(timeIntervalSinceReferenceDate: Double(minutes * 60)))
    }

    private var clock: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    var body: some View {
        VStack {
            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                .environment(\.timeZone, clock.timeZone)
                .environment(\.calendar, clock)
                .monospacedDigit()
            Button("Done") {
                time = IntakeGrouping.currentTimeInputValue(date, calendar: clock)
                dismiss()
            }
            .buttonStyle(.watchCapsule(.primary))
        }
        .navigationTitle("Time eaten")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The Crown changes a draft only on this screen. It remains available for
/// scrolling on the editor, and precise fractional weights can be entered by text.
struct WatchPortionPicker: View {
    @Binding var grams: String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var turning: Bool
    @State private var amount: String
    @State private var typed = ""

    init(grams: Binding<String>) {
        _grams = grams
        _amount = State(initialValue: grams.wrappedValue)
    }

    private var crownValue: Binding<Double> {
        Binding(
            get: { min(5000, max(1, NutritionMath.parseMacroInput(amount) ?? 100)) },
            set: {
                typed = ""
                amount = NutritionMath.formatEditableDecimal(.number($0.rounded()))
            }
        )
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "digitalcrown.arrow.clockwise")
                    .font(.caption).foregroundStyle(WatchPalette.accentText)
                Text("\(amount) g").font(.title3.bold()).monospacedDigit()
            }
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Turn Crown, \(amount) grams")
            .focusable()
            .focused($turning)
            .digitalCrownRotation(crownValue, from: 1, through: 5000, by: 1,
                                  sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            TextField("Exact grams", text: $typed)
                .onChange(of: typed) { _, value in
                    if !value.isEmpty { amount = value }
                }
                .accessibilityLabel("Enter grams")
            Button("Done") {
                grams = amount
                dismiss()
            }
            .buttonStyle(.watchCapsule(.primary))
            .disabled((NutritionMath.parseMacroInput(amount) ?? 0) <= 0)
        }
        .onAppear { turning = true }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
    }
}
