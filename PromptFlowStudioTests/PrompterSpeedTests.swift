import XCTest
@testable import PromptFlowStudio

final class PrompterSpeedTests: XCTestCase {
    func testStepsStayInRange() {
        XCTAssertEqual(PrompterSpeed.faster(42), 48)
        XCTAssertEqual(PrompterSpeed.slower(42), 36)
        XCTAssertEqual(PrompterSpeed.faster(118), 120)
        XCTAssertEqual(PrompterSpeed.slower(12), 10)
    }
}
