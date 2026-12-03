import XCTest
@testable import MoniCore

final class PlanningTests: XCTestCase {
    func testQuincenaPrioritizesFixedAmountsAndShowsShortfall() {
        var state = Ledger()
        state.rules = [
            BudgetRule(title:"Alquiler",currency:.crc,category:.housing,mode:.fixed,value:11_000_000),
            BudgetRule(title:"Deuda",currency:.crc,category:.debt,mode:.fixed,value:2_500_000),
            BudgetRule(title:"Comida",currency:.crc,category:.food,mode:.fixed,value:2_000_000),
            BudgetRule(title:"Transporte",currency:.crc,category:.transport,mode:.fixed,value:1_000_000),
            BudgetRule(title:"Servicios",currency:.crc,category:.utilities,mode:.fixed,value:2_000_000),
            BudgetRule(title:"Reserva",currency:.crc,category:.savings,mode:.percentage,value:10_000)
        ]
        let result = BudgetEngine.plan(amount:18_000_000,currency:.crc,ledger:state)
        XCTAssertEqual(result.lines.map(\.reserved), [11_000_000,2_500_000,2_000_000,1_000_000,1_500_000,0])
        XCTAssertEqual(result.shortfall,500_000)
        XCTAssertEqual(result.remaining,0)
    }

    func testFlexiblePercentagesUseOnlyRemainderAndRoundConservatively() {
        var state = Ledger()
        state.rules = [
            BudgetRule(title:"USD",currency:.usd,category:.debt,mode:.fixed,value:800),
            BudgetRule(title:"Ahorro",currency:.crc,category:.savings,mode:.percentage,value:3_333),
            BudgetRule(title:"Personal",currency:.crc,category:.personal,mode:.percentage,value:3_333),
            BudgetRule(title:"Transporte",currency:.crc,category:.transport,mode:.percentage,value:3_334),
            BudgetRule(title:"Alquiler",currency:.crc,category:.housing,mode:.fixed,value:1_000)
        ]
        let result = BudgetEngine.plan(amount:1_002,currency:.crc,ledger:state)
        XCTAssertEqual(result.lines.map(\.reserved),[1,0,1,1_000])
        XCTAssertEqual(result.remaining,0)
        state.rules.remove(at: 2)
        let partial = BudgetEngine.plan(amount:1_100,currency:.crc,ledger:state)
        XCTAssertEqual(partial.remaining,34)
    }

    func testExtraPreemptsNeitherActualDebtNorOtherCurrency() throws {
        var state = Ledger()
        let goal = Goal(title:"Reserva",target:1_500_000,currency:.crc)
        let debt = Debt(title:"Tarjeta",principal:10_000_000,currency:.crc,minimum:2_500_000)
        state.goals = [goal]
        state.debts = [debt]
        let plan = BudgetEngine.extra(.split,amount:4_000_000,currency:.crc,ledger:state,debtShare:60)
        XCTAssertEqual(plan.lines.map(\.reserved),[2_400_000,1_500_000])
        XCTAssertEqual(plan.remaining,100_000)
        let designExample = BudgetEngine.extra(.split,amount:4_000_000,currency:.crc,ledger:state,debtShareBasisPoints:6_250)
        XCTAssertEqual(designExample.lines.map(\.reserved),[2_500_000,1_500_000])
        XCTAssertEqual(designExample.remaining,0)
        XCTAssertEqual(BudgetEngine.extra(.goal,amount:40_000,currency:.usd,ledger:state).remaining,40_000)
        state.movements = [Movement(title:"Extra",kind:.extra,amount:4_000_000,currency:.crc,allocations:plan.lines)]
        try state.validate()
        XCTAssertEqual(state.goalTotal(goal),1_500_000)
        XCTAssertEqual(state.debtBalance(debt),10_000_000)
    }

    func testUndoFailsWhenWithdrawalDependsOnAnAllocation() throws {
        var state = Ledger()
        let goal = Goal(title:"Reserva",target:10_000,currency:.crc)
        state.goals = [goal]
        let allocation = Allocation(title:"Reserva",category:.savings,destination:Destination(.goal,goal.id),reserved:5_000,requested:5_000)
        state.movements = [
            Movement(title:"Pago",kind:.income,amount:5_000,currency:.crc,allocations:[allocation]),
            Movement(title:"Retiro",kind:.goalWithdrawal,amount:2_000,currency:.crc,destination:Destination(.goal,goal.id))
        ]
        try state.validate()
        XCTAssertEqual(state.goalTotal(goal),3_000)
        state.movements.removeFirst()
        XCTAssertThrowsError(try state.validate())
    }

    func testPrincipalAndPayoff() throws {
        var state = Ledger()
        let debt = Debt(title:"Tarjeta",principal:120_000,currency:.usd,minimum:12_000)
        state.debts = [debt]
        state.movements = [Movement(title:"Cuota",kind:.debtPayment,amount:12_000,currency:.usd,category:.debt,destination:Destination(.debt,debt.id),interest:2_000)]
        try state.validate()
        XCTAssertEqual(state.debtBalance(debt),110_000)
        XCTAssertEqual(Payoff.estimate(balance:120_000,annualRateBasisPoints:0,monthlyPayment:12_000)?.months,10)
        XCTAssertNil(Payoff.estimate(balance:120_000,annualRateBasisPoints:1_200,monthlyPayment:1_200))
    }

    func testMonthlyCoordinationAndSurplus() {
        var ledger = Ledger()
        var rent = BudgetRule(title: "Alquiler",currency: .crc,category: .housing,mode: .fixed,value: 100_000)
        rent.monthly = true
        ledger.rules = [rent]
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026,month: 12,day: 2))!
        var first = Movement(title: "Primero",kind: .income,amount: 45_000,currency: .crc,date: start)
        first.allocations = BudgetEngine.coordinatedPlan(for: first,ledger: ledger).lines
        ledger.movements = [first]
        let second = Movement(title: "Segundo",kind: .income,amount: 70_000,currency: .crc,
            date: calendar.date(byAdding: .day,value: 14,to: start)!)
        let plan = BudgetEngine.coordinatedPlan(for: second,ledger: ledger)
        XCTAssertEqual(plan.lines.map(\.reserved),[55_000,3_000,7_200,4_800])
        XCTAssertEqual(plan.remaining,0)
    }

    func testDecimalInputRejectsGroupedOrAmbiguousAmounts() {
        XCTAssertEqual(MoneyInput.parse("18,59"),1_859)
        XCTAssertEqual(MoneyInput.parse("18.5"),1_850)
        XCTAssertEqual(MoneyInput.parse("180000"),18_000_000)
        XCTAssertNil(MoneyInput.parse("180.000"))
        XCTAssertNil(MoneyInput.parse("1e6"))
        XCTAssertNil(MoneyInput.parse("-1"))
        XCTAssertNil(MoneyInput.parse("1,2.3"))
    }
}
