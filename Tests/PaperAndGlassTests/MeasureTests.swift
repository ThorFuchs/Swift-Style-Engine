// SPDX-License-Identifier: Apache-2.0
import PaperAndGlass
import Testing

@Suite("Measures")
struct MeasureTests {
    @Test("Names grow with their distances")
    func scale() {
        let scale = [
            Spacing.hairline, Spacing.xxs, Spacing.xs, Spacing.s, Spacing.m, Spacing.l, Spacing.xl, Spacing.xxl,
        ]
        #expect(scale == [2, 4, 6, 8, 12, 16, 20, 24])
        #expect([Radius.row, Radius.inset, Radius.card, Radius.sheet] == [6, 8, 10, 16])
    }
}
