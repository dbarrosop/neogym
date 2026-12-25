import Foundation

public struct NutritionCalorieHistoryEntry: Decodable, Sendable, Equatable {
    public let grams: JSONValue
    public let snapshotKcalPer100g: JSONValue

    public init(grams: JSONValue, snapshotKcalPer100g: JSONValue) {
        self.grams = grams
        self.snapshotKcalPer100g = snapshotKcalPer100g
    }

    public var calories: Double {
        NutritionMath.normalizeNumeric(grams) * NutritionMath.normalizeNumeric(snapshotKcalPer100g) / 100
    }
}

public struct NutritionCalorieHistoryMeal: Decodable, Sendable, Equatable {
    public let nutritionLogEntries: [NutritionCalorieHistoryEntry]

    public init(nutritionLogEntries: [NutritionCalorieHistoryEntry]) {
        self.nutritionLogEntries = nutritionLogEntries
    }
}

public struct NutritionCalorieHistoryDay: Decodable, Sendable, Equatable {
    public let logDate: String
    public let nutritionLogEntries: [NutritionCalorieHistoryEntry]
    public let nutritionLogMeals: [NutritionCalorieHistoryMeal]

    public init(
        logDate: String,
        nutritionLogEntries: [NutritionCalorieHistoryEntry] = [],
        nutritionLogMeals: [NutritionCalorieHistoryMeal] = []
    ) {
        self.logDate = logDate
        self.nutritionLogEntries = nutritionLogEntries
        self.nutritionLogMeals = nutritionLogMeals
    }

    public var calories: Double {
        nutritionLogEntries.reduce(0) { $0 + $1.calories }
            + nutritionLogMeals.flatMap(\.nutritionLogEntries).reduce(0) { $0 + $1.calories }
    }
}

public struct DatedCalorieIntake: Sendable, Equatable {
    public let date: String
    public let calories: Double
}

public struct CalorieHistoryChartPoint: Sendable, Equatable {
    public let logDate: String
    public let date: Date
    public let value: Double
}

private struct CalorieHistoryDatedDay {
    let logDate: String
    let date: Date
    let calories: Double
    let net: Double?
}

public struct NutritionCalorieHistory: Sendable, Equatable {
    public let days: [NutritionCalorieHistoryDay]
    public let dailyEnergyEntries: [DailyEnergy]
    public let consumedChartPoints: [CalorieHistoryChartPoint]
    public let dailyNetChartPoints: [CalorieHistoryChartPoint]
    public let rollingNetChartPoints: [CalorieHistoryChartPoint]

    public init(days: [NutritionCalorieHistoryDay], dailyEnergyEntries: [DailyEnergy], calendar: Calendar = .current) {
        self.days = days
        self.dailyEnergyEntries = dailyEnergyEntries

        // Prepare the requested chart range once per cached/fresh emission, not on every SwiftUI render.
        let energyByDate = Dictionary(uniqueKeysWithValues: dailyEnergyEntries.map { ($0.energyOn, $0) })
        let datedDays = days.compactMap { day -> CalorieHistoryDatedDay? in
            guard let date = IntakeGrouping.localDateToDate(day.logDate, calendar: calendar) else { return nil }
            let calories = day.calories
            let net = DailyCalorieBalance(caloriesIn: calories, dailyEnergy: energyByDate[day.logDate]).net
            return CalorieHistoryDatedDay(logDate: day.logDate, date: date, calories: calories, net: net)
        }.sorted { $0.logDate < $1.logDate }

        consumedChartPoints = datedDays.map {
            CalorieHistoryChartPoint(logDate: $0.logDate, date: $0.date, value: $0.calories)
        }
        dailyNetChartPoints = datedDays.compactMap { day in
            day.net.map { CalorieHistoryChartPoint(logDate: day.logDate, date: day.date, value: $0) }
        }

        var window: [(logDate: String, net: Double)] = []
        var rolling: [CalorieHistoryChartPoint] = []
        for day in datedDays {
            // Compare calendar-day labels: a midnight DST jump can make the parsed date 01:00.
            let firstDate = calendar.date(byAdding: .day, value: -6, to: day.date) ?? day.date
            let firstLogDate = IntakeGrouping.formatLocalDate(firstDate, calendar: calendar)
            window.removeAll { $0.logDate < firstLogDate }
            if let net = day.net { window.append((day.logDate, net)) }
            guard !window.isEmpty else { continue }
            let average = window.reversed().reduce(0) { $0 + $1.net } / Double(window.count)
            rolling.append(CalorieHistoryChartPoint(logDate: day.logDate, date: day.date, value: average))
        }
        rollingNetChartPoints = rolling
    }

    public var consumedValues: [DatedCalorieIntake] {
        days.map { DatedCalorieIntake(date: $0.logDate, calories: $0.calories) }
            .sorted { $0.date < $1.date }
    }

    public var dailyNetValues: [DatedCalorieNet] {
        let energyByDate = Dictionary(uniqueKeysWithValues: dailyEnergyEntries.map { ($0.energyOn, $0) })
        return days.compactMap { day in
            guard let energy = energyByDate[day.logDate] else { return nil }
            return DailyCalorieBalance(caloriesIn: day.calories, dailyEnergy: energy).net.map {
                DatedCalorieNet(date: day.logDate, net: $0)
            }
        }.sorted { $0.date < $1.date }
    }

    public func rollingNetAverageValues(days count: Int = 7, calendar: Calendar = .current) -> [DatedCalorieNet] {
        let netByDate = Dictionary(uniqueKeysWithValues: dailyNetValues.map { ($0.date, $0.net) })
        return days.compactMap { day in
            let dates = (0..<max(count, 1)).map { offset in
                IntakeGrouping.addLocalDateDays(day.logDate, days: -offset, calendar: calendar)
            }
            let nets = dates.compactMap { netByDate[$0] }
            guard !nets.isEmpty else { return nil }
            return DatedCalorieNet(date: day.logDate, net: nets.reduce(0, +) / Double(nets.count))
        }.sorted { $0.date < $1.date }
    }
}

public protocol NutritionFoodMealRepositoryProtocol: Sendable {
    func listFoods() async throws -> [Food]
    func foodListUpdates() -> AsyncThrowingStream<[Food], Error>
    func foodUpdates(id: String) -> AsyncThrowingStream<Food?, Error>
    func food(id: String) async throws -> Food?
    func editFood(id: String) async throws -> Food?
    func createFood(_ values: FoodFormValues) async throws -> String
    func updateFood(id: String, values: FoodFormValues) async throws
    func deleteFood(id: String) async throws

    func listMeals() async throws -> [Meal]
    func mealListUpdates() -> AsyncThrowingStream<[Meal], Error>
    func mealUpdates(id: String) -> AsyncThrowingStream<Meal?, Error>
    func meal(id: String) async throws -> Meal?
    func editMeal(id: String) async throws -> MealEditPayload
    func foodsForMealForm() async throws -> [Food]
    func createMeal(_ values: MealFormValues) async throws -> String
    func saveMeal(id: String, initialValues: MealFormValues, values: MealFormValues) async throws
    func deleteMeal(id: String) async throws

    func listPlans() async throws -> [NutritionPlan]
    func nutritionPlanListUpdates() -> AsyncThrowingStream<[NutritionPlan], Error>
    func nutritionPlanUpdates(id: String) -> AsyncThrowingStream<NutritionPlan?, Error>
    func plan(id: String) async throws -> NutritionPlan?
    func editPlan(id: String) async throws -> NutritionPlanEditPayload
    func mealsForPlanForm() async throws -> [Meal]
    func createPlan(_ values: NutritionPlanFormValues) async throws -> String
    func savePlan(id: String, initialValues: NutritionPlanFormValues, values: NutritionPlanFormValues) async throws
    func deletePlan(id: String) async throws
    func setPlanArchived(id: String, archived: Bool) async throws

    func listNutritionDays() async throws -> [NutritionDay]
    func nutritionOverview() async throws -> NutritionOverviewPayload
    func nutritionOverviewEmissions() -> AsyncThrowingStream<GraphQLQueryEmission<NutritionOverviewPayload>, Error>
    func nutritionOverviewUpdates() -> AsyncThrowingStream<NutritionOverviewPayload, Error>
    func nutritionCalorieHistoryUpdates(range: ChartHistoryRange) -> AsyncThrowingStream<NutritionCalorieHistory, Error>
    func cachedNutritionCalorieHistory(range: ChartHistoryRange) async throws -> NutritionCalorieHistory?
    func openDailyIntake(date: String) async throws -> DailyIntakePayload
    func createNutritionDay(date: String, nutritionPlanId: String?) async throws -> String
    func updateNutritionDayPlan(dayId: String, nutritionPlanId: String?) async throws
    func deleteNutritionDay(id: String) async throws
    func logFood(_ values: LogFoodValues) async throws -> String
    func logAdHocFood(_ values: LogAdHocFoodValues) async throws -> String
    func logMeal(_ values: LogMealValues) async throws -> String
    func logSelectedPlan(_ materialization: PlanLogMaterialization) async throws -> PlanLogMutationResult
    func updateLogEntry(id: String, values: LogEntryUpdateValues) async throws
    func updateLogMeal(id: String, values: LogMealUpdateValues) async throws
    func deleteLogEntry(id: String) async throws
    func deleteLogMeal(id: String) async throws
}

public extension NutritionFoodMealRepositoryProtocol {
    func foodListUpdates() -> AsyncThrowingStream<[Food], Error> {
        singleValueUpdates { try await listFoods() }
    }

    func foodUpdates(id: String) -> AsyncThrowingStream<Food?, Error> {
        singleValueUpdates { try await food(id: id) }
    }

    func mealListUpdates() -> AsyncThrowingStream<[Meal], Error> {
        singleValueUpdates { try await listMeals() }
    }

    func mealUpdates(id: String) -> AsyncThrowingStream<Meal?, Error> {
        singleValueUpdates { try await meal(id: id) }
    }

    func nutritionPlanListUpdates() -> AsyncThrowingStream<[NutritionPlan], Error> {
        singleValueUpdates { try await listPlans() }
    }

    func nutritionPlanUpdates(id: String) -> AsyncThrowingStream<NutritionPlan?, Error> {
        singleValueUpdates { try await plan(id: id) }
    }

    func nutritionOverview() async throws -> NutritionOverviewPayload {
        NutritionOverviewPayload(days: try await listNutritionDays(), dailyEnergyEntries: [])
    }

    func nutritionOverviewEmissions() -> AsyncThrowingStream<GraphQLQueryEmission<NutritionOverviewPayload>, Error> {
        singleValueUpdates { .fresh(try await nutritionOverview()) }
    }

    func cachedNutritionCalorieHistory(range: ChartHistoryRange) async throws -> NutritionCalorieHistory? {
        nil
    }

    func nutritionCalorieHistoryUpdates(range: ChartHistoryRange) -> AsyncThrowingStream<NutritionCalorieHistory, Error> {
        singleValueUpdates {
            let overview = try await nutritionOverview()
            return NutritionCalorieHistory(
                days: overview.days.filter { $0.logDate >= range.from && $0.logDate <= range.through }.map { day in
                    NutritionCalorieHistoryDay(
                        logDate: day.logDate,
                        nutritionLogEntries: day.nutritionLogEntries.map {
                            NutritionCalorieHistoryEntry(grams: $0.grams, snapshotKcalPer100g: $0.snapshotKcalPer100g)
                        },
                        nutritionLogMeals: day.nutritionLogMeals.map { meal in
                            NutritionCalorieHistoryMeal(nutritionLogEntries: meal.nutritionLogEntries.map {
                                NutritionCalorieHistoryEntry(grams: $0.grams, snapshotKcalPer100g: $0.snapshotKcalPer100g)
                            })
                        }
                    )
                },
                dailyEnergyEntries: overview.dailyEnergyEntries.filter {
                    $0.energyOn >= range.from && $0.energyOn <= range.through
                }
            )
        }
    }

    func nutritionOverviewUpdates() -> AsyncThrowingStream<NutritionOverviewPayload, Error> {
        let emissions = nutritionOverviewEmissions()
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await emission in emissions {
                        continuation.yield(emission.value)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }
}

public struct NutritionFoodMealRepository: NutritionFoodMealRepositoryProtocol {
    private let graphQL: any GraphQLServicing

    private let dayOnly: Bool

    public init(graphQL: any GraphQLServicing, dayOnly: Bool = false) {
        self.graphQL = graphQL
        self.dayOnly = dayOnly
    }
}

public extension NutritionFoodMealRepository {
    func listFoods() async throws -> [Food] {
        let data: FoodsIndexData = try await graphQL.execute(
            query: Self.foodsIndexQuery,
            operationName: "FoodsIndex"
        )
        return data.foods
    }

    func foodListUpdates() -> AsyncThrowingStream<[Food], Error> {
        graphQL.cachedValues(
            FoodsIndexData.self,
            query: Self.foodsIndexQuery,
            operationName: "FoodsIndex",
            namespace: "foods",
            tags: ["foods"],
            transform: \FoodsIndexData.foods
        )
    }

    func foodUpdates(id: String) -> AsyncThrowingStream<Food?, Error> {
        graphQL.cachedValues(
            FoodDetailData.self,
            query: Self.foodDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "FoodDetail",
            namespace: "foods",
            tags: ["foods"],
            transform: \FoodDetailData.food
        )
    }

    func food(id: String) async throws -> Food? {
        let data: FoodDetailData = try await graphQL.execute(
            query: Self.foodDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "FoodDetail"
        )
        return data.food
    }

    func editFood(id: String) async throws -> Food? {
        let data: EditFoodData = try await graphQL.execute(
            query: Self.editFoodQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "EditFood"
        )
        return data.food
    }

    func createFood(_ values: FoodFormValues) async throws -> String {
        let data: InsertFoodData = try await graphQL.execute(
            query: Self.createFoodMutation,
            variables: ["object": Self.foodObject(values)],
            operationName: "CreateFood"
        )
        guard let id = data.insertFood?.id else {
            throw GraphQLDomainError.missingData(operationName: "CreateFood")
        }
        return id
    }

    func updateFood(id: String, values: FoodFormValues) async throws {
        let _: SaveFoodData = try await graphQL.execute(
            query: Self.saveFoodMutation,
            variables: ["id": GraphQLScalars.uuid(id), "set": Self.foodObject(values)],
            operationName: "SaveFood"
        )
    }

    func deleteFood(id: String) async throws {
        let _: DeleteFoodData = try await graphQL.execute(
            query: Self.deleteFoodMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteFood"
        )
    }
}

public extension NutritionFoodMealRepository {
    func listMeals() async throws -> [Meal] {
        let data: MealsIndexData = try await graphQL.execute(
            query: Self.mealsIndexQuery,
            operationName: "MealsIndex"
        )
        return data.meals
    }

    func mealListUpdates() -> AsyncThrowingStream<[Meal], Error> {
        graphQL.cachedValues(
            MealsIndexData.self,
            query: Self.mealsIndexQuery,
            operationName: "MealsIndex",
            namespace: "meals",
            tags: ["meals"],
            transform: \MealsIndexData.meals
        )
    }

    func mealUpdates(id: String) -> AsyncThrowingStream<Meal?, Error> {
        graphQL.cachedValues(
            MealDetailData.self,
            query: Self.mealDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "MealDetail",
            namespace: "meals",
            tags: ["meals"],
            transform: \MealDetailData.meal
        )
    }

    func meal(id: String) async throws -> Meal? {
        let data: MealDetailData = try await graphQL.execute(
            query: Self.mealDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "MealDetail"
        )
        return data.meal
    }

    func editMeal(id: String) async throws -> MealEditPayload {
        let data: EditMealData = try await graphQL.execute(
            query: Self.editMealQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "EditMeal"
        )
        let foods = try await foodsForMealForm()
        return MealEditPayload(meal: data.meal, foods: foods)
    }

    func foodsForMealForm() async throws -> [Food] {
        let data: MealFormFoodsData = try await graphQL.execute(
            query: Self.mealFormFoodsQuery,
            operationName: "MealFormFoods"
        )
        return data.foods
    }

    func createMeal(_ values: MealFormValues) async throws -> String {
        let data: InsertMealData = try await graphQL.execute(
            query: Self.createMealMutation,
            variables: ["object": Self.mealObject(values)],
            operationName: "CreateMeal"
        )
        guard let id = data.insertMeal?.id else {
            throw GraphQLDomainError.missingData(operationName: "CreateMeal")
        }
        return id
    }

    func saveMeal(id: String, initialValues: MealFormValues, values: MealFormValues) async throws {
        let _: SaveMealData = try await graphQL.execute(
            query: Self.saveMealMutation,
            variables: Self.saveMealVariables(id: id, initialValues: initialValues, values: values),
            operationName: "SaveMeal"
        )
    }

    func deleteMeal(id: String) async throws {
        let _: DeleteMealData = try await graphQL.execute(
            query: Self.deleteMealMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteMeal"
        )
    }
}

public extension NutritionFoodMealRepository {
    func listPlans() async throws -> [NutritionPlan] {
        let data: PlansIndexData = try await graphQL.execute(
            query: Self.plansIndexQuery,
            operationName: "PlansIndex"
        )
        return data.nutritionPlans
    }

    func nutritionPlanListUpdates() -> AsyncThrowingStream<[NutritionPlan], Error> {
        graphQL.cachedValues(
            PlansIndexData.self,
            query: Self.plansIndexQuery,
            operationName: "PlansIndex",
            namespace: "nutrition-plans",
            tags: ["nutrition-plans"],
            transform: \PlansIndexData.nutritionPlans
        )
    }

    func nutritionPlanUpdates(id: String) -> AsyncThrowingStream<NutritionPlan?, Error> {
        graphQL.cachedValues(
            NutritionPlanDetailData.self,
            query: Self.nutritionPlanDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "NutritionPlanDetail",
            namespace: "nutrition-plans",
            tags: ["nutrition-plans"],
            transform: \NutritionPlanDetailData.nutritionPlan
        )
    }

    func plan(id: String) async throws -> NutritionPlan? {
        let data: NutritionPlanDetailData = try await graphQL.execute(
            query: Self.nutritionPlanDetailQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "NutritionPlanDetail"
        )
        return data.nutritionPlan
    }

    func editPlan(id: String) async throws -> NutritionPlanEditPayload {
        let data: EditNutritionPlanData = try await graphQL.execute(
            query: Self.editNutritionPlanQuery,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "EditNutritionPlan"
        )
        let meals = try await mealsForPlanForm()
        let foods = try await foodsForMealForm()
        return NutritionPlanEditPayload(plan: data.nutritionPlan, meals: meals, foods: foods)
    }

    func mealsForPlanForm() async throws -> [Meal] {
        let data: NutritionPlanFormMealsData = try await graphQL.execute(
            query: Self.nutritionPlanFormMealsQuery,
            operationName: "NutritionPlanFormMeals"
        )
        return data.meals
    }

    func createPlan(_ values: NutritionPlanFormValues) async throws -> String {
        let data: InsertNutritionPlanData = try await graphQL.execute(
            query: Self.createNutritionPlanMutation,
            variables: ["object": Self.nutritionPlanObject(values)],
            operationName: "CreateNutritionPlan"
        )
        guard let id = data.insertNutritionPlan?.id else {
            throw GraphQLDomainError.missingData(operationName: "CreateNutritionPlan")
        }
        return id
    }

    func savePlan(
        id: String,
        initialValues: NutritionPlanFormValues,
        values: NutritionPlanFormValues
    ) async throws {
        let data: SaveNutritionPlanData = try await graphQL.execute(
            query: Self.saveNutritionPlanMutation,
            variables: Self.saveNutritionPlanVariables(id: id, initialValues: initialValues, values: values),
            operationName: "SaveNutritionPlan"
        )
        guard data.updateNutritionPlan != nil else {
            throw GraphQLDomainError.missingData(operationName: "SaveNutritionPlan")
        }
    }

    func setPlanArchived(id: String, archived: Bool) async throws {
        let result: SaveNutritionPlanData = try await graphQL.execute(
            query: Self.setNutritionPlanArchivedMutation,
            variables: ["id": GraphQLScalars.uuid(id), "archived": .bool(archived)],
            operationName: "SetNutritionPlanArchived"
        )
        guard result.updateNutritionPlan != nil else {
            throw GraphQLDomainError.missingData(operationName: "SetNutritionPlanArchived")
        }
    }

    func deletePlan(id: String) async throws {
        let data: DeleteNutritionPlanData = try await graphQL.execute(
            query: Self.deleteNutritionPlanMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteNutritionPlan"
        )
        guard data.deleteNutritionPlan != nil else {
            throw GraphQLDomainError.missingData(operationName: "DeleteNutritionPlan")
        }
    }
}

public extension NutritionFoodMealRepository {
    func listNutritionDays() async throws -> [NutritionDay] {
        try await nutritionOverview().days
    }

    func nutritionOverview() async throws -> NutritionOverviewPayload {
        let data: NutritionDaysIndexData = try await graphQL.execute(
            query: Self.nutritionDaysIndexQuery,
            variables: ["through": GraphQLScalars.date(DateOnly.todayLocalISO())],
            operationName: "NutritionDaysIndex"
        )
        return Self.overviewPayload(from: data)
    }

    func nutritionOverviewEmissions() -> AsyncThrowingStream<GraphQLQueryEmission<NutritionOverviewPayload>, Error> {
        graphQL.cachedEmissions(
            NutritionDaysIndexData.self,
            query: Self.nutritionDaysIndexQuery,
            variables: ["through": GraphQLScalars.date(DateOnly.todayLocalISO())],
            operationName: "NutritionDaysIndex",
            namespace: "nutrition-overview",
            tags: ["nutrition-days", "daily-energy"],
            transform: Self.overviewPayload
        )
    }

    func cachedNutritionCalorieHistory(range: ChartHistoryRange) async throws -> NutritionCalorieHistory? {
        let data: NutritionCalorieHistoryData? = try await graphQL.cachedSnapshot(
            NutritionCalorieHistoryData.self,
            query: Self.nutritionCalorieHistoryQuery,
            variables: ["from": GraphQLScalars.date(range.from), "through": GraphQLScalars.date(range.through)],
            operationName: "NutritionCalorieHistory",
            namespace: "nutrition-calorie-history",
            tags: ["nutrition-days", "daily-energy"]
        )
        return data.map { NutritionCalorieHistory(days: $0.nutritionDays, dailyEnergyEntries: $0.dailyEnergyEntries) }
    }

    func nutritionCalorieHistoryUpdates(range: ChartHistoryRange) -> AsyncThrowingStream<NutritionCalorieHistory, Error> {
        graphQL.cachedValues(
            NutritionCalorieHistoryData.self,
            query: Self.nutritionCalorieHistoryQuery,
            variables: ["from": GraphQLScalars.date(range.from), "through": GraphQLScalars.date(range.through)],
            operationName: "NutritionCalorieHistory",
            namespace: "nutrition-calorie-history",
            tags: ["nutrition-days", "daily-energy"],
            transform: { NutritionCalorieHistory(days: $0.nutritionDays, dailyEnergyEntries: $0.dailyEnergyEntries) }
        )
    }

    private static func overviewPayload(from data: NutritionDaysIndexData) -> NutritionOverviewPayload {
        NutritionOverviewPayload(
            days: data.nutritionDays,
            dailyEnergyEntries: data.dailyEnergyEntries ?? [],
            balanceDays: data.balanceDays ?? [],
            activityProfile: data.energyActivityProfiles?.first
        )
    }

    func openDailyIntake(date: String) async throws -> DailyIntakePayload {
        if dayOnly {
            let data: WatchNutritionDayData = try await graphQL.execute(
                query: Self.watchNutritionDayQuery,
                variables: ["date": GraphQLScalars.date(date)],
                operationName: "WatchNutritionDay"
            )
            let day = data.nutritionDays.first
            return DailyIntakePayload(day: day, nutritionPlans: [day?.nutritionPlan].compactMap { $0 },
                                      meals: [], foods: [])
        }
        let data: DailyIntakeLogData = try await graphQL.execute(
            query: Self.dailyIntakeLogQuery,
            variables: [
                "date": GraphQLScalars.date(date),
                "since": GraphQLScalars.date(IntakeGrouping.addLocalDateDays(date, days: -EnergyActivityProfile.historyDays))
            ],
            operationName: "DailyIntakeLog"
        )
        return DailyIntakePayload(
            day: data.nutritionDays.first,
            dailyEnergy: data.dailyEnergyEntries.first { $0.energyOn == date },
            energyHistory: data.dailyEnergyEntries,
            activityProfile: data.energyActivityProfiles?.first,
            nutritionPlans: data.nutritionPlans,
            meals: data.meals,
            foods: data.foods
        )
    }

    func createNutritionDay(date: String, nutritionPlanId: String? = nil) async throws -> String {
        let data: InsertNutritionDayData = try await graphQL.execute(
            query: Self.createNutritionDayMutation,
            variables: ["object": Self.nutritionDayObject(date: date, nutritionPlanId: nutritionPlanId)],
            operationName: "CreateNutritionDay"
        )
        guard let id = data.insertNutritionDay?.id else {
            throw GraphQLDomainError.missingData(operationName: "CreateNutritionDay")
        }
        return id
    }

    func updateNutritionDayPlan(dayId: String, nutritionPlanId: String?) async throws {
        let data: UpdateNutritionDayData = try await graphQL.execute(
            query: Self.updateNutritionDayPlanMutation,
            variables: [
                "id": GraphQLScalars.uuid(dayId),
                "nutritionPlanId": nutritionPlanId.map(GraphQLScalars.uuid) ?? .null
            ],
            operationName: "UpdateNutritionDayPlan"
        )
        guard data.updateNutritionDay != nil else {
            throw GraphQLDomainError.missingData(operationName: "UpdateNutritionDayPlan")
        }
    }

    func deleteNutritionDay(id: String) async throws {
        let _: DeleteNutritionDayData = try await graphQL.execute(
            query: Self.deleteNutritionDayMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteNutritionDay"
        )
    }

    func logFood(_ values: LogFoodValues) async throws -> String {
        let data: InsertNutritionLogEntryData = try await graphQL.execute(
            query: Self.logFoodMutation,
            variables: ["object": Self.logFoodObject(values)],
            operationName: "LogFood"
        )
        guard let id = data.insertNutritionLogEntry?.id else {
            throw GraphQLDomainError.missingData(operationName: "LogFood")
        }
        return id
    }

    func logAdHocFood(_ values: LogAdHocFoodValues) async throws -> String {
        let data: InsertNutritionLogEntryData = try await graphQL.execute(
            query: Self.logFoodMutation,
            variables: ["object": Self.logAdHocFoodObject(values)],
            operationName: "LogFood"
        )
        guard let id = data.insertNutritionLogEntry?.id else {
            throw GraphQLDomainError.missingData(operationName: "LogFood")
        }
        return id
    }

    func logMeal(_ values: LogMealValues) async throws -> String {
        let data: InsertNutritionLogMealData = try await graphQL.execute(
            query: Self.logMealMutation,
            variables: ["object": Self.logMealObject(values)],
            operationName: "LogMeal"
        )
        guard let id = data.insertNutritionLogMeal?.id else {
            throw GraphQLDomainError.missingData(operationName: "LogMeal")
        }
        return id
    }

    func logSelectedPlan(_ materialization: PlanLogMaterialization) async throws -> PlanLogMutationResult {
        let data: InsertSelectedPlanLogData = try await graphQL.execute(
            query: Self.logSelectedPlanMutation,
            variables: [
                "mealObjects": Self.planLogMealObjects(materialization.mealObjects),
                "entryObjects": Self.planLogEntryObjects(materialization.entryObjects),
                "hasMealObjects": .bool(!materialization.mealObjects.isEmpty),
                "hasEntryObjects": .bool(!materialization.entryObjects.isEmpty)
            ],
            operationName: "LogSelectedPlan"
        )
        let meals = data.insertNutritionLogMeals?.affectedRows ?? 0
        let entries = data.insertNutritionLogEntries?.affectedRows ?? 0
        // Only a skipped @include branch can legitimately lack a receipt.
        guard meals >= materialization.mealObjects.count, entries >= materialization.entryObjects.count else {
            throw GraphQLDomainError.missingData(operationName: "LogSelectedPlan")
        }
        return PlanLogMutationResult(mealRows: meals, entryRows: entries)
    }

    func updateLogEntry(id: String, values: LogEntryUpdateValues) async throws {
        let data: UpdateNutritionLogEntryData = try await graphQL.execute(
            query: Self.updateNutritionLogEntryMutation,
            variables: ["id": GraphQLScalars.uuid(id), "set": Self.logEntryUpdateSet(values)],
            operationName: "UpdateNutritionLogEntry"
        )
        guard data.updateNutritionLogEntry != nil else {
            throw GraphQLDomainError.missingData(operationName: "UpdateNutritionLogEntry")
        }
    }

    func updateLogMeal(id: String, values: LogMealUpdateValues) async throws {
        let data: UpdateNutritionLogMealData = try await graphQL.execute(
            query: Self.updateNutritionLogMealMutation,
            variables: ["id": GraphQLScalars.uuid(id), "set": Self.logMealUpdateSet(values)],
            operationName: "UpdateNutritionLogMeal"
        )
        guard data.updateNutritionLogMeal != nil else {
            throw GraphQLDomainError.missingData(operationName: "UpdateNutritionLogMeal")
        }
    }

    func deleteLogEntry(id: String) async throws {
        let data: DeleteNutritionLogEntryData = try await graphQL.execute(
            query: Self.deleteNutritionLogEntryMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteNutritionLogEntry"
        )
        guard data.deleteNutritionLogEntry != nil else {
            throw GraphQLDomainError.missingData(operationName: "DeleteNutritionLogEntry")
        }
    }

    func deleteLogMeal(id: String) async throws {
        let data: DeleteNutritionLogMealData = try await graphQL.execute(
            query: Self.deleteNutritionLogMealMutation,
            variables: ["id": GraphQLScalars.uuid(id)],
            operationName: "DeleteNutritionLogMeal"
        )
        guard data.deleteNutritionLogMeal != nil else {
            throw GraphQLDomainError.missingData(operationName: "DeleteNutritionLogMeal")
        }
    }
}

private struct FoodsIndexData: Decodable, Sendable { let foods: [Food] }
private struct FoodDetailData: Decodable, Sendable { let food: Food? }
private struct EditFoodData: Decodable, Sendable { let food: Food? }
private struct InsertFoodData: Decodable, Sendable { let insertFood: MutationIdPayload? }
private struct SaveFoodData: Decodable, Sendable { let updateFood: MutationIdPayload? }
private struct DeleteFoodData: Decodable, Sendable { let deleteFood: MutationIdPayload? }
private struct MealsIndexData: Decodable, Sendable { let meals: [Meal] }
private struct MealDetailData: Decodable, Sendable { let meal: Meal? }
private struct EditMealData: Decodable, Sendable { let meal: Meal? }
private struct MealFormFoodsData: Decodable, Sendable { let foods: [Food] }
private struct InsertMealData: Decodable, Sendable { let insertMeal: MutationIdPayload? }
private struct SaveMealData: Decodable, Sendable {
    let updateMeal: MutationIdPayload?
    let deleteMealIngredients: AffectedRowsPayload?
    let insertMealIngredients: AffectedRowsPayload?
    let updateMealIngredientsMany: [AffectedRowsPayload]?

    private enum CodingKeys: String, CodingKey {
        case updateMeal
        case deleteMealIngredients
        case insertMealIngredients
        case updateMealIngredientsMany = "update_mealIngredients_many"
    }
}
private struct DeleteMealData: Decodable, Sendable { let deleteMeal: MutationIdPayload? }
private struct PlansIndexData: Decodable, Sendable { let nutritionPlans: [NutritionPlan] }
private struct NutritionPlanDetailData: Decodable, Sendable { let nutritionPlan: NutritionPlan? }
private struct EditNutritionPlanData: Decodable, Sendable { let nutritionPlan: NutritionPlan? }
private struct NutritionPlanFormMealsData: Decodable, Sendable { let meals: [Meal] }
private struct InsertNutritionPlanData: Decodable, Sendable { let insertNutritionPlan: MutationIdPayload? }
private struct SaveNutritionPlanData: Decodable, Sendable {
    let updateNutritionPlan: MutationIdPayload?
    let deleteNutritionPlanMeals: AffectedRowsPayload?
    let insertNutritionPlanMeals: AffectedRowsPayload?
    let updateNutritionPlanMealsMany: [AffectedRowsPayload]?
    let deleteNutritionPlanFoods: AffectedRowsPayload?
    let insertNutritionPlanFoods: AffectedRowsPayload?
    let updateNutritionPlanFoodsMany: [AffectedRowsPayload]?

    private enum CodingKeys: String, CodingKey {
        case updateNutritionPlan
        case deleteNutritionPlanMeals
        case insertNutritionPlanMeals
        case updateNutritionPlanMealsMany = "update_nutritionPlanMeals_many"
        case deleteNutritionPlanFoods
        case insertNutritionPlanFoods
        case updateNutritionPlanFoodsMany = "update_nutritionPlanFoods_many"
    }
}
private struct DeleteNutritionPlanData: Decodable, Sendable { let deleteNutritionPlan: MutationIdPayload? }
private struct NutritionDaysIndexData: Decodable, Sendable {
    let nutritionDays: [NutritionDay]
    let balanceDays: [NutritionDay]?
    let dailyEnergyEntries: [DailyEnergy]?
    let energyActivityProfiles: EnergyActivityProfileSelection?
}
private struct NutritionCalorieHistoryData: Decodable, Sendable {
    let nutritionDays: [NutritionCalorieHistoryDay]
    let dailyEnergyEntries: [DailyEnergy]
}
private struct WatchNutritionDayData: Decodable, Sendable { let nutritionDays: [NutritionDay] }
private struct DailyIntakeLogData: Decodable, Sendable {
    let energyActivityProfiles: EnergyActivityProfileSelection?
    let nutritionDays: [NutritionDay]
    let dailyEnergyEntries: [DailyEnergy]
    let nutritionPlans: [NutritionPlan]
    let meals: [Meal]
    let foods: [Food]
}
private struct InsertNutritionDayData: Decodable, Sendable { let insertNutritionDay: MutationIdPayload? }
private struct UpdateNutritionDayData: Decodable, Sendable { let updateNutritionDay: MutationIdPayload? }
private struct DeleteNutritionDayData: Decodable, Sendable { let deleteNutritionDay: MutationIdPayload? }
private struct InsertNutritionLogEntryData: Decodable, Sendable { let insertNutritionLogEntry: MutationIdPayload? }
private struct InsertNutritionLogMealData: Decodable, Sendable { let insertNutritionLogMeal: MutationIdPayload? }
private struct InsertSelectedPlanLogData: Decodable, Sendable {
    let insertNutritionLogMeals: AffectedRowsPayload?
    let insertNutritionLogEntries: AffectedRowsPayload?
}
private struct UpdateNutritionLogEntryData: Decodable, Sendable { let updateNutritionLogEntry: MutationIdPayload? }
private struct UpdateNutritionLogMealData: Decodable, Sendable { let updateNutritionLogMeal: MutationIdPayload? }
private struct DeleteNutritionLogEntryData: Decodable, Sendable { let deleteNutritionLogEntry: MutationIdPayload? }
private struct DeleteNutritionLogMealData: Decodable, Sendable { let deleteNutritionLogMeal: MutationIdPayload? }
private struct MutationIdPayload: Decodable, Sendable { let id: String }
private struct AffectedRowsPayload: Decodable, Sendable {
    let affectedRows: Int?

    private enum CodingKeys: String, CodingKey {
        case affectedRows = "affected_rows"
    }
}
