import Foundation
import Nhost
import XCTest
@testable import NeoGymKit

final class BodyMeasurementsRepositoryTests: XCTestCase {
    func testDecodesBodyMeasurementsFixtureAndSortQueryOperation() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "bodyMeasurements": .array([bodyMeasurementFixture])
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)

        let measurements = try await repository.listMeasurements()

        XCTAssertEqual(measurements.count, 1)
        XCTAssertEqual(measurements[0].measuredOn, "2026-06-25")
        XCTAssertEqual(measurements[0].weightKg, 80.75)
        XCTAssertEqual(measurements[0].bodyFatPct, 17.8)
        XCTAssertEqual(measurements[0].notes, "Morning check-in")
        let requests = await fake.requestsSnapshot()
        XCTAssertEqual(requests.first?.operationName, "BodyMeasurements")
        XCTAssertTrue(requests.first?.query.contains("order_by: { measuredOn: desc }") ?? false)
    }

    func testChartQueryIsDateBoundedAndUsesBodyCache() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "bodyMeasurements": .array([bodyMeasurementFixture])
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)
        let range = ChartHistoryRange(from: "2026-06-01", through: "2026-06-27")
        var emissions: [[BodyMeasurement]] = []

        for try await measurements in repository.measurementChartUpdates(range: range) {
            emissions.append(measurements)
        }

        XCTAssertEqual(emissions.last?.map(\.measuredOn), ["2026-06-25"])
        let cachedRequests = await fake.cachedRequestsSnapshot()
        let cached = try XCTUnwrap(cachedRequests.first)
        XCTAssertEqual(cached.namespace, "body-measurements")
        XCTAssertEqual(cached.tags, ["body-measurements"])
        XCTAssertEqual(cached.request.operationName, "BodyMeasurementChart")
        XCTAssertEqual(cached.request.variables, ["from": .string("2026-06-01"), "through": .string("2026-06-27")])
        XCTAssertTrue(cached.request.query.contains("measuredOn: { _gte: $from, _lte: $through }"))
        XCTAssertFalse(cached.request.query.contains("notes"))
    }

    func testDecodesBodyMeasurementDetailWithUpdatedAt() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "bodyMeasurement": bodyMeasurementFixtureWithUpdatedAt
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)

        let measurement = try await repository.measurement(id: "measurement-1")

        XCTAssertEqual(measurement?.id, "measurement-1")
        XCTAssertEqual(measurement?.updatedAt, "2026-06-25T14:30:00.000Z")
        let requests = await fake.requestsSnapshot()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.operationName, "BodyMeasurementById")
        XCTAssertEqual(request.variables?["id"], .string("measurement-1"))
    }

    func testInsertVariablesOmitOwnershipAndUseNullableOptionalValues() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "insertBodyMeasurement": .object(["id": .string("measurement-new")])
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)

        let id = try await repository.createMeasurement(BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80.5",
            bodyFatPct: "",
            notes: ""
        ))

        XCTAssertEqual(id, "measurement-new")
        let requests = await fake.requestsSnapshot()
        let object = try XCTUnwrap(requests.first?.variables?["obj"])
        XCTAssertFalse(object.recursivelyContainsKey("userId"))
        XCTAssertEqual(object["measuredOn"], .string("2026-06-26"))
        XCTAssertEqual(object["weightKg"], .string("80.5"))
        XCTAssertEqual(object["bodyFatPct"], .null)
        XCTAssertEqual(object["notes"], .null)
    }

    func testUpdateVariablesOmitOwnershipAndUseSetInput() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "updateBodyMeasurement": .object(["id": .string("measurement-1")])
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)

        try await repository.updateMeasurement(id: "measurement-1", values: BodyMeasurementFormValues(
            measuredOn: "2026-06-27",
            weightKg: "79.25",
            bodyFatPct: "16.9",
            notes: "trimmed"
        ))

        let requests = await fake.requestsSnapshot()
        let variables = try XCTUnwrap(requests.first?.variables)
        XCTAssertEqual(variables["id"], .string("measurement-1"))
        XCTAssertFalse(JSONValue.object(variables).recursivelyContainsKey("userId"))
        let set = try XCTUnwrap(variables["set"])
        XCTAssertEqual(set["measuredOn"], .string("2026-06-27"))
        XCTAssertEqual(set["weightKg"], .string("79.25"))
        XCTAssertEqual(set["bodyFatPct"], .string("16.9"))
        XCTAssertEqual(set["notes"], .string("trimmed"))
    }

    func testDeleteVariablesArePrimaryKeyOnly() async throws {
        let fake = FakeGraphQLService(replies: [.json(.object([
            "deleteBodyMeasurement": .object(["id": .string("measurement-1")])
        ]))])
        let repository = BodyMeasurementsRepository(graphQL: fake)

        try await repository.deleteMeasurement(id: "measurement-1")

        let requests = await fake.requestsSnapshot()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.operationName, "DeleteBodyMeasurement")
        XCTAssertEqual(request.variables, ["id": .string("measurement-1")])
    }
}

@MainActor
final class BodyMeasurementsChartViewModelTests: XCTestCase {
    func testPreviousDayCacheRendersOfflineAndUsesExactProtectedQueryShape() async throws {
        let today = ChartHistoryRange(from: "2026-06-01", through: "2026-06-27")
        let yesterday = ChartHistoryRange(from: "2026-05-31", through: "2026-06-26")
        let fake = FakeGraphQLService(
            replies: [.failure(GraphQLDomainError.transport("offline"))],
            cachedOnlyReplies: [.missingData, .json(.object([
                "bodyMeasurements": .array([bodyMeasurementFixture])
            ]))]
        )
        let viewModel = BodyMeasurementsChartViewModel(repository: BodyMeasurementsRepository(graphQL: fake))
        await viewModel.load(range: today, cacheCandidates: [today, yesterday])

        XCTAssertEqual(viewModel.trendData.points.map(\.measuredOn), ["2026-06-25"])
        XCTAssertEqual(viewModel.displayedThrough, "2026-06-26")
        XCTAssertNotNil(viewModel.state.errorMessage)
        let cacheReads = await fake.cachedOnlyRequestsSnapshot()
        XCTAssertEqual(cacheReads.count, 2)
        XCTAssertTrue(cacheReads.allSatisfy {
            $0.request.operationName == "BodyMeasurementChart" && $0.namespace == "body-measurements"
                && $0.tags == ["body-measurements"]
        })
        XCTAssertEqual(cacheReads.last?.request.variables, [
            "from": .string("2026-05-31"), "through": .string("2026-06-26")
        ])
        let network = await fake.requestsSnapshot()
        XCTAssertEqual(network.count, 1)
        XCTAssertEqual(network.first?.variables?["through"], .string("2026-06-27"))
    }

    func testChartRetainsPreviousRangeAfterFailure() async {
        let fake = FakeGraphQLService(replies: [
            .json(.object(["bodyMeasurements": .array([bodyMeasurementFixture])])),
            .failure(GraphQLDomainError.transport("offline"))
        ])
        let viewModel = BodyMeasurementsChartViewModel(repository: BodyMeasurementsRepository(graphQL: fake))
        await viewModel.load(range: ChartHistoryRange(from: "2026-06-01", through: "2026-06-27"))
        XCTAssertEqual(viewModel.trendData.points.map(\.measuredOn), ["2026-06-25"])

        await viewModel.load(range: ChartHistoryRange(from: "2026-01-01", through: "2026-06-27"))
        XCTAssertEqual(viewModel.trendData.points.map(\.measuredOn), ["2026-06-25"])
        XCTAssertNotNil(viewModel.state.errorMessage)
    }
}

@MainActor
final class BodyMeasurementFormModelTests: XCTestCase {
    func testValidationNormalizesDecimalSeparatorsAndTrimsNotes() {
        let model = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: " 80,55 ",
            bodyFatPct: "17,25",
            notes: "  morning  "
        ))

        let values = model.valuesForSubmit()

        XCTAssertEqual(values, BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80.55",
            bodyFatPct: "17.25",
            notes: "morning"
        ))
        XCTAssertNil(model.errorMessage)
    }

    func testValidationRequiresWeightOrBodyFat() {
        let model = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: " ",
            bodyFatPct: "",
            notes: "notes only"
        ))

        XCTAssertNil(model.valuesForSubmit())
        XCTAssertEqual(model.errorMessage, "Enter a weight, a body-fat %, or both.")
    }

    func testValidationMirrorsDatabaseNumericRanges() {
        let overweight = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "500",
            bodyFatPct: "",
            notes: ""
        ))
        let overfat = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80",
            bodyFatPct: "100",
            notes: ""
        ))

        XCTAssertNil(overweight.valuesForSubmit())
        XCTAssertEqual(overweight.errorMessage, "Weight must be greater than 0 and less than 500 kg.")
        XCTAssertNil(overfat.valuesForSubmit())
        XCTAssertEqual(overfat.errorMessage, "Body fat must be at least 0 % and less than 100 %.")
    }

    func testValidationRejectsMoreThanTwoDecimalPlaces() {
        let model = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80.123",
            bodyFatPct: "",
            notes: ""
        ))

        XCTAssertNil(model.valuesForSubmit())
        XCTAssertEqual(model.errorMessage, "Use up to 3 digits and 2 decimal places.")
    }

    func testValidationRejectsInvalidDateOnlyValue() {
        let model = BodyMeasurementFormModel(initialValues: BodyMeasurementFormValues(
            measuredOn: "not-a-date",
            weightKg: "80",
            bodyFatPct: "",
            notes: ""
        ))

        XCTAssertNil(model.valuesForSubmit())
        XCTAssertEqual(model.errorMessage, "Choose a valid measurement date.")
    }
}

final class HealthBodyMeasurementImportTests: XCTestCase {
    func testGrouperUsesLatestSamplePerMetricPerDayAndSortsNewestFirst() throws {
        let dayOneMorning = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-25T07:00:00Z"))
        let dayOneEvening = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-25T20:00:00Z"))
        let dayTwo = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-26T07:00:00Z"))

        let merged = HealthBodyMeasurementGrouper.merge(
            weights: [
                (measuredOn: "2026-06-25", endDate: dayOneMorning, value: 81.2),
                (measuredOn: "2026-06-25", endDate: dayOneEvening, value: 80.9)
            ],
            bodyFats: [
                (measuredOn: "2026-06-26", endDate: dayTwo, value: 17.8),
                (measuredOn: "2026-06-25", endDate: dayOneMorning, value: 18.1)
            ]
        )

        XCTAssertEqual(merged.map(\.measuredOn), ["2026-06-26", "2026-06-25"])
        XCTAssertNil(merged[0].weightKg)
        XCTAssertEqual(merged[0].bodyFatPct, 17.8)
        XCTAssertEqual(merged[1].weightKg, 80.9)
        XCTAssertEqual(merged[1].bodyFatPct, 18.1)
    }

    func testEmptyMetricDoesNotAdvanceItsFirstCursorAndOldPairsDecode() throws {
        let weight = Data("weight-cursor".utf8)
        let fat = Data("fat-cursor".utf8)
        XCTAssertEqual(BodyHealthAnchors.checkpointedAnchor(weight, previous: nil, hasEvents: true), weight)
        XCTAssertNil(BodyHealthAnchors.checkpointedAnchor(fat, previous: nil, hasEvents: false))
        XCTAssertEqual(BodyHealthAnchors.checkpointedAnchor(fat, previous: fat, hasEvents: false), fat)
        XCTAssertNil(BodyHealthAnchors.checkpointedAnchor(weight, previous: nil, hasEvents: false))
        XCTAssertEqual(BodyHealthAnchors.checkpointedAnchor(fat, previous: nil, hasEvents: true), fat)

        let oldPair = BodyHealthAnchors(weight: weight, bodyFat: fat, timeZone: "UTC")
        let decoded = try JSONDecoder().decode(BodyHealthAnchors.self, from: JSONEncoder().encode(oldPair))
        XCTAssertEqual(decoded.weight, weight)
        XCTAssertEqual(decoded.bodyFat, fat)
    }

    func testAnchoredMetricWithNoEventsKeepsPreviousCursor() {
        let previous = Data("previous-cursor".utf8)
        let next = Data("next-cursor".utf8)

        XCTAssertNotEqual(previous, next)
        XCTAssertEqual(BodyHealthAnchors.checkpointedAnchor(next, previous: previous, hasEvents: false), previous)
        XCTAssertEqual(BodyHealthAnchors.checkpointedAnchor(next, previous: previous, hasEvents: true), next)
        XCTAssertNil(BodyHealthAnchors.checkpointedAnchor(next, previous: nil, hasEvents: false))
    }

    func testImportedHealthMeasurementsFormatValuesAndDropOutOfRangeMetrics() {
        let values = HealthBodyMeasurement(
            measuredOn: "2026-06-26",
            weightKg: 80.506,
            bodyFatPct: 17.804
        ).formValues(notes: "Imported from Apple Health")

        XCTAssertEqual(values, BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80.51",
            bodyFatPct: "17.8",
            notes: "Imported from Apple Health"
        ))

        let partialValues = HealthBodyMeasurement(
            measuredOn: "2026-06-27",
            weightKg: 500,
            bodyFatPct: 18.0
        ).formValues()

        XCTAssertEqual(partialValues?.weightKg, "")
        XCTAssertEqual(partialValues?.bodyFatPct, "18")
    }
}

@MainActor
final class BodyMeasurementsHealthSyncViewModelTests: XCTestCase {
    func testLoadIgnoresCancellationAndPreservesPreviousMeasurements() async throws {
        let repository = FakeBodyMeasurementsRepository(measurements: [
            BodyMeasurement(id: "existing", measuredOn: "2026-06-25", weightKg: 81, bodyFatPct: nil)
        ])
        let viewModel = BodyMeasurementsListViewModel(repository: repository)

        await viewModel.load()
        await repository.setListError(GraphQLDomainError.transport(
            "The operation couldn't be completed. (Swift.CancellationError error 1.)"
        ))
        await viewModel.load()

        XCTAssertNil(viewModel.state.errorMessage)
        XCTAssertEqual(viewModel.measurements.map(\.id), ["existing"])
    }

    func testLoadSuppressesOverlappingHealthSyncs() async {
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        let importer = BlockingBodyMeasurementsHealthImporter()
        let viewModel = BodyMeasurementsListViewModel(repository: repository, healthImporter: importer)

        let firstLoad = Task { await viewModel.load(shouldSyncHealthMeasurements: true) }
        await importer.waitUntilFirstCallStarts()

        XCTAssertTrue(viewModel.isRefreshing)

        let overlappingLoad = Task { await viewModel.load(shouldSyncHealthMeasurements: true) }
        await overlappingLoad.value

        let callCount = await importer.callCountSnapshot()
        XCTAssertEqual(callCount, 1)
        XCTAssertTrue(viewModel.isRefreshing)

        await importer.releaseFirstCall()
        await firstLoad.value

        XCTAssertFalse(viewModel.isRefreshing)
    }

    func testHealthSyncSkipsExistingDatesAndImportsNewDatesOnLoad() async throws {
        let repository = FakeBodyMeasurementsRepository(measurements: [
            BodyMeasurement(id: "existing", measuredOn: "2026-06-25", weightKg: 81, bodyFatPct: nil)
        ])
        let importer = FakeBodyMeasurementsHealthImporter(measurements: [
            HealthBodyMeasurement(measuredOn: "2026-06-25", weightKg: 80.5, bodyFatPct: 18.2),
            HealthBodyMeasurement(measuredOn: "2026-06-26", weightKg: 80.2, bodyFatPct: 18.0)
        ])
        let viewModel = BodyMeasurementsListViewModel(repository: repository, healthImporter: importer)

        await viewModel.load(shouldSyncHealthMeasurements: true)

        let createdValues = await repository.createdValuesSnapshot()
        XCTAssertEqual(createdValues, [BodyMeasurementFormValues(
            measuredOn: "2026-06-26",
            weightKg: "80.2",
            bodyFatPct: "18",
            notes: "Imported from Apple Health"
        )])
        XCTAssertEqual(viewModel.measurements.map { $0.measuredOn }, ["2026-06-25", "2026-06-26"])
        XCTAssertEqual(viewModel.healthSyncState.value, BodyMeasurementsHealthSyncSummary(
            importedCount: 1,
            skippedExistingCount: 1
        ))
    }

    func testIncrementalBodyImportCommitsCursorAndSkipsUnchangedBackendRead() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let anchors = BodyHealthAnchors(
            weight: Data("weight-cursor".utf8), bodyFat: Data("fat-cursor".utf8),
            timeZone: Calendar.current.timeZone.identifier
        )
        let importer = FakeIncrementalBodyHealthImporter(batches: [
            BodyHealthChangeBatch(
                measurements: [HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80)],
                nextAnchors: anchors, hasEvents: true
            ),
            BodyHealthChangeBatch(measurements: [], nextAnchors: anchors, hasEvents: false)
        ])
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        let model = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: importer, userId: "user-one", defaults: defaults
        )

        let firstChanged = await model.syncHealthMeasurementsOnly()
        let secondChanged = await model.syncHealthMeasurementsOnly()
        XCTAssertTrue(firstChanged)
        XCTAssertFalse(secondChanged)
        let cursors = await importer.receivedAnchors()
        XCTAssertNil(cursors[0])
        XCTAssertEqual(cursors[1]?.weight, anchors.weight)
        XCTAssertEqual(cursors[1]?.bodyFat, anchors.bodyFat)
        let listCalls = await repository.listCallCountSnapshot()
        let created = await repository.createdValuesSnapshot()
        XCTAssertEqual(listCalls, 1)
        XCTAssertEqual(created.count, 1)
    }
}

extension BodyMeasurementsHealthSyncViewModelTests {
    func testDeletedLatestSampleCorrectsImportedRowAndCommitsCursor() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let today = try XCTUnwrap(DateOnly.parse("2026-07-09", calendar: calendar))
        let previous = BodyHealthAnchors(
            weight: Data("previous-weight".utf8), bodyFat: Data("previous-fat".utf8),
            timeZone: calendar.timeZone.identifier
        )
        let next = BodyHealthAnchors(
            weight: Data("next-weight".utf8), bodyFat: previous.bodyFat,
            timeZone: calendar.timeZone.identifier
        )
        let key = "body-health.anchor.v2.user-one"
        defaults.set(try JSONEncoder().encode(previous), forKey: key)
        let importer = FakeIncrementalBodyHealthImporter(batches: [BodyHealthChangeBatch(
            measurements: [HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80, bodyFatPct: 18)],
            nextAnchors: next, hasEvents: true
        )])
        let repository = FakeBodyMeasurementsRepository(measurements: [BodyMeasurement(
            id: "today", measuredOn: "2026-07-09", weightKg: 81, bodyFatPct: 18,
            notes: "Imported from Apple Health"
        )])
        let model = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: importer, calendar: calendar,
            now: { today }, userId: "user-one", defaults: defaults
        )

        let didWrite = await model.syncHealthMeasurementsOnly()
        let received = await importer.receivedAnchors()
        let recentDays = await importer.receivedRecentDays()
        let updated = await repository.updatedValuesSnapshot()
        XCTAssertTrue(didWrite)
        let passedAnchor = try XCTUnwrap(received.first ?? nil)
        XCTAssertEqual(passedAnchor.weight, previous.weight)
        XCTAssertEqual(recentDays, [7])
        XCTAssertEqual(updated["today"], BodyMeasurementFormValues(
            measuredOn: "2026-07-09", weightKg: "80", bodyFatPct: "18",
            notes: "Imported from Apple Health"
        ))
        let saved = try JSONDecoder().decode(BodyHealthAnchors.self, from: XCTUnwrap(defaults.data(forKey: key)))
        XCTAssertEqual(saved.weight, next.weight)
        XCTAssertEqual(model.healthSyncState.value?.updatedCount, 1)
    }

    func testOneEmptyMetricRetainsNilCursorUntilItsSamplesArrive() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let weight = Data("weight-cursor".utf8)
        let fat = Data("fat-cursor".utf8)
        let timeZone = Calendar.current.timeZone.identifier
        let partial = BodyHealthAnchors(weight: weight, bodyFat: nil, timeZone: timeZone)
        let complete = BodyHealthAnchors(weight: weight, bodyFat: fat, timeZone: timeZone)
        let importer = FakeIncrementalBodyHealthImporter(batches: [
            BodyHealthChangeBatch(
                measurements: [HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80)],
                nextAnchors: partial, hasEvents: true
            ),
            BodyHealthChangeBatch(
                measurements: [
                    HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80, bodyFatPct: 18),
                    HealthBodyMeasurement(measuredOn: "2026-07-08", bodyFatPct: 19)
                ], nextAnchors: complete, hasEvents: true
            )
        ])
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        var calendar = Calendar.current
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: timeZone))
        let today = try XCTUnwrap(DateOnly.parse("2026-07-09", calendar: calendar))
        let model = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: importer, calendar: calendar,
            now: { today }, userId: "user-one", defaults: defaults
        )

        let firstChanged = await model.syncHealthMeasurementsOnly()
        XCTAssertTrue(firstChanged)
        let key = "body-health.anchor.v2.user-one"
        let savedPartial = try JSONDecoder().decode(
            BodyHealthAnchors.self, from: XCTUnwrap(defaults.data(forKey: key))
        )
        XCTAssertEqual(savedPartial.weight, weight)
        XCTAssertNil(savedPartial.bodyFat)

        let secondChanged = await model.syncHealthMeasurementsOnly()
        XCTAssertTrue(secondChanged)
        let cursors = await importer.receivedAnchors()
        XCTAssertNil(cursors[0])
        XCTAssertEqual(cursors[1]?.weight, weight)
        XCTAssertNil(cursors[1]?.bodyFat)
        let savedComplete = try JSONDecoder().decode(
            BodyHealthAnchors.self, from: XCTUnwrap(defaults.data(forKey: key))
        )
        XCTAssertEqual(savedComplete.bodyFat, fat)
        let created = await repository.createdValuesSnapshot()
        let updated = await repository.updatedValuesSnapshot()
        XCTAssertEqual(created.map(\.measuredOn), ["2026-07-09", "2026-07-08"])
        XCTAssertEqual(created[1].bodyFatPct, "19")
        XCTAssertEqual(updated["created-1"]?.bodyFatPct, "18")
    }

    func testLegacyPairIsIgnoredSoPreviouslyUnreadableMetricCanRetry() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = BodyHealthAnchors(
            weight: Data("weight-cursor".utf8), bodyFat: Data("fat-cursor".utf8),
            timeZone: Calendar.current.timeZone.identifier
        )
        defaults.set(try JSONEncoder().encode(old), forKey: "body-health.anchor.v1.user-one")
        let importer = FakeIncrementalBodyHealthImporter(batches: [
            BodyHealthChangeBatch(measurements: [], nextAnchors: old, hasEvents: false)
        ])
        let model = BodyMeasurementsListViewModel(
            repository: FakeBodyMeasurementsRepository(measurements: []),
            healthImporter: importer, userId: "user-one", defaults: defaults
        )

        await model.syncHealthMeasurementsOnly()
        let cursors = await importer.receivedAnchors()
        XCTAssertNil(cursors[0])
        XCTAssertNil(defaults.data(forKey: "body-health.anchor.v2.user-one"))
    }

    func testEmptyInitialReadDoesNotCheckpointAndAnotherUserStartsAtBaseline() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let anchors = BodyHealthAnchors(
            weight: Data("weight-cursor".utf8), bodyFat: Data("fat-cursor".utf8),
            timeZone: Calendar.current.timeZone.identifier
        )
        let empty = BodyHealthChangeBatch(measurements: [], nextAnchors: anchors, hasEvents: false)
        let firstImporter = FakeIncrementalBodyHealthImporter(batches: [empty, empty])
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        let firstUser = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: firstImporter, userId: "user-one", defaults: defaults
        )
        await firstUser.syncHealthMeasurementsOnly()
        await firstUser.syncHealthMeasurementsOnly()
        let firstCursors = await firstImporter.receivedAnchors()
        XCTAssertNil(firstCursors[0])
        XCTAssertNil(firstCursors[1])

        let secondImporter = FakeIncrementalBodyHealthImporter(batches: [empty])
        let secondUser = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: secondImporter, userId: "user-two", defaults: defaults
        )
        await secondUser.syncHealthMeasurementsOnly()
        let secondCursors = await secondImporter.receivedAnchors()
        XCTAssertNil(secondCursors[0])
        let listCalls = await repository.listCallCountSnapshot()
        XCTAssertEqual(listCalls, 0)
    }

    func testBodyHealthCursorIsScopedToUserAndLocalTimezone() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let anchors = BodyHealthAnchors(
            weight: Data("weight-cursor".utf8), bodyFat: Data("fat-cursor".utf8),
            timeZone: Calendar.current.timeZone.identifier
        )
        let initial = BodyHealthChangeBatch(
            measurements: [HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80)],
            nextAnchors: anchors, hasEvents: true
        )
        let empty = BodyHealthChangeBatch(measurements: [], nextAnchors: anchors, hasEvents: false)
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        let first = BodyMeasurementsListViewModel(
            repository: repository,
            healthImporter: FakeIncrementalBodyHealthImporter(batches: [initial]),
            userId: "user-one", defaults: defaults
        )
        await first.syncHealthMeasurementsOnly()

        let secondImporter = FakeIncrementalBodyHealthImporter(batches: [empty])
        let second = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: secondImporter, userId: "user-two", defaults: defaults
        )
        await second.syncHealthMeasurementsOnly()
        let secondCursors = await secondImporter.receivedAnchors()
        XCTAssertNil(secondCursors[0])

        var differentCalendar = Calendar.current
        differentCalendar.timeZone = try XCTUnwrap(TimeZone(
            identifier: anchors.timeZone == "Pacific/Honolulu" ? "Europe/London" : "Pacific/Honolulu"
        ))
        let timezoneImporter = FakeIncrementalBodyHealthImporter(batches: [empty])
        let differentTimezone = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: timezoneImporter,
            calendar: differentCalendar, userId: "user-one", defaults: defaults
        )
        await differentTimezone.syncHealthMeasurementsOnly()
        let timezoneCursors = await timezoneImporter.receivedAnchors()
        XCTAssertNil(timezoneCursors[0])
    }

    func testFailedBodyReconciliationRetriesUncommittedCursor() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let anchors = BodyHealthAnchors(
            weight: Data("weight-cursor".utf8), bodyFat: Data("fat-cursor".utf8),
            timeZone: Calendar.current.timeZone.identifier
        )
        let batch = BodyHealthChangeBatch(
            measurements: [HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80)],
            nextAnchors: anchors, hasEvents: true
        )
        let importer = FakeIncrementalBodyHealthImporter(batches: [batch, batch])
        let repository = FakeBodyMeasurementsRepository(measurements: [])
        let model = BodyMeasurementsListViewModel(
            repository: repository, healthImporter: importer, userId: "user-one", defaults: defaults
        )
        await repository.setListError(GraphQLDomainError.transport("offline"))
        let failedChanged = await model.syncHealthMeasurementsOnly()
        XCTAssertFalse(failedChanged)
        await repository.setListError(nil)
        let retriedChanged = await model.syncHealthMeasurementsOnly()
        XCTAssertTrue(retriedChanged)
        let cursors = await importer.receivedAnchors()
        XCTAssertNil(cursors[0])
        XCTAssertNil(cursors[1])
        let created = await repository.createdValuesSnapshot()
        XCTAssertEqual(created.count, 1)
    }

    func testHealthSyncRefreshesRecentImportedHealthRows() async throws {
        let repository = FakeBodyMeasurementsRepository(measurements: [
            BodyMeasurement(
                id: "today",
                measuredOn: "2026-07-09",
                weightKg: 81,
                bodyFatPct: 18,
                notes: "Imported from Apple Health"
            ),
            BodyMeasurement(
                id: "manual",
                measuredOn: "2026-07-08",
                weightKg: 80,
                bodyFatPct: 17.5,
                notes: "Manual correction"
            ),
            BodyMeasurement(
                id: "old-import",
                measuredOn: "2026-06-30",
                weightKg: 82,
                bodyFatPct: 19,
                notes: "Imported from Apple Health"
            )
        ])
        let importer = FakeBodyMeasurementsHealthImporter(measurements: [
            HealthBodyMeasurement(measuredOn: "2026-07-09", weightKg: 80.5, bodyFatPct: 17.8),
            HealthBodyMeasurement(measuredOn: "2026-07-08", weightKg: 79.5, bodyFatPct: 17.2),
            HealthBodyMeasurement(measuredOn: "2026-06-30", weightKg: 81.5, bodyFatPct: 18.7),
            HealthBodyMeasurement(measuredOn: "2026-07-07", weightKg: 80.2, bodyFatPct: nil)
        ])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(DateOnly.parse("2026-07-09", calendar: calendar))
        let viewModel = BodyMeasurementsListViewModel(
            repository: repository,
            healthImporter: importer,
            calendar: calendar,
            now: { now }
        )

        await viewModel.load(shouldSyncHealthMeasurements: true)

        let updatedValues = await repository.updatedValuesSnapshot()
        XCTAssertEqual(updatedValues, ["today": BodyMeasurementFormValues(
            measuredOn: "2026-07-09",
            weightKg: "80.5",
            bodyFatPct: "17.8",
            notes: "Imported from Apple Health"
        )])
        let createdValues = await repository.createdValuesSnapshot()
        XCTAssertEqual(createdValues, [BodyMeasurementFormValues(
            measuredOn: "2026-07-07",
            weightKg: "80.2",
            bodyFatPct: "",
            notes: "Imported from Apple Health"
        )])
        XCTAssertEqual(viewModel.healthSyncState.value, BodyMeasurementsHealthSyncSummary(
            importedCount: 1,
            updatedCount: 1,
            skippedExistingCount: 2
        ))
    }
}

final class BodyMeasurementTrendBuilderTests: XCTestCase {
    func testTrendDataSortsAscendingAndDropsInvalidDatesWithoutTimezoneShift() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: -8 * 3600))
        let measurements = [
            BodyMeasurement(id: "later", measuredOn: "2026-06-20", weightKg: 80, bodyFatPct: nil),
            BodyMeasurement(id: "invalid", measuredOn: "bad", weightKg: 79, bodyFatPct: 18),
            BodyMeasurement(id: "earlier", measuredOn: "2026-06-01", weightKg: 81, bodyFatPct: 18.5),
            BodyMeasurement(id: "middle", measuredOn: "2026-06-10", weightKg: nil, bodyFatPct: 18.1)
        ]

        let trend = BodyMeasurementTrendBuilder.make(from: measurements, calendar: calendar)

        XCTAssertEqual(trend.points.map(\.id), ["earlier", "middle", "later"])
        XCTAssertEqual(trend.weightCount, 2)
        XCTAssertEqual(trend.bodyFatCount, 2)
        XCTAssertTrue(trend.shouldShowChart)
        XCTAssertEqual(calendar.component(.day, from: trend.points[0].date), 1)
    }

    func testTrendNeedsAtLeastTwoPointsForOneMetric() {
        let trend = BodyMeasurementTrendBuilder.make(from: [
            BodyMeasurement(id: "one", measuredOn: "2026-06-01", weightKg: 81, bodyFatPct: nil),
            BodyMeasurement(id: "two", measuredOn: "2026-06-10", weightKg: nil, bodyFatPct: nil)
        ])

        XCTAssertEqual(trend.weightCount, 1)
        XCTAssertFalse(trend.shouldShowChart)
    }

    func testRollingAverageValuesUseSevenDayWindowPerMetric() throws {
        let trend = BodyMeasurementTrendBuilder.make(from: [
            BodyMeasurement(id: "old", measuredOn: "2026-06-01", weightKg: 90, bodyFatPct: 25),
            BodyMeasurement(id: "start", measuredOn: "2026-06-04", weightKg: 84, bodyFatPct: nil),
            BodyMeasurement(id: "middle", measuredOn: "2026-06-08", weightKg: 82, bodyFatPct: 20),
            BodyMeasurement(id: "today", measuredOn: "2026-06-10", weightKg: 80, bodyFatPct: 18)
        ])

        let averages = trend.rollingAverageValues(days: 7)

        XCTAssertEqual(averages.map(\.measuredOn), ["2026-06-01", "2026-06-04", "2026-06-08", "2026-06-10"])
        let lastAverage = try XCTUnwrap(averages.last)
        XCTAssertEqual(try XCTUnwrap(lastAverage.averageWeightKg), 82, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(lastAverage.averageBodyFatPct), 19, accuracy: 0.001)
    }

    func testTrendTimescaleFiltersInclusiveLocalDayWindow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-06-27T12:00:00Z"))
        let trend = BodyMeasurementTrendBuilder.make(
            from: [
                BodyMeasurement(id: "old", measuredOn: "2026-06-20", weightKg: 82),
                BodyMeasurement(id: "start", measuredOn: "2026-06-21", weightKg: 81),
                BodyMeasurement(id: "today", measuredOn: "2026-06-27", weightKg: 80)
            ],
            calendar: calendar
        )

        let filtered = trend.filtered(by: .last7Days, calendar: calendar, now: now)

        XCTAssertEqual(filtered.points.map { $0.id }, ["start", "today"])
    }

    func testTrendCustomRangeFiltersAndAcceptsReversedDates() {
        let trend = BodyMeasurementTrendBuilder.make(from: [
            BodyMeasurement(id: "before", measuredOn: "2026-06-20", weightKg: 82),
            BodyMeasurement(id: "inside", measuredOn: "2026-06-25", weightKg: 81),
            BodyMeasurement(id: "after", measuredOn: "2026-06-27", weightKg: 80)
        ])

        let filtered = trend.filtered(
            by: .custom,
            customStartISO: "2026-06-26",
            customEndISO: "2026-06-24"
        )

        XCTAssertEqual(filtered.points.map { $0.id }, ["inside"])
    }
}

final class BodyMeasurementsErrorMapperTests: XCTestCase {
    func testMapsMeasuredOnUniquenessConstraintToFriendlyCopy() {
        let error = GraphQLDomainError.graphQLErrors([
            GraphQLErrorDetail(
                message: "Uniqueness violation",
                code: "constraint-violation",
                constraintName: "body_measurements_user_date_key"
            )
        ])

        XCTAssertEqual(
            BodyMeasurementsErrorMapper.message(for: error),
            "You already have a measurement for this date. Edit that entry or choose another date."
        )
    }
}

private actor FakeBodyMeasurementsRepository: BodyMeasurementsRepositoryProtocol {
    private var measurements: [BodyMeasurement]
    private var createdValues: [BodyMeasurementFormValues] = []
    private var updatedValues: [String: BodyMeasurementFormValues] = [:]
    private var listError: Error?
    private var listCallCount = 0

    init(measurements: [BodyMeasurement]) {
        self.measurements = measurements
    }

    func listMeasurements() async throws -> [BodyMeasurement] {
        listCallCount += 1
        if let listError { throw listError }
        return measurements
    }

    func listCallCountSnapshot() -> Int { listCallCount }

    func setListError(_ error: Error?) {
        listError = error
    }

    func measurement(id: String) async throws -> BodyMeasurement? {
        measurements.first { $0.id == id }
    }

    func editMeasurement(id: String) async throws -> BodyMeasurement? {
        measurements.first { $0.id == id }
    }

    func createMeasurement(_ values: BodyMeasurementFormValues) async throws -> String {
        let id = "created-\(createdValues.count + 1)"
        createdValues.append(values)
        measurements.append(BodyMeasurement(
            id: id,
            measuredOn: values.measuredOn,
            weightKg: Double(values.weightKg),
            bodyFatPct: Double(values.bodyFatPct),
            notes: values.notes.isEmpty ? nil : values.notes
        ))
        return id
    }

    func updateMeasurement(id: String, values: BodyMeasurementFormValues) async throws {
        guard let index = measurements.firstIndex(where: { $0.id == id }) else { return }
        updatedValues[id] = values
        measurements[index] = BodyMeasurement(
            id: id,
            measuredOn: values.measuredOn,
            weightKg: Double(values.weightKg),
            bodyFatPct: Double(values.bodyFatPct),
            notes: values.notes.isEmpty ? nil : values.notes
        )
    }

    func deleteMeasurement(id: String) async throws {
        measurements.removeAll { $0.id == id }
    }

    func createdValuesSnapshot() -> [BodyMeasurementFormValues] {
        createdValues
    }

    func updatedValuesSnapshot() -> [String: BodyMeasurementFormValues] {
        updatedValues
    }
}

private actor BlockingBodyMeasurementsHealthImporter: BodyMeasurementsHealthImporting {
    private var callCount = 0
    private var firstCallStarted = false
    private var firstCallStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var firstCallRelease: CheckedContinuation<Void, Never>?

    func dailyMeasurements() async throws -> [HealthBodyMeasurement] {
        callCount += 1
        guard callCount == 1 else { return [] }

        firstCallStarted = true
        let waiters = firstCallStartWaiters
        firstCallStartWaiters.removeAll()
        waiters.forEach { $0.resume() }
        await withCheckedContinuation { firstCallRelease = $0 }
        return []
    }

    func waitUntilFirstCallStarts() async {
        guard !firstCallStarted else { return }
        await withCheckedContinuation { firstCallStartWaiters.append($0) }
    }

    func releaseFirstCall() {
        firstCallRelease?.resume()
        firstCallRelease = nil
    }

    func callCountSnapshot() -> Int {
        callCount
    }
}

private actor FakeIncrementalBodyHealthImporter: BodyMeasurementsHealthImporting {
    private var batches: [BodyHealthChangeBatch]
    private var received: [BodyHealthAnchors?] = []
    private var recentDays: [Int] = []

    init(batches: [BodyHealthChangeBatch]) { self.batches = batches }

    func dailyMeasurements() async throws -> [HealthBodyMeasurement] { [] }

    func changes(since anchors: BodyHealthAnchors?, recheckRecentDays: Int, now: Date) async throws
        -> BodyHealthChangeBatch {
        received.append(anchors)
        recentDays.append(recheckRecentDays)
        return batches.removeFirst()
    }

    func receivedAnchors() -> [BodyHealthAnchors?] { received }
    func receivedRecentDays() -> [Int] { recentDays }
}

private struct FakeBodyMeasurementsHealthImporter: BodyMeasurementsHealthImporting {
    let measurements: [HealthBodyMeasurement]

    func dailyMeasurements() async throws -> [HealthBodyMeasurement] {
        measurements
    }
}

private let bodyMeasurementFixture: JSONValue = .object([
    "id": .string("measurement-1"),
    "measuredOn": .string("2026-06-25"),
    "weightKg": .string("80.75"),
    "bodyFatPct": .number(17.8),
    "notes": .string("Morning check-in")
])

private let bodyMeasurementFixtureWithUpdatedAt: JSONValue = .object([
    "id": .string("measurement-1"),
    "measuredOn": .string("2026-06-25"),
    "weightKg": .string("80.75"),
    "bodyFatPct": .string("17.8"),
    "notes": .string("Morning check-in"),
    "updatedAt": .string("2026-06-25T14:30:00.000Z")
])

private extension JSONValue {
    subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }

    func recursivelyContainsKey(_ key: String) -> Bool {
        switch self {
        case let .object(object):
            object.keys.contains(key) || object.values.contains { $0.recursivelyContainsKey(key) }
        case let .array(values):
            values.contains { $0.recursivelyContainsKey(key) }
        case .null, .bool, .integer, .number, .string:
            false
        }
    }
}
