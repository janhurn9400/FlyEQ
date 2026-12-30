import Testing
@testable import RaceKit

struct SideCheckTests {
    private func check(_ set: (inout SideCheck) -> Void) -> SideCheck { var c = SideCheck(); set(&c); return c }

    @Test func blamesTheCupOnlyAtTheVeryEnd() {
        var c = SideCheck()
        #expect(c.next == .ask(.hearLeft)); c.left = .left
        #expect(c.next == .ask(.hearRight)); c.right = .right
        #expect(c.next == .ask(.louder)); c.louder = .right
        #expect(c.next == .ask(.balance)); c.balance = .middle
        #expect(c.next == .ask(.elsewhere)); c.elsewhere = .alsoThere
        #expect(c.next == .ask(.turned)); c.turned = .otherEar
        #expect(c.next == .done(.quietCup(.left)))
        c.turned = .sameEar
        #expect(c.next == .done(.ear))
        c.elsewhere = .onlyHere
        #expect(c.next == .done(.device))
        c.balance = .moved
        #expect(c.next == .done(.balance))
        c.louder = .same
        #expect(c.next == .done(.fine))
    }

    @Test func oneSideSilent() {
        var c = check { $0.left = .nowhere; $0.right = .right }
        #expect(c.next == .ask(.balance)); c.balance = .middle
        #expect(c.next == .ask(.elsewhere)); c.elsewhere = .alsoThere
        #expect(c.next == .done(.silentCup(.left)))
        c.elsewhere = .unsure
        #expect(c.next == .done(.unclear))
    }

    @Test func channels() {
        #expect(check { $0.left = .right; $0.right = .left }.next == .done(.swapped))
        #expect(check { $0.left = .both; $0.right = .both }.next == .done(.mono))
        #expect(check { $0.left = .nowhere; $0.right = .nowhere }.next == .done(.silent))
    }

    /// Whatever else was answered: one "I don't know" and no ear cup is called broken.
    @Test func notKnowingNeverBlamesTheHeadphones() {
        for left in SideCheck.Heard.allCases { for right in SideCheck.Heard.allCases { for louder in SideCheck.Louder.allCases {
            for balance in SideCheck.Balance.allCases { for elsewhere in SideCheck.Elsewhere.allCases { for turned in SideCheck.Turned.allCases {
                let c = check { $0.left = left; $0.right = right; $0.louder = louder; $0.balance = balance; $0.elsewhere = elsewhere; $0.turned = turned }
                guard case .done(let verdict) = c.next else { Issue.record("no end"); return }
                switch verdict {
                case .quietCup: #expect(left == .left && right == .right && balance == .middle && elsewhere == .alsoThere && turned == .otherEar)
                case .silentCup: #expect(balance == .middle && elsewhere == .alsoThere)
                default: break
                }
            } } }
        } } }
    }
}
