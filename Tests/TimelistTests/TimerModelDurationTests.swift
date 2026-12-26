import XCTest
@testable import Timelist

@MainActor
final class TimerModelDurationTests: XCTestCase {
    func testChangingCurrentTaskDurationWhileRunningReplacesCountdownAndKeepsRunning() {
        let model = TimerModel()
        model.soundEnabled = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Current task", duration: 25 * 60)]
        model.selectedTaskIndex = 0
        model.setDuration(seconds: 25 * 60)
        model.start()
        defer { model.cancel() }

        model.setDuration(forTaskAt: 0, minutes: 40)

        XCTAssertEqual(model.state, .running)
        XCTAssertEqual(model.duration, 40 * 60)
        XCTAssertEqual(model.tasks[0].duration, 40 * 60)
        XCTAssertEqual(model.remainingTime, 40 * 60, accuracy: 0.1)
        XCTAssertEqual(model.clock.remainingTime, 40 * 60, accuracy: 0.1)
    }

    func testChangingCurrentTaskDurationWhilePausedReplacesCountdownAndResumeTime() {
        let model = TimerModel()
        model.soundEnabled = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Current task", duration: 25 * 60)]
        model.selectedTaskIndex = 0
        model.setDuration(seconds: 25 * 60)
        model.start()
        model.pause()
        defer { model.cancel() }

        model.setDuration(forTaskAt: 0, minutes: 40)

        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.duration, 40 * 60)
        XCTAssertEqual(model.tasks[0].duration, 40 * 60)
        XCTAssertEqual(model.remainingTime, 40 * 60)
        XCTAssertEqual(model.clock.remainingTime, 40 * 60)

        model.start()
        XCTAssertEqual(model.state, .running)
        XCTAssertEqual(model.remainingTime, 40 * 60, accuracy: 0.1)
    }

}
