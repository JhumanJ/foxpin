import FoxpinCore
import Testing

struct HeldShortcutTests {
    private func accepts(
        _ modifiers: ShortcutModifiers, holding: ShortcutModifiers = [], pointing: ShortcutModifiers = .option
    ) -> Bool {
        var gate = GestureGate()
        return gate.start(
            at: Point(42, 17), modifiers: modifiers, pointing: pointing, heldRecord: holding
        ).consumed
    }

    @Test func customHoldRequiresPointingGesture() {
        let held: ShortcutModifiers = [.shift, .command]
        #expect(!accepts([], holding: held))
        #expect(!accepts(held, holding: held))
        #expect(accepts(.option, holding: held))
        #expect(accepts([.shift, .command, .option], holding: held))
        #expect(!accepts([.shift, .command, .option]))
        #expect(!accepts([.command, .option], holding: held))
        #expect(!accepts([.shift, .command, .control, .option], holding: held))
        #expect(!accepts([.control, .option], holding: held))
    }

    @Test func controlRemainsRequiredEvenWhenHoldingRecord() {
        let held: ShortcutModifiers = [.command, .option]
        #expect(!accepts(held, holding: held, pointing: [.control, .option]))
        #expect(!accepts(.control, holding: held, pointing: [.control, .option]))
        #expect(accepts([.control, .option], holding: held, pointing: [.control, .option]))
        #expect(accepts([.control, .command, .option], holding: held, pointing: [.control, .option]))
    }

    @Test func allPointingAndHoldCombinations() {
        let keys: [ShortcutModifiers] = [.command, .control, .option, .shift]
        let combinations = keys.reduce([ShortcutModifiers()]) { sets, key in
            sets + sets.map { $0.union(key) }
        }
        for pointing in combinations {
            for held in combinations {
                for clicked in combinations {
                    let extra = clicked.subtracting(pointing)
                    let expected =
                        !pointing.isEmpty && clicked.isSuperset(of: pointing)
                        && (extra.isEmpty || extra == held.subtracting(pointing))
                    #expect(accepts(clicked, holding: held, pointing: pointing) == expected)
                }
            }
        }
    }
}
