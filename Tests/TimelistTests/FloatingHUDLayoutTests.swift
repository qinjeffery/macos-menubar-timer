import AppKit
import SwiftUI
import XCTest
@testable import Timelist

final class FloatingHUDLayoutTests: XCTestCase {
    @MainActor
    func testControlRegionsDoNotToggleCollapsedOrExpandedHUD() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let defaultsName = "Timelist.HUDControlTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set(screen.visibleFrame.midX, forKey: "hudCustomCenterX")
        defaults.set(screen.visibleFrame.midY, forKey: "hudCustomCenterY")

        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Control test", duration: 600)]
        model.hudPosition = .free
        model.state = .paused
        let controller = FloatingHUDController(timerModel: model, positionDefaults: defaults, layoutTransitionDuration: 0)
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true
        await settle(controller)

        let window = try XCTUnwrap(controller.window)
        let compactMarkers = controlMarkers(in: try XCTUnwrap(window.contentView))
        XCTAssertFalse(compactMarkers.isEmpty)
        try click(compactMarkers[0], in: window)
        XCTAssertFalse(controller.presentationState.isExpanded)

        model.state = .paused
        controller.presentationState.isExpanded = true
        await settle(controller)
        let expandedMarkers = controlMarkers(in: try XCTUnwrap(window.contentView))
        let footerMarker = try XCTUnwrap(expandedMarkers.min(by: {
            $0.convert($0.bounds, to: nil).midY < $1.convert($1.bounds, to: nil).midY
        }))
        try click(footerMarker, in: window)
        XCTAssertTrue(controller.presentationState.isExpanded)
    }

    @MainActor
    func testRealWindowReturnsToSameFrameThroughRepeatedAndRapidToggles() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let defaultsName = "Timelist.HUDLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set(screen.visibleFrame.midX, forKey: "hudCustomCenterX")
        defaults.set(screen.visibleFrame.midY, forKey: "hudCustomCenterY")

        // SwiftPM's test process has its own defaults domain, separate from the
        // user's installed app. Keep the HUD hidden and drive real host layouts.
        XCTAssertNotEqual(Bundle.main.bundleIdentifier, "com.minimalist.Timelist")
        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Layout test", duration: 600)]
        model.taskName = "Layout test"
        model.showTaskInHUD = false
        model.hudPosition = .free
        model.state = .paused
        model.remainingTime = 544
        let controller = FloatingHUDController(timerModel: model, positionDefaults: defaults, layoutTransitionDuration: 0)
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true

        for (scale, font) in [(0.4, 8.0), (1.2, 17.0), (2.6, 45.0)] {
            model.hudScale = scale
            model.hudFontSize = font
            for position in [HUDPosition.free, .topRight, .bottomLeft] {
                model.hudPosition = position
                await settle(controller)
                let baseline = try XCTUnwrap(controller.window?.frame)
                let savedAnchor = CGPoint(x: defaults.double(forKey: "hudCustomCenterX"),
                                          y: defaults.double(forKey: "hudCustomCenterY"))
                XCTAssertEqual(controller.lastMeasurement?.identity.kind, .compact)
                if scale == 2.6 {
                    XCTAssertGreaterThan(baseline.height, 120, "Must exercise the formerly rejected large pill")
                    XCTAssertGreaterThan(baseline.width, 326)
                }

                for cycle in 0..<20 {
                    controller.toggleExpandedFromHUD()
                    await settle(controller)
                    XCTAssertEqual(controller.lastMeasurement?.identity.kind, .expanded)
                    XCTAssertEqual(controller.window?.frame.width, 326)
                    if cycle % 3 == 0 {
                        try escape(controller)
                    } else if cycle % 3 == 1 {
                        controller.toggleExpandedFromHUD()
                    } else {
                        // The collapse button writes this same state.
                        controller.presentationState.isExpanded = false
                    }
                    await settle(controller)
                    assertFrame(try XCTUnwrap(controller.window?.frame), equals: baseline)
                }

                // Reverse direction before SwiftUI's spring has completed.
                for _ in 0..<12 {
                    controller.presentationState.isExpanded = true
                    await settle(controller, milliseconds: 10)
                    controller.presentationState.isExpanded = false
                    await settle(controller, milliseconds: 10)
                }
                await settle(controller)
                assertFrame(try XCTUnwrap(controller.window?.frame), equals: baseline)
                XCTAssertEqual(defaults.double(forKey: "hudCustomCenterX"), savedAnchor.x)
                XCTAssertEqual(defaults.double(forKey: "hudCustomCenterY"), savedAnchor.y)
            }
        }
    }

    @MainActor
    func testStaleMeasurementsAndCompletionLayoutsCannotMoveAnchor() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let defaultsName = "Timelist.HUDLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set(screen.visibleFrame.maxX - 130, forKey: "hudCustomCenterX")
        defaults.set(screen.visibleFrame.minY + 100, forKey: "hudCustomCenterY")
        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Test", duration: 600)]
        model.hudPosition = .free
        model.hudScale = 2.6
        model.hudFontSize = 45
        model.state = .paused
        let controller = FloatingHUDController(timerModel: model, positionDefaults: defaults, layoutTransitionDuration: 0)
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true
        await settle(controller)
        let baseline = try XCTUnwrap(controller.window?.frame)
        let oldCompact = try XCTUnwrap(controller.lastMeasurement)

        controller.presentationState.isExpanded = true
        await settle(controller)
        let oldExpanded = try XCTUnwrap(controller.lastMeasurement)
        model.isHandOffActive = true
        await settle(controller)
        XCTAssertEqual(controller.lastMeasurement?.identity.kind, .expandedCompletion)
        controller.presentationState.isExpanded = false
        await settle(controller)
        XCTAssertEqual(controller.lastMeasurement?.identity.kind, .completion)
        model.isHandOffActive = false
        await settle(controller)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: baseline)
        let currentIdentity = controller.lastMeasurement?.identity

        controller.acceptLayout(oldExpanded)
        controller.acceptLayout(oldCompact) // Same kind, but from an older toggle.
        XCTAssertEqual(controller.lastMeasurement?.identity, currentIdentity)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: baseline)
    }

    @MainActor
    func testDraggingClampedExpansionDoesNotSnapBackAndPreservesPillDisplacement() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let defaultsName = "Timelist.HUDLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let anchor = CGPoint(x: screen.visibleFrame.maxX - 130, y: screen.visibleFrame.minY + 90)
        defaults.set(anchor.x, forKey: "hudCustomCenterX")
        defaults.set(anchor.y, forKey: "hudCustomCenterY")
        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = (0..<7).map { FocusTaskSlot(title: "Task \($0)", duration: 600) }
        model.hudPosition = .free
        model.hudScale = 1.2
        model.hudFontSize = 17
        model.showTaskInHUD = false
        model.isHandOffActive = false
        model.state = .paused
        let controller = FloatingHUDController(timerModel: model, positionDefaults: defaults, layoutTransitionDuration: 0)
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true
        await settle(controller)
        let baseline = try XCTUnwrap(controller.window?.frame)
        controller.presentationState.isExpanded = true
        await settle(controller)
        let expanded = try XCTUnwrap(controller.window?.frame)
        XCTAssertEqual(expanded.minY, screen.visibleFrame.minY + 8)
        controller.beginUserDrag()
        XCTAssertFalse(controller.presentationState.acceptsSurfaceClick)
        let dragged = expanded.offsetBy(dx: -45, dy: 30)
        controller.window?.setFrame(dragged, display: false)
        controller.finishUserDrag(from: expanded, to: dragged)
        await settle(controller)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: dragged)
        XCTAssertTrue(controller.presentationState.isExpanded)
        XCTAssertFalse(controller.presentationState.acceptsSurfaceClick)
        controller.presentationState.isExpanded = false
        await settle(controller)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: baseline.offsetBy(dx: -45, dy: 30))
    }

    @MainActor
    func testDraggingFromNamedPositionDetachesFromPresetBeforeExpandAndCollapse() async throws {
        _ = NSApplication.shared
        let defaultsName = "Timelist.HUDLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = [FocusTaskSlot(title: "Move me", duration: 600)]
        model.showTaskInHUD = false
        model.hudPosition = .bottomCenter
        model.state = .paused
        let controller = FloatingHUDController(timerModel: model, positionDefaults: defaults, layoutTransitionDuration: 0)
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true
        await settle(controller)

        let presetFrame = try XCTUnwrap(controller.window?.frame)
        let draggedFrame = presetFrame.offsetBy(dx: 173, dy: 119)
        controller.window?.setFrame(draggedFrame, display: false)
        await settle(controller)

        XCTAssertEqual(model.hudPosition, .free)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: draggedFrame)

        controller.presentationState.isExpanded = true
        await settle(controller)
        let expandedFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertEqual(expandedFrame.midX, draggedFrame.midX, accuracy: 0.5)
        XCTAssertEqual(expandedFrame.midY, draggedFrame.midY, accuracy: 0.5)

        controller.presentationState.isExpanded = false
        await settle(controller)
        assertFrame(try XCTUnwrap(controller.window?.frame), equals: draggedFrame)
        XCTAssertNotEqual(controller.window?.frame.origin, presetFrame.origin)
    }

    @MainActor
    func testExpansionAndCollapseContinuouslyAnimateWindowFrame() async throws {
        _ = NSApplication.shared
        let defaultsName = "Timelist.HUDLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let model = TimerModel()
        model.showFloatingHUD = false
        model.currentMode = .tasks
        model.tasks = (0..<4).map { FocusTaskSlot(title: "Task \($0)", duration: 600) }
        model.showTaskInHUD = false
        model.hudPosition = .free
        model.state = .paused
        let controller = FloatingHUDController(
            timerModel: model,
            positionDefaults: defaults,
            layoutTransitionDuration: 0.24
        )
        defer { controller.window?.close() }
        controller.presentationState.isPresented = true
        await settle(controller)
        let compactFrame = try XCTUnwrap(controller.window?.frame)

        controller.presentationState.isExpanded = true
        await settle(controller, milliseconds: 110)
        let expandingFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertGreaterThan(expandingFrame.width, compactFrame.width)
        XCTAssertGreaterThan(expandingFrame.height, compactFrame.height)

        try? await Task.sleep(nanoseconds: 220_000_000)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let expandedFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertGreaterThan(expandedFrame.width, expandingFrame.width)
        XCTAssertGreaterThan(expandedFrame.height, expandingFrame.height)

        controller.presentationState.isExpanded = false
        await settle(controller, milliseconds: 120)
        let intermediateFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertLessThan(intermediateFrame.width, expandedFrame.width)
        XCTAssertGreaterThan(intermediateFrame.width, compactFrame.width)
        XCTAssertLessThan(intermediateFrame.height, expandedFrame.height)
        XCTAssertGreaterThan(intermediateFrame.height, compactFrame.height)

        try? await Task.sleep(nanoseconds: 220_000_000)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let collapsedFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertLessThan(collapsedFrame.width, expandedFrame.width)
        XCTAssertLessThan(collapsedFrame.height, expandedFrame.height)
        XCTAssertEqual(collapsedFrame.midX, expandedFrame.midX, accuracy: 0.5)
        XCTAssertEqual(collapsedFrame.midY, expandedFrame.midY, accuracy: 0.5)
    }

    @MainActor
    private func settle(_ controller: FloatingHUDController, milliseconds: UInt64 = 70) async {
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 10_000_000)
    }

    @MainActor
    private func escape(_ controller: FloatingHUDController) throws {
        let window = try XCTUnwrap(controller.window)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        window.keyDown(with: event)
    }

    @MainActor
    private func controlMarkers(in view: NSView) -> [HUDControlRegionView] {
        view.subviews.flatMap { subview -> [HUDControlRegionView] in
            let own = (subview as? HUDControlRegionView).map { [$0] } ?? []
            return own + controlMarkers(in: subview)
        }.filter { $0.bounds.width > 0 && $0.bounds.height > 0 }
    }

    @MainActor
    private func click(_ marker: HUDControlRegionView, in window: NSWindow) throws {
        let point = marker.convert(NSPoint(x: marker.bounds.midX, y: marker.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: type == .leftMouseDown ? 1 : 0
            ))
            window.sendEvent(event)
        }
    }

    private func assertFrame(_ actual: NSRect, equals expected: NSRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.5, file: file, line: line)
    }
}
