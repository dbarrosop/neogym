import Foundation
import Nhost
import XCTest
@testable import NeoGymKit

private struct ProjectionHealthImporter: DailyEnergyHealthImporting {
    func dailyEnergyEntries() async throws -> [HealthDailyEnergy] { [] }
}

final class DailyEnergyProjectionIntegrationTests: XCTestCase {
    private let today = "2026-11-02"
    private let now = ISO8601DateFormatter().date(from: "2026-11-02T12:00:00Z")!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func energy(_ date: String, active: Double = 400, resting: Double = 1000) -> JSONValue {
        .object(["id": .string(date), "energyOn": .string(date), "activeKcal": .number(active),
                 "restingKcal": .number(resting), "notes": .string("Imported from Apple Health")])
    }

    private func profileResponse(curve: JSONValue) -> JSONValue {
        .object([
            "nutritionDays": .array([.object([
                "id": .string("day"), "logDate": .string(today),
                "nutritionLogEntries": .array([]), "nutritionLogMeals": .array([])
            ])]),
            "nutritionPlans": .array([]), "meals": .array([]), "foods": .array([]),
            "energyActivityProfiles": .array([.object([
                "profileOn": .string(today), "dayCount": .number(14), "remainingKcal": curve
            ])]),
            "dailyEnergyEntries": .array([
                energy("2026-10-05", resting: 1800),
                .object(["id": .string("current"), "energyOn": .string(today), "activeKcal": .number(400),
                         "restingKcal": .number(1000), "notes": .string(HealthImportMarker.note),
                         "activeThrough": .string("2026-11-02T11:15:00Z"),
                         "restingThrough": .string("2026-11-02T11:00:00+00:00"),
                         "updatedAt": .string("2026-11-02T11:30:00Z")])
            ])
        ])
    }

    @MainActor
    func testSharedForecastAcrossOverviewWidgetIntakeAndProvisionalWatchReadings() async throws {
        let response = profileResponse(curve: .array((0...24).map { .number(Double(24 - $0) * 20) }))
        let fake = FakeGraphQLService(replies: [
            .json(response), .json(response), .json(response),
            .json(.object(["deleteNutritionDay": .object(["id": .string("day")])]))
        ])
        let repo = NutritionFoodMealRepository(graphQL: fake)
        let overview = try await repo.nutritionOverview()
        let card = TodayBalanceSummary(payload: overview, today: today, calendar: calendar)
        let summary = EnergyBalanceOverviewSummary(payload: overview, today: today, calendar: calendar)
        let widget = EnergyBalanceWidgetSnapshot(summary: summary, userMarker: "owner", generatedAt: now)
        // 11:15 activity, 11:00 rest, 11:30 upload, noon snapshot.
        XCTAssertEqual(card.projection?.remainingActiveKcal, 255)
        XCTAssertEqual(card.projection?.estimatedBurnedKcal, 2630) // 1400 + 975 + 255
        XCTAssertEqual(widget.estimatedNetKcal, -2630)
        XCTAssertEqual(widget.netKcal, -1400)
        let service = WatchEnergyService(graphQL: fake, energy: DailyEnergyRepository(graphQL: fake),
                                         importer: ProjectionHealthImporter(), calendar: calendar)
        let watch = try await service.refresh(userID: "owner", syncHealth: false, now: now)
        XCTAssertEqual(watch.projection, card.projection)
        XCTAssertEqual(watch.sevenDayAverageNet, -1400)
        var noProfile = watch
        noProfile.activityProfile = nil
        XCTAssertFalse(watch.hasSameDisplayValues(as: noProfile))
        let suite = "neogym.tests.watch.forecast.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let store = WatchEnergySnapshotStore(suite: suite)
        XCTAssertTrue(store.save(noProfile))
        XCTAssertTrue(store.saveReportingDisplayChange(watch).displayValuesChanged)
        XCTAssertEqual(store.load(for: today)?.projection, card.projection)
        XCTAssertFalse(store.saveReportingDisplayChange(watch).displayValuesChanged)
        XCTAssertTrue(store.saveReportingDisplayChange(noProfile).displayValuesChanged)
        let local = try XCTUnwrap(WatchLocalEnergyPolicy.estimate(
            from: watch, imported: [HealthDailyEnergy(
                energyOn: today, activeKcal: 500, restingKcal: 1100,
                activeThrough: now.addingTimeInterval(-360), restingThrough: now.addingTimeInterval(-1200)
            )],
            ownerID: "owner", today: today, now: now, calendar: calendar
        ))
        let merged = WatchLocalEnergyPolicy.overlay(local: local, onto: watch, syncFailed: true)
        XCTAssertEqual(merged.burnedKcal, 1600)
        XCTAssertEqual(merged.projection?.estimatedBurnedKcal, 2767) // 1600 + 925 + 242
        let cleared = WatchLocalEnergyPolicy.overlay(local: local, onto: noProfile, syncFailed: true)
        XCTAssertEqual(cleared.projection?.estimatedBurnedKcal, 2525)
        let intake = DailyIntakeViewModel(date: today, repository: repo)
        await intake.load()
        XCTAssertEqual(intake.payload?.energyProjection(date: today, today: today, calendar: calendar), card.projection)
        let deleted = await intake.deleteDay()
        XCTAssertTrue(deleted)
        XCTAssertNil(intake.day)
        XCTAssertEqual(intake.payload?.energyProjection(date: today, today: today, calendar: calendar), card.projection)
        let requests = await fake.requestsSnapshot()
        for request in requests.prefix(3) {
            XCTAssertTrue(request.query.contains(EnergyActivityProfileSelection.fields))
            XCTAssertTrue(request.query.contains("updatedAt"))
            XCTAssertTrue(request.query.contains("activeThrough"))
            XCTAssertTrue(request.query.contains("restingThrough"))
            XCTAssertTrue(request.query.contains("notes"))
        }
        XCTAssertTrue(requests[0].query.contains("limit: 29"))
    }

    func testMalformedCurveDoesNotLoseActualsOrRestingForecast() async throws {
        let fake = FakeGraphQLService(replies: [.json(profileResponse(curve: .string("invalid")))])
        let payload = try await NutritionFoodMealRepository(graphQL: fake).nutritionOverview()
        XCTAssertNil(payload.activityProfile)
        XCTAssertEqual(payload.balance(for: today).caloriesOut, 1400)
        XCTAssertEqual(payload.energyProjection(today: today, calendar: calendar)?.estimatedBurnedKcal, 2375)
    }

    func testWatchFetchesLongerEnergyHistoryAndSelectsTodayRatherThanFirstHistoryRow() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "nutritionDays": .array([]),
            "dailyEnergyEntries": .array([energy("2026-11-01", resting: 1800), energy(today)])
        ]))])
        let service = WatchEnergyService(graphQL: fake, energy: DailyEnergyRepository(graphQL: fake),
                                         importer: ProjectionHealthImporter(), calendar: calendar)
        let snapshot = try await service.refresh(userID: "owner", syncHealth: false, now: now)
        XCTAssertEqual(snapshot.burnedKcal, 1400)
        XCTAssertEqual(snapshot.netKcal, -1400)
        XCTAssertEqual(snapshot.projection?.estimatedBurnedKcal, 2200)
        XCTAssertEqual(snapshot.projection?.estimatedNetKcal, -2200)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests[0].variables?["since"], .string("2026-10-26"))
        XCTAssertEqual(requests[0].variables?["energySince"], .string("2026-10-05"))
        XCTAssertTrue(requests[0].query.contains("_gte: $energySince, _lte: $date"))
    }

    func testWatchHistoryWithoutCurrentRowDoesNotInventRecordedOrProjectedBurn() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "nutritionDays": .array([]), "dailyEnergyEntries": .array([energy("2026-11-01", resting: 1800)])
        ]))])
        let service = WatchEnergyService(graphQL: fake, energy: DailyEnergyRepository(graphQL: fake),
                                         importer: ProjectionHealthImporter(), calendar: calendar)
        let snapshot = try await service.refresh(userID: "owner", syncHealth: false, now: now)
        XCTAssertNil(snapshot.burnedKcal)
        XCTAssertNil(snapshot.netKcal)
        XCTAssertNil(snapshot.projection)
    }

    func testProvisionalWatchUpdatesKeepBaselineAndChangingForecastReloadsComplication() throws {
        let baseline = try XCTUnwrap(DailyRestingEnergyBaseline(today: today, history: [
            DailyEnergy(id: "prior", energyOn: "2026-11-01", restingKcal: 1800)
        ]))
        let original = WatchEnergySnapshot(userID: "owner", localDate: today, consumedKcal: 2000,
                                           burnedKcal: 1400, activeKcal: 400, restingKcal: 1000,
                                           updatedAt: now, rowSource: .imported, restingBaseline: baseline)
        let withoutBaseline = WatchEnergySnapshot(userID: "owner", localDate: today, consumedKcal: 2000,
                                                  burnedKcal: 1400, activeKcal: 400, restingKcal: 1000,
                                                  updatedAt: now, rowSource: .imported)
        XCTAssertFalse(original.hasSameDisplayValues(as: withoutBaseline))
        let closeBaseline = try XCTUnwrap(DailyRestingEnergyBaseline(today: today, history: [
            DailyEnergy(id: "prior", energyOn: "2026-11-01", restingKcal: 1800.3)
        ]))
        let sameVisibleNet = WatchEnergySnapshot(userID: "owner", localDate: today, consumedKcal: 2000,
                                                 burnedKcal: 1400, activeKcal: 400, restingKcal: 1000,
                                                 updatedAt: now, rowSource: .imported, restingBaseline: closeBaseline)
        XCTAssertTrue(original.hasSameDisplayValues(as: sameVisibleNet))
        let local = try XCTUnwrap(WatchLocalEnergyPolicy.estimate(
            from: original, imported: [HealthDailyEnergy(energyOn: today, activeKcal: 600, restingKcal: 1100)],
            ownerID: "owner", today: today, now: now
        ))
        XCTAssertEqual(local.restingBaseline, baseline)
        XCTAssertEqual(local.burnedKcal, 1700)
        XCTAssertEqual(local.netKcal, 300)
        XCTAssertEqual(local.projection?.estimatedBurnedKcal, 2400)
        XCTAssertEqual(local.projection?.estimatedNetKcal, -400)
        XCTAssertNil(WatchLocalEnergyPolicy.estimate(from: original, imported: [], ownerID: "other",
                                                    today: today, now: now))
        XCTAssertNil(WatchLocalEnergyPolicy.estimate(from: original, imported: [], ownerID: "owner",
                                                    today: "2026-11-03", now: now))
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WatchEnergySnapshot.self, from: encoded)
        XCTAssertEqual(decoded.projection, original.projection)
        let legacy = try JSONDecoder().decode(WatchEnergySnapshot.self, from: JSONEncoder().encode(withoutBaseline))
        XCTAssertNil(legacy.projection)
        XCTAssertEqual(legacy.netKcal, 600)
    }

    func testIntakeRepositoryKeepsHistorySeparateFromTodaysActualEnergy() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "nutritionDays": .array([]), "nutritionPlans": .array([]), "meals": .array([]), "foods": .array([]),
            "dailyEnergyEntries": .array([energy("2026-11-01", resting: 1800), energy(today)])
        ]))])
        let payload = try await NutritionFoodMealRepository(graphQL: fake).openDailyIntake(date: today)
        XCTAssertEqual(payload.dailyEnergy?.energyOn, today)
        XCTAssertEqual(payload.energyHistory.count, 2)
        XCTAssertEqual(payload.calorieBalance.caloriesOut, 1400)
        XCTAssertEqual(payload.energyProjection(date: today, today: today)?.estimatedBurnedKcal, 2200)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests[0].variables?["since"], .string("2026-10-05"))
    }

    func testOverviewKeepsFutureBrowsingRowsWithoutCrowdingTodayOutOfBalance() async throws {
        let loggedFood = NutritionLogEntry(
            id: "entry", grams: .number(200), position: 0, slotTime: "12:00", snapshotFoodName: "Food",
            snapshotKcalPer100g: .number(1000), snapshotFatPer100g: .number(0),
            snapshotCarbsPer100g: .number(0), snapshotProteinPer100g: .number(0),
            snapshotFiberPer100g: .number(0), snapshotSugarPer100g: .number(0)
        )
        let future = NutritionDay(id: "future", logDate: "2026-11-03")
        let current = NutritionDay(id: "today", logDate: today, nutritionLogEntries: [loggedFood])
        let rows = [DailyEnergy(id: "current", energyOn: today, activeKcal: 400, restingKcal: 1000),
                    DailyEnergy(id: "prior", energyOn: "2026-11-01", restingKcal: 1800)]
        let payload = NutritionOverviewPayload(days: [future], dailyEnergyEntries: rows, balanceDays: [current])
        XCTAssertEqual(payload.days.map(\.id), ["future"])
        XCTAssertEqual(payload.balance(for: today).caloriesIn, 2000)
        XCTAssertEqual(payload.energyProjection(today: today)?.estimatedNetKcal, -200)
        let duplicate = NutritionOverviewPayload(days: [current], dailyEnergyEntries: rows, balanceDays: [current])
        XCTAssertEqual(duplicate.balance(for: today).caloriesIn, 2000)

        let fake = FakeGraphQLService(replies: [.json(.object([
            "nutritionDays": .array([]), "balanceDays": .array([.object([
                "id": .string("current"), "logDate": .string(today),
                "nutritionLogEntries": .array([]), "nutritionLogMeals": .array([])
            ])]), "dailyEnergyEntries": .array([])
        ]))])
        let decoded = try await NutritionFoodMealRepository(graphQL: fake).nutritionOverview()
        XCTAssertEqual(decoded.balanceDays.first?.logDate, today)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests[0].variables?["through"], .string(DateOnly.todayLocalISO()))
        XCTAssertTrue(requests[0].query.contains("balanceDays: nutritionDays"))
    }

    func testIPhoneWidgetCarriesEstimatesAndRawNumbers() throws {
        let payload = NutritionOverviewPayload(days: [], dailyEnergyEntries: [
            DailyEnergy(id: "today", energyOn: today, activeKcal: 400, restingKcal: 1000),
            DailyEnergy(id: "prior", energyOn: "2026-11-01", restingKcal: 1800)
        ])
        let summary = EnergyBalanceOverviewSummary(payload: payload, today: today)
        let snapshot = EnergyBalanceWidgetSnapshot(summary: summary, userMarker: "owner", generatedAt: now)
        XCTAssertEqual(snapshot.estimatedBurnedKcal, summary.projection?.estimatedBurnedKcal)
        XCTAssertEqual(snapshot.estimatedNetKcal, summary.projection?.estimatedNetKcal)
        XCTAssertEqual(snapshot.burnedKcal, summary.caloriesOut)
        XCTAssertEqual(snapshot.netKcal, summary.net)
        let decoded = try JSONDecoder().decode(EnergyBalanceWidgetSnapshot.self,
                                               from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded, snapshot)
    }
}
