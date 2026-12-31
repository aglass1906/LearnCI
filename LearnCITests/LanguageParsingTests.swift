import XCTest
@testable import LearnCI

final class LanguageParsingTests: XCTestCase {
    func testFromStoredValueAcceptsIsoCodes() {
        XCTAssertEqual(Language.fromStoredValue("fr"), .french)
        XCTAssertEqual(Language.fromStoredValue("ES"), .spanish)
    }

    func testFromStoredValueAcceptsDisplayNamesFromPublishPipeline() {
        XCTAssertEqual(Language.fromStoredValue("French"), .french)
        XCTAssertEqual(Language.fromStoredValue("spanish"), .spanish)
    }
}
