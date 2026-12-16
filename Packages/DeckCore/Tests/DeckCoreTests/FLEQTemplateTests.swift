import XCTest
@testable import DeckCore

/// The shared EQ layer reads every plug-in's own differences from its template (FLEQProQ4.swift).
final class FLEQTemplateTests: XCTestCase {
    /// A made-up EQ with its own shape order, ordinary Q and no stereo placement: only a template.
    private let other: FLEQTemplate = {
        var t = FLEQTemplate.proQ4
        t.title = "Test EQ"
        t.names = ["Test EQ"]
        t.bands = 7
        t.shapes = [.lowCut, .bell, .highCut]
        t.fields[.shape] = FLEQParam(name: "Type", low: 0, high: 2, scale: .choice(3))
        t.fields[.q] = FLEQParam(name: "Q", low: 0.1, high: 10, scale: .linear(0.1, 10))
        t.qToCurve = 1 / 0.5.squareRoot()
        t.mainCurvePlacements = nil
        t.outputDBScale = .linear(-12, 12)
        t.outputSilentAtLow = false
        return t
    }()

    func testProQMainCurveIsStereoBandsOnly() {
        let t = FLEQTemplate.proQ4
        let stereo = t.fields[.stereo]!.scale
        XCTAssertTrue(t.inMainCurve([.stereo: stereo.value(ofChoice: 2)]))
        XCTAssertFalse(t.inMainCurve([.stereo: stereo.value(ofChoice: 3)]), "Mid")
        XCTAssertFalse(t.inMainCurve([.stereo: stereo.value(ofChoice: 4)]), "Side")
        XCTAssertTrue(t.inMainCurve([:]), "unknown placement: drawn")
        XCTAssertTrue(other.inMainCurve([.stereo: 1]), "no rule: every band")
    }

    func testShapesAndQComeFromTheTemplate() throws {
        let values: [FLEQField: Double] = [.shape: 0.5, .frequency: 0.5, .q: 0.5, .gain: 0.5]
        let f = try XCTUnwrap(FLEQFilter(other, values: values))
        XCTAssertEqual(f.shape, .bell, "choice 1 of 3 is this EQ's bell")
        XCTAssertEqual(f.q, 5.05 / 0.5.squareRoot(), accuracy: 1e-9, "ordinary Q to the curve's")
        var unknown = other
        unknown.fields[.shape] = FLEQParam(name: "Type", low: 0, high: 3, scale: .choice(4))
        XCTAssertNil(FLEQFilter(unknown, values: values.merging([.shape: 1], uniquingKeysWith: { $1 })),
                     "a shape choice past the template's list is not drawn")
        let p = try XCTUnwrap(FLEQFilter(.proQ4, values: values))
        XCTAssertEqual(p.shape, .notch, "Pro-Q's choice 5 (4.5 rounded)")
        XCTAssertEqual(p.q, 1, accuracy: 1e-9, "Pro-Q's Q is already the curve's")
    }

    func testShapePickerUsesTheTemplatesOrder() throws {
        let v = try XCTUnwrap(other.value(of: .bell))
        XCTAssertEqual(v, 0.5, accuracy: 1e-9)
        XCTAssertEqual(other.shape(value: v), .bell)
        XCTAssertNil(other.value(of: .notch), "this EQ has no notch")
        XCTAssertEqual(FLEQTemplate.proQ4.value(of: .notch) ?? -1, 5.0 / 9, accuracy: 1e-9)
    }

    func testOutputLevelFromTheTemplate() {
        XCTAssertEqual(other.outputDB(0), -12, "no silence at the low end")
        XCTAssertEqual(other.outputDB(1), 12)
        XCTAssertEqual(FLEQTemplate.proQ4.outputDB(1), 36)
        XCTAssertEqual(FLEQTemplate.maxBands, 24)
    }
}
