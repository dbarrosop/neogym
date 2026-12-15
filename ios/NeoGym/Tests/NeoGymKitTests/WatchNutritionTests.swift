import Foundation
import XCTest
@testable import NeoGymKit

@MainActor
final class WatchNutritionTests: XCTestCase {
    private let day = FakeGraphQLReply.json(.object(["nutritionDays": .array([nutritionDayFixture])]))
    private let empty = FakeGraphQLReply.json(.object(["nutritionDays": .array([])]))
    private let date = "2026-06-27"
    private var saves = 0
    private var allowed = true

    private func model(_ fake: any GraphQLServicing,
                       access: @escaping @MainActor @Sendable () -> Bool = { true }) -> WatchNutritionModel {
        WatchNutritionModel(graphQL: fake, canAccess: access, onFailure: { _ in }, didSave: { self.saves += 1 })
    }

    func testDayReadsOnlySelectedPlanAndLoggedSnapshotsAndEditsChildWithoutTime() async throws {
        let fake = FakeGraphQLService(replies: [
            day, .json(.object(["updateNutritionLogEntry": .object(["id": .string("entry-1")])])), day
        ])
        let log = model(fake)
        await log.load(date: date)
        XCTAssertEqual(log.state.value?.loggedTotals.kcal, 250)
        XCTAssertEqual(log.state.value?.selectedPlan?.name, "Training day")
        let child = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first?.nutritionLogEntries.first)
        var draft = WatchNutritionDraft(.entry(child))
        XCTAssertFalse(draft.editsTime)
        XCTAssertEqual(draft.totals.kcal, 150)
        draft.grams = "0"
        XCTAssertFalse(draft.canSave)
        draft.grams = "125,5"
        XCTAssertEqual(draft.totals.kcal, 125.5, accuracy: 0.001)
        let result = await log.perform(.save(draft), for: date)
        XCTAssertNil(result)
        XCTAssertEqual(saves, 1)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "UpdateNutritionLogEntry", "WatchNutritionDay"])
        XCTAssertEqual(requests[0].variables, ["date": .string(date)])
        XCTAssertFalse(requests[0].query.contains("foods("))
        XCTAssertFalse(requests[0].query.contains("nutritionPlans("))
        XCTAssertTrue(requests[0].query.contains("nutritionLogMealId: { _is_null: true }"))
        XCTAssertEqual(requests[1].variables?["set"], .object(["grams": .string("125.5"), "position": .number(0)]))
    }

    func testFirstFoodCreatesDayAndFailedReadBackDoesNotReplay() async throws {
        let fake = FakeGraphQLService(replies: [
            empty, .json(.object(["insertNutritionDay": .object(["id": .string("new-day")])])), empty,
            .json(.object(["insertNutritionLogEntry": .object(["id": .string("new-entry")])])), .missingData
        ])
        let log = model(fake)
        await log.load(date: date)
        let food = Food(id: "fruit", name: "Apple", isPublic: true, kcalPer100g: .integer(52),
                        fatPer100g: .integer(0), carbsPer100g: .integer(14), proteinPer100g: .integer(0),
                        fiberPer100g: .integer(2), sugarPer100g: .integer(10))
        var draft = WatchNutritionDraft(.food(food))
        draft.grams = "150"
        draft.time = "09:51"
        XCTAssertEqual(draft.totals.kcal, 78)
        let first = await log.perform(.save(draft), for: date)
        XCTAssertNil(first)
        XCTAssertTrue(log.state.errorMessage?.contains("Saved") == true)
        let second = await log.perform(.save(draft), for: date)
        XCTAssertNotNil(second)
        XCTAssertEqual(saves, 1)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "CreateNutritionDay", "WatchNutritionDay",
                                                      "LogFood", "WatchNutritionDay"])
        let object = try XCTUnwrap(requests[3].variables?["object"]?.objectValue)
        XCTAssertEqual(object["nutritionDayId"], .string("new-day"))
        XCTAssertEqual(object["slotTime"], .string("09:51"))
        XCTAssertEqual(object["grams"], .string("150"))
        XCTAssertNil(object["snapshotFoodName"])
    }

    func testMixedPlanLogsAllItemsAndRequiresConfirmationForSameTime() async throws {
        var row = try XCTUnwrap(nutritionDayFixture.objectValue)
        var entry = try XCTUnwrap(row["nutritionLogEntries"]?.arrayValue?.first?.objectValue)
        entry["slotTime"] = .string("08:00:00")
        row["nutritionLogEntries"] = .array([.object(entry)])
        let affected = JSONValue.object(["affected_rows": .integer(1)])
        let fake = FakeGraphQLService(replies: [
            .json(.object(["nutritionDays": .array([.object(row)])])),
            .json(.object(["insertNutritionLogMeals": affected, "insertNutritionLogEntries": affected])), day
        ])
        let log = model(fake)
        await log.load(date: date)
        let plan = try XCTUnwrap(log.state.value?.selectedPlan)
        let slot = try XCTUnwrap(NutritionPlanGrouping.groupPlanEntriesByTimeSlot(plan.sortedEntries).first)
        let first = await log.perform(.logSlot(slot, confirmedOverlap: false), for: date)
        XCTAssertNotNil(first)
        let confirmed = await log.perform(.logSlot(slot, confirmedOverlap: true), for: date)
        XCTAssertNil(confirmed)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "LogSelectedPlan", "WatchNutritionDay"])
        let variables = try XCTUnwrap(requests[1].variables)
        XCTAssertEqual(variables["mealObjects"]?.arrayValue?.count, 1)
        XCTAssertEqual(variables["entryObjects"]?.arrayValue?.first?.objectValue?["nutritionPlanFoodId"], .string("plan-food-1"))
    }

    func testDifferentDayAndChangedAccountCannotWriteOrReuseRows() async throws {
        let fake = FakeGraphQLService(replies: [day, empty])
        let log = model(fake) { self.allowed }
        await log.load(date: date)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        let wrongDate = await log.perform(.delete(.group(group)), for: "2026-06-26")
        XCTAssertNotNil(wrongDate)
        await log.load(date: "2026-06-26")
        XCTAssertNil(log.state.value?.day)
        let wrongGroup = await log.perform(.delete(.group(group)), for: log.date)
        XCTAssertNotNil(wrongGroup)
        allowed = false
        let blocked = await log.perform(.selectPlan(NutritionPlan(id: "plan", name: "Test")), for: log.date)
        XCTAssertNotNil(blocked)
        XCTAssertEqual(saves, 0)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "WatchNutritionDay"])
    }

    func testMealAndStandaloneEditsPreservePositionsAndSnapshots() async throws {
        let fake = FakeGraphQLService(replies: [
            day, .json(.object(["updateNutritionLogMeal": .object(["id": .string("log-meal-1")])])), day,
            .json(.object(["updateNutritionLogEntry": .object(["id": .string("entry-2")])])), day
        ])
        let log = model(fake)
        await log.load(date: date)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        var meal = WatchNutritionDraft(.group(group))
        XCTAssertEqual(meal.time, "08:30")
        meal.name = "Brunch"
        meal.time = "11:00"
        let mealResult = await log.perform(.save(meal), for: date)
        XCTAssertNil(mealResult)
        let entry = try XCTUnwrap(log.state.value?.day?.nutritionLogEntries.first)
        XCTAssertTrue(entry.isAdHoc)
        var food = WatchNutritionDraft(.entry(entry))
        food.time = "14:20"
        food.grams = "75"
        XCTAssertEqual(food.totals.kcal, 150)
        let entryResult = await log.perform(.save(food), for: date)
        XCTAssertNil(entryResult)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests[1].variables?["set"], .object([
            "name": .string("Brunch"), "position": .number(0), "slotTime": .string("11:00")
        ]))
        XCTAssertEqual(requests[3].variables?["set"], .object([
            "grams": .string("75"), "position": .number(1), "slotTime": .string("14:20")
        ]))
        XCTAssertEqual(saves, 2)
    }

    func testPickerLibrariesAreOnDemandAndHideArchivedPlans() async throws {
        let plan = try XCTUnwrap(nutritionDayFixture.objectValue?["nutritionPlan"])
        var archived = try XCTUnwrap(plan.objectValue)
        archived["id"] = .string("archived")
        archived["archived"] = .bool(true)
        let fake = FakeGraphQLService(replies: [
            empty, .json(.object(["nutritionPlans": .array([plan, .object(archived)])])),
            .json(.object(["meals": .array([])])), .json(.object(["foods": .array([])]))
        ])
        let log = model(fake)
        await log.load(date: date)
        let plans = try await log.plans()
        XCTAssertEqual(plans.map(\.id), ["plan-1"])
        _ = try await log.meals()
        _ = try await log.foods()
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "PlansIndex", "MealsIndex", "FoodsIndex"])
    }

    func testRecentLogsReadOnlyIdsAndResolveAgainstTheCurrentLibrary() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "nutritionLogEntries": .array(["b", "a", "b", "gone", "c", "d", "e", "f"].map {
                .object(["foodId": .string($0)])
            }),
            "nutritionLogMeals": .array([.object(["mealId": .string("empty")]), .object(["mealId": .string("bowl")])])
        ]))])
        let recent = try await model(fake).recentLogs()
        XCTAssertEqual(recent.foodIds, ["b", "a", "gone", "c", "d", "e", "f"])
        let library = ["a", "b", "c", "d", "e", "f"].map {
            // Public and private foods can share a name; both must keep their identity.
            Food(id: $0, name: "Banana", isPublic: $0 != "b", kcalPer100g: .integer(1), fatPer100g: .integer(0),
                 carbsPer100g: .integer(0), proteinPer100g: .integer(0), fiberPer100g: .integer(0),
                 sugarPer100g: .integer(0))
        }
        XCTAssertEqual(recent.foods(in: library).map(\.id), ["b", "a", "c", "d", "e"])
        let bowl = Meal(id: "bowl", name: "Bowl", mealIngredients: [
            MealIngredient(id: "i", foodId: "a", grams: .integer(100), position: 0, food: library[0])
        ])
        XCTAssertEqual(recent.meals(in: [Meal(id: "empty", name: "Empty"), bowl]).map(\.id), ["bowl"])
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchRecentLogs"])
        XCTAssertTrue(requests[0].query.contains("nutritionLogMealId: { _is_null: true }"))
        XCTAssertFalse(requests[0].query.contains("snapshot"))
    }

    func testMidnightRefreshDoesNotRetargetAnOpenEditor() async throws {
        let fake = FakeGraphQLService(replies: [day, empty])
        let first = try XCTUnwrap(DateOnly.parse(date))
        let next = try XCTUnwrap(DateOnly.parse("2026-06-28"))
        let log = model(fake)
        await log.load(now: first)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        let result = await log.perform(.delete(.group(group)), for: date, now: next)
        XCTAssertNotNil(result)
        XCTAssertEqual(log.date, "2026-06-28")
        XCTAssertNil(log.state.value?.day)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "WatchNutritionDay"])
        XCTAssertEqual(requests.last?.variables?["date"], .string("2026-06-28"))
    }

    func testNoSlotSuccessWhenAnIncludedBranchIsMissing() async throws {
        let fake = FakeGraphQLService(replies: [
            day, .json(.object(["insertNutritionLogMeals": .object(["affected_rows": .integer(1)])]))
        ])
        let log = model(fake)
        await log.load(date: date)
        let plan = try XCTUnwrap(log.state.value?.selectedPlan)
        let slot = try XCTUnwrap(NutritionPlanGrouping.groupPlanEntriesByTimeSlot(plan.sortedEntries).first)
        let result = await log.perform(.logSlot(slot, confirmedOverlap: false), for: date)
        XCTAssertNotNil(result)
        XCTAssertEqual(saves, 0)
        XCTAssertNotNil(log.state.errorMessage)
    }

    func testPendingDayCreationBlocksDoubleSubmitAndRechecksOwnerBeforeMutation() async {
        let fake = FakeGraphQLService(replies: [
            empty, .json(.object(["insertNutritionDay": .object(["id": .string("new-day")])]))
        ])
        let paused = PausedReply(fake: fake, pauseAt: 2)
        let log = model(paused) { self.allowed }
        await log.load(date: date)
        let change = WatchNutritionChange.selectPlan(NutritionPlan(id: "plan", name: "Training"))
        let pending = Task {
            // End the wait even if a regression rejects the change before the request.
            defer { paused.started.continuation.finish() }
            return await log.perform(change, for: log.date)
        }
        await paused.waitForRequest()
        XCTAssertTrue(log.busy)
        let duplicate = await log.perform(change, for: log.date)
        XCTAssertNotNil(duplicate)
        log.cancelDayRead()
        await log.load(date: "2026-06-26", now: AppClock.now().addingTimeInterval(60))
        XCTAssertEqual(log.date, date)
        allowed = false
        await paused.release()
        let result = await pending.value
        XCTAssertNotNil(result)
        XCTAssertEqual(saves, 0)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "CreateNutritionDay"])
    }

    func testMissingDeleteResponseDoesNotReportSuccess() async throws {
        let fake = FakeGraphQLService(replies: [day, .json(.object(["deleteNutritionLogMeal": .null]))])
        let log = model(fake)
        await log.load(date: date)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        let error = await log.perform(.delete(.group(group)), for: date)
        XCTAssertNotNil(error)
        XCTAssertEqual(saves, 0)
        XCTAssertNotNil(log.state.errorMessage)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.map(\.operationName), ["WatchNutritionDay", "DeleteNutritionLogMeal"])
    }
}

extension WatchNutritionTests {
    func testAccountValidationKeepsSameDayAndRejectsLatePayload() async {
        let fake = FakeGraphQLService(replies: [day, empty, empty])
        let paused = PausedReply(fake: fake, pauseAt: 2)
        let log = model(paused) { self.allowed }
        await log.load(date: date)
        allowed = false
        await log.load()
        XCTAssertEqual(log.state.value?.loggedTotals.kcal, 250)
        XCTAssertNil(log.state.errorMessage)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.count, 1)

        allowed = true
        let pending = Task {
            defer { paused.started.continuation.finish() }
            await log.load()
        }
        await paused.waitForRequest()
        allowed = false
        await paused.release()
        await pending.value
        XCTAssertEqual(log.state.value?.loggedTotals.kcal, 250)
        XCTAssertNil(log.state.errorMessage)
        XCTAssertFalse(log.busy)

        allowed = true
        await log.load()
        XCTAssertNil(log.state.value?.day)
        XCTAssertNil(log.state.errorMessage)
    }

    func testNewTriggerReplacesOnlyStaleReadAndLateReplyCannotChangeMutationDay() async throws {
        let fake = FakeGraphQLService(replies: [
            empty, day, .json(.object(["deleteNutritionLogMeal": .object(["id": .string("log-meal-1")])])), empty
        ])
        let paused = PausedReply(fake: fake, pauseAt: 1)
        let log = model(paused)
        let start = try XCTUnwrap(DateOnly.parse(date))
        let first = Task {
            defer { paused.started.continuation.finish() }
            await log.load(now: start)
        }
        await paused.waitForRequest()
        await log.load(now: start.addingTimeInterval(5))
        XCTAssertTrue(log.busy)
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.count, 1)
        await log.load(now: start.addingTimeInterval(31))
        XCTAssertEqual(log.state.value?.loggedTotals.kcal, 250)
        await paused.release()
        await first.value
        XCTAssertNil(log.state.errorMessage)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        let result = await log.perform(.delete(.group(group)), for: date, now: start.addingTimeInterval(32))
        XCTAssertNil(result)
        let operations = await fake.requestsSnapshot().map(\.operationName)
        XCTAssertEqual(operations, ["WatchNutritionDay", "WatchNutritionDay", "DeleteNutritionLogMeal", "WatchNutritionDay"])
    }

    func testCancelledReadRestoresUnconfirmedWriteWarning() async throws {
        let fake = FakeGraphQLService(replies: [day, .missingData, empty])
        let paused = PausedReply(fake: fake, pauseAt: 3)
        let log = model(paused)
        await log.load(date: date)
        let group = try XCTUnwrap(log.state.value?.day?.nutritionLogMeals.first)
        _ = await log.perform(.delete(.group(group)), for: date)
        let warning = try XCTUnwrap(log.state.errorMessage)
        let pending = Task {
            defer { paused.started.continuation.finish() }
            await log.load()
        }
        await paused.waitForRequest()
        log.cancelDayRead()
        XCTAssertFalse(log.busy)
        await paused.release()
        await pending.value
        XCTAssertEqual(log.state.errorMessage, warning)
    }
}

/// Deliberately ignores task cancellation until the test releases the reply.
private actor PausedReply: GraphQLServicing {
    let fake: FakeGraphQLService
    private let pauseAt: Int
    let started = AsyncStream<Void>.makeStream()
    private var continuation: CheckedContinuation<Void, Never>?

    init(fake: FakeGraphQLService, pauseAt: Int) {
        self.fake = fake
        self.pauseAt = pauseAt
    }

    func waitForRequest() async {
        for await _ in started.stream { break }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }

    func execute<T: Decodable & Sendable>(
        _ type: T.Type, query: String, variables: [String: JSONValue]?, operationName: String?
    ) async throws -> T {
        let reply = try await fake.execute(type, query: query, variables: variables, operationName: operationName)
        if await fake.requestsSnapshot().count == pauseAt {
            await withCheckedContinuation {
                continuation = $0
                started.continuation.yield()
            }
        }
        return reply
    }
}
