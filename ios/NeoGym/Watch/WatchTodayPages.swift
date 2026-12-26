import NeoGymKit
import SwiftUI

/// The display for today's same-owner snapshot, or nil before the first read today.
@MainActor
private func todayDisplay<Runtime: WatchPageRuntime>(_ runtime: Runtime) -> EnergyBalanceDisplay? {
    guard let snapshot = runtime.snapshot else { return nil }
    let display = EnergyBalanceDisplay(snapshot.displayInput, at: runtime.displayDate)
    return display.isCurrentDay ? display : nil
}

/// Lead with estimated net, keeping the recorded balance and sync controls
/// on the same scrollable page. Without a forecast, lead with actuals instead.
struct WatchTodayPage<Runtime: WatchPageRuntime, Account: WatchPageAccount>: View {
    @ObservedObject var runtime: Runtime
    @ObservedObject var account: Account

    var body: some View {
        let display = todayDisplay(runtime)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let display, let forecast = display.endOfDayNet {
                    VStack(alignment: .leading, spacing: 2) {
                        headline("By end of day", value: forecast)
                        if let burned = display.endOfDayBurned {
                            WatchValueRow(label: "Est. burn", value: burned)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(display.endOfDayAccessibility ?? forecast)
                    .accessibilityHint("Counts only food logged so far")
                    Rectangle().fill(WatchPalette.separator).frame(height: 1)
                } else {
                    if let display, display.hasEnergy {
                        headline("So far today", value: display.balance)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(display.balanceAccessibility)
                    }
                    if let message = WatchEndOfDayEstimate.unavailableMessage(
                        snapshot: runtime.snapshot, at: runtime.displayDate
                    ) {
                        Text(message)
                            .font(WatchType.caption)
                            .foregroundStyle(WatchPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let display {
                    recordedValues(display)
                    if display.split != nil { energySplit(display) }
                    WatchValueRow(label: "7-day avg", value: display.sevenDayAverage)
                        .accessibilityLabel(display.sevenDayAverageAccessibility)
                        .padding(.top, 4)
                }
                syncRow
                if let error = account.profileError {
                    WatchNote(text: "\(error) Tap Refresh to retry.")
                }
                if let error = runtime.errorMessage {
                    WatchNote(text: error)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func headline(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(WatchType.caption)
                .foregroundStyle(WatchPalette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.68)
                Text("kcal")
                    .font(WatchType.body)
                    .foregroundStyle(WatchPalette.textSecondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    private func recordedValues(_ display: EnergyBalanceDisplay) -> some View {
        VStack(spacing: 2) {
            if display.endOfDayNet != nil || !display.hasEnergy {
                WatchValueRow(label: "So far", value: display.balance)
                    .accessibilityLabel(display.balanceAccessibility)
            }
            WatchValueRow(label: "In", value: display.consumed)
                .accessibilityLabel(display.inAccessibility)
            WatchValueRow(label: "Out", value: display.burned)
                .accessibilityLabel(display.outAccessibility)
        }
    }

    private func energySplit(_ display: EnergyBalanceDisplay) -> some View {
        VStack(spacing: 4) {
            EnergySplitBar(split: display.split, restingColor: WatchPalette.chart1,
                           activeColor: WatchPalette.chart2, trackColor: WatchPalette.fill)
                .frame(height: 7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(display.splitAccessibility ?? "")
            HStack(spacing: 9) {
                legend(WatchPalette.chart1, "Resting \(display.resting)")
                legend(WatchPalette.chart2, "Active \(display.active)")
            }
            .font(.system(size: 11))
            .foregroundStyle(WatchPalette.textSecondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityHidden(true)
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
            Text(text)
        }
    }

    private var syncRow: some View {
        HStack(spacing: 4) {
            Group {
                if let snapshot = runtime.snapshot {
                    // Provisional Health estimates and backend reads share one label.
                    Text("Last sync \(snapshot.updatedAt, style: .time)")
                } else {
                    Text("Not synced yet")
                }
            }
            .font(WatchType.small)
            .foregroundStyle(WatchPalette.textTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await runtime.refreshFromPage() }
            } label: {
                Group {
                    if runtime.isRefreshing {
                        ProgressView().scaleEffect(0.6)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchPalette.accentText)
                    }
                }
                .frame(width: 30, height: 30)
                .background(WatchPalette.fill, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(runtime.isRefreshing || !runtime.contextReady || account.isReadingProfile)
            .accessibilityLabel("Refresh")
            .accessibilityHint("Reads today's numbers again")
        }
    }
}

/// Before the first read: NeoGym asks for read-only active and resting energy.
struct WatchHealthAccessPage<Runtime: WatchPageRuntime, Account: WatchPageAccount>: View {
    @ObservedObject var runtime: Runtime
    @ObservedObject var account: Account

    var body: some View {
        WatchMessageView(
            title: "Allow Health access",
            message: "NeoGym reads active and resting energy. It never writes to Health."
        ) {
            Image(systemName: "heart.fill")
                .font(.system(size: 26))
                .foregroundStyle(WatchPalette.health)
        } actions: {
            Button("Allow") { Task { await runtime.enableHealth() } }
                .buttonStyle(.watchCapsule(.primary))
                .disabled(!runtime.contextReady || account.isReadingProfile || account.profileError != nil)
            if let error = account.profileError {
                WatchNote(text: error)
                Button("Retry") { account.refresh() }
                    .buttonStyle(.watchCapsule())
                    .disabled(!runtime.contextReady || account.isReadingProfile)
            }
            if let error = runtime.errorMessage {
                WatchNote(text: error)
            }
        }
    }
}
