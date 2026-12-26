import AppKit
import SwiftUI
import Combine

@MainActor
public class StatusBarController: NSObject, NSPopoverDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem
    private var popover: NSPopover
    private var standaloneWindow: NSWindow?
    private var timerModel: TimerModel
    private var cancellables = Set<AnyCancellable>()
    private var floatingHUDController: FloatingHUDController
    private var eventMonitor: Any?
    private var currentFillProgress: CGFloat = 0.0
    private var animationCancellable: AnyCancellable?
    private var visibilityObserver: NSKeyValueObservation?
    private var anchorWindow: NSWindow?
    private var anchorView: NSView?

    private let standardPopoverWidth: CGFloat = 360

    public init(timerModel: TimerModel) {
        self.timerModel = timerModel
        self.currentFillProgress = (timerModel.state == .running) ? 1.0 : 0.0
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem.behavior = [.removalAllowed]
        self.statusItem.autosaveName = "TimelistStatusBarItem"
        self.statusItem.isVisible = true
        self.popover = NSPopover()
        self.floatingHUDController = FloatingHUDController(timerModel: timerModel)
        super.init()

        setupVisibilityObserver()
        setupPopover()
        setupStatusButton()
        bindModel()
        setupKeyboardShortcuts()
    }

    private func setupPopover() {
        let initialHeight: CGFloat = (!timerModel.isTaskMode || timerModel.tasks.count <= 1) ? 186 : (186 + CGFloat(min(6, timerModel.tasks.count - 1)) * 36)
        popover.contentSize = NSSize(width: 360, height: initialHeight)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        updatePopoverAppearance()

        let cardView = TimerCardView(timerModel: timerModel)
        let hostingController = NSHostingController(rootView: cardView)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = .clear

        popover.contentViewController = hostingController
        popover.contentViewController?.view.wantsLayer = true
        popover.contentViewController?.view.layer?.backgroundColor = .clear
    }

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusItem()
    }

    private func bindModel() {
        // Update menu bar pill when time or state changes
        timerModel.clock.$remainingTime
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        timerModel.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] newState in
                self?.handleStateTransition(to: newState)
            }
            .store(in: &cancellables)

        // Handle menu bar appearance and formatting changes
        Publishers.MergeMany(
            timerModel.$menuBarAppearance.map { _ in () }.eraseToAnyPublisher(),
            timerModel.$menuBarTaskCharacterLimit.map { _ in () }.eraseToAnyPublisher(),
            timerModel.$menuBarTimerFormat.map { _ in () }.eraseToAnyPublisher(),
            timerModel.$showLeftInMenuBar.map { _ in () }.eraseToAnyPublisher(),
            timerModel.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.updatePopoverAppearance()
            self?.updateStatusItem()
        }
        .store(in: &cancellables)

        // Handle task name and task display setting changes
        timerModel.$taskName
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        timerModel.$tasks
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        timerModel.$showTaskInMenuBar
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)

        // Handle show/hide menu bar icon setting changes
        timerModel.$showMenuBarIcon
            .receive(on: RunLoop.main)
            .sink { [weak self] showIcon in
                guard let self = self else { return }
                if showIcon {
                    if !self.statusItem.isVisible {
                        self.statusItem.isVisible = true
                    }
                    self.updateStatusItem()
                } else {
                    if self.statusItem.isVisible {
                        self.statusItem.isVisible = false
                    }
                    if self.popover.isShown {
                        self.closePopover()
                        self.showStandaloneWindow()
                    }
                }
            }
            .store(in: &cancellables)

        // Handle floating HUD visibility updates (respecting setting + active state)
        Publishers.Merge(
            Publishers.CombineLatest4(timerModel.$showFloatingHUD, timerModel.$state, timerModel.$tasks, timerModel.$hasActiveTaskSession).map { _ in () }.eraseToAnyPublisher(),
            timerModel.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.floatingHUDController.updateVisibility()
        }
        .store(in: &cancellables)

        // On timer finish: auto-present popover or standalone window
        timerModel.onTimerFinished = { [weak self] in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // Auto Flow is intended to stay out of the user's way. When
                // its floating HUD is disabled, keep completion available from
                // the menu-bar icon without opening the popover automatically.
                if self.timerModel.autoFlowEnabled && !self.timerModel.showFloatingHUD {
                    self.updateStatusItem()
                    return
                }
                // The hand-off is normally presented by the floating HUD. If
                // that HUD is disabled, the menu-bar popover is the fallback.
                if self.timerModel.isHandOffActive && self.timerModel.shouldShowFloatingHUD {
                    self.floatingHUDController.updateVisibility()
                    return
                }
                if self.timerModel.showMenuBarIcon && self.statusItem.isVisible {
                    self.showPopover()
                } else {
                    self.showStandaloneWindow()
                }
            }
        }

        // Dynamically resize popover and window synchronously when tasks, mode, or handoff state changes
        Publishers.Merge3(
            timerModel.$tasks.map { _ in () }.eraseToAnyPublisher(),
            timerModel.$currentMode.map { _ in () }.eraseToAnyPublisher(),
            timerModel.$isHandOffActive.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.updatePopoverHeight()
        }
        .store(in: &cancellables)
    }

    private func updatePopoverHeight() {
        let targetHeight: CGFloat
        if timerModel.state == .finished || timerModel.isHandOffActive || !timerModel.isTaskMode || timerModel.tasks.count <= 1 {
            targetHeight = 186
        } else {
            let additionalTasks = min(6, timerModel.tasks.count - 1)
            targetHeight = 186 + CGFloat(additionalTasks) * 36
        }
        applyPopoverSize(NSSize(width: standardPopoverWidth, height: targetHeight))
    }

    private func applyPopoverSize(_ newSize: NSSize) {

        if popover.contentSize != newSize {
            popover.contentSize = newSize
            if let window = popover.contentViewController?.view.window {
                window.viewsNeedDisplay = true
            }
        }
        if let window = standaloneWindow, window.contentView?.frame.size != newSize {
            let currentFrame = window.frame
            let widthDiff = newSize.width - currentFrame.width
            let heightDiff = newSize.height - currentFrame.height
            let newFrame = NSRect(
                x: currentFrame.origin.x - widthDiff / 2,
                y: currentFrame.origin.y - heightDiff,
                width: newSize.width,
                height: newSize.height
            )
            window.setFrame(newFrame, display: true, animate: false)
        }
    }

    private func handleStateTransition(to newState: TimerState) {
        let targetProgress: CGFloat = (newState == .running) ? 1.0 : 0.0
        if abs(currentFillProgress - targetProgress) < 0.001 {
            updateStatusItem()
            return
        }

        animationCancellable?.cancel()
        let startProgress = currentFillProgress
        let startDate = Date()
        let duration: TimeInterval = 0.6

        animationCancellable = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                let elapsed = Date().timeIntervalSince(startDate)
                let fraction = min(1.0, max(0.0, elapsed / duration))
                // Smooth cubic easeInOut
                let eased = fraction < 0.5 ? 2.0 * fraction * fraction : -1.0 + (4.0 - 2.0 * fraction) * fraction
                self.currentFillProgress = startProgress + (targetProgress - startProgress) * CGFloat(eased)
                self.updateStatusItem()

                if fraction >= 1.0 {
                    self.currentFillProgress = targetProgress
                    self.updateStatusItem()
                    self.animationCancellable?.cancel()
                    self.animationCancellable = nil
                }
            }
    }

    private func updatePopoverAppearance() {
        switch timerModel.cardAppearance {
        case .light:
            popover.appearance = NSAppearance(named: .aqua)
            standaloneWindow?.appearance = NSAppearance(named: .aqua)
        case .dark:
            popover.appearance = NSAppearance(named: .darkAqua)
            standaloneWindow?.appearance = NSAppearance(named: .darkAqua)
        case .system:
            popover.appearance = nil
            standaloneWindow?.appearance = nil
        }
    }

    private func interpolateColor(from: NSColor, to: NSColor, fraction: CGFloat) -> NSColor {
        let f = min(1.0, max(0.0, fraction))
        guard let c1 = from.usingColorSpace(.sRGB),
              let c2 = to.usingColorSpace(.sRGB) else {
            return fraction > 0.5 ? to : from
        }
        let r = c1.redComponent + (c2.redComponent - c1.redComponent) * f
        let g = c1.greenComponent + (c2.greenComponent - c1.greenComponent) * f
        let b = c1.blueComponent + (c2.blueComponent - c1.blueComponent) * f
        let a = c1.alphaComponent + (c2.alphaComponent - c1.alphaComponent) * f
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private func updateStatusItem() {
        guard statusItem.isVisible, let button = statusItem.button else { return }

        let p = currentFillProgress
        let appearance = timerModel.menuBarAppearance
        let isDark = timerModel.isDarkMode(for: appearance)
        let isCancelled = (timerModel.state == .idle)
        let isFinished = (timerModel.state == .finished)
        let isTaskMode = timerModel.isTaskMode
        let allTasksCompleted = isTaskMode &&
            !timerModel.tasks.isEmpty &&
            timerModel.completedTasksCount >= timerModel.tasks.count
        let timeText: String
        if allTasksCompleted || isFinished {
            timeText = "Done"
        } else if isCancelled {
            timeText = "Start"
        } else {
            timeText = timerModel.formattedRemainingTime
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .semibold)

        let rawTask = isTaskMode ? (timerModel.currentTask?.title ?? timerModel.taskName) : timerModel.taskName
        let cleanTask = TimerModel.capitalizeFirstLetter(rawTask)
        let shouldShowTask = !allTasksCompleted &&
            timerModel.showTaskInMenuBar &&
            !cleanTask.isEmpty &&
            (isTaskMode || !isCancelled)

        let limit = timerModel.menuBarTaskCharacterLimit
        let displayText: String
        if shouldShowTask {
            let truncatedTask = cleanTask.count > limit ? String(cleanTask.prefix(max(1, limit - 1))) + "…" : cleanTask
            displayText = "\(truncatedTask) · \(timeText)"
        } else {
            displayText = timeText
        }

        let textSize = (displayText as NSString).size(withAttributes: [.font: font])
        let horizontalPadding: CGFloat = shouldShowTask ? 20.0 : 16.0
        let itemWidth = ceil(textSize.width + horizontalPadding)
        let itemHeight: CGFloat = 22.0

        // Determine the menu bar's natural appearance
        let isMenuBarDark: Bool
        if let buttonWindow = button.window {
            let match = buttonWindow.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            isMenuBarDark = (match == .darkAqua)
        } else if let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) {
            isMenuBarDark = (match == .darkAqua)
        } else {
            isMenuBarDark = true
        }

        // Empty state colors (matching system menu bar text/stroke tint)
        let emptyTextColor = isMenuBarDark ? NSColor(white: 1.0, alpha: 0.55) : NSColor(white: 0.12, alpha: 0.55)
        let emptyStrokeColor = isMenuBarDark ? NSColor(white: 1.0, alpha: 0.40) : NSColor(white: 0.0, alpha: 0.38)

        // Active running state colors
        let activeTextColor = isDark ? NSColor(white: 1.0, alpha: 1.0) : NSColor(white: 0.08, alpha: 1.0)
        let activeStrokeColor = isDark ? NSColor(white: 1.0, alpha: 0.18) : NSColor(white: 0.0, alpha: 0.16)

        // Smoothly interpolate text and stroke across the transition to eliminate flashing
        let textColor = interpolateColor(from: emptyTextColor, to: activeTextColor, fraction: p)
        let strokeColor = interpolateColor(from: emptyStrokeColor, to: activeStrokeColor, fraction: p)

        let pillImage = NSImage(size: NSSize(width: itemWidth, height: itemHeight), flipped: false) { rect in
            let pillRect = NSRect(x: 1, y: 1.5, width: rect.width - 2, height: rect.height - 3)
            let path = NSBezierPath(roundedRect: pillRect, xRadius: 6.0, yRadius: 6.0)

            // Fill background:
            // When running (p -> 1.0), icon is slightly transparent (~0.82 alpha).
            // When paused or cancelled (p <= 0.001), fill is 0 (empty look).
            let fillAlpha = p * 0.82

            if fillAlpha > 0.001 {
                let fillVal: CGFloat = isDark ? 0.12 : 0.96
                NSColor(white: fillVal, alpha: fillAlpha).setFill()
                path.fill()
            }

            // Outline stroke
            strokeColor.setStroke()
            path.lineWidth = 1.2 - 0.2 * p
            path.stroke()

            // Text
            let textAttributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let textX = (rect.width - textSize.width) / 2
            let textY = (rect.height - textSize.height) / 2
            let drawRect = NSRect(x: textX, y: textY, width: textSize.width, height: textSize.height)
            (displayText as NSString).draw(in: drawRect, withAttributes: textAttributes)

            return true
        }

        // When completely at rest in the empty state (p < 0.001), use template mode.
        // During the animation (p >= 0.001), keep isTemplate = false so the crossfade is butter-smooth without color flashes.
        if p < 0.001 {
            pillImage.isTemplate = true
        } else {
            pillImage.isTemplate = false
        }

        button.image = pillImage
        button.imagePosition = .imageOnly
        statusItem.length = itemWidth
    }

    @objc public func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        let isRightClick = event.type == .rightMouseUp ||
                           event.type == .rightMouseDown ||
                           ((event.type == .leftMouseUp || event.type == .leftMouseDown) && event.modifierFlags.contains(.control))

        if isRightClick {
            if popover.isShown {
                closePopover(sender)
            }
            statusItem.button?.highlight(false)
            timerModel.togglePlayPause()
        } else {
            togglePopover(sender)
        }
    }

    @objc public func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            closePopover(sender)
        } else {
            showPopover(sender)
        }
    }

    private func setupVisibilityObserver() {
        visibilityObserver?.invalidate()
        visibilityObserver = statusItem.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if !item.isVisible {
                    if self.timerModel.showMenuBarIcon {
                        self.timerModel.showMenuBarIcon = false
                    }
                    if self.popover.isShown {
                        self.closePopover()
                    }
                }
            }
        }
    }

    public func ensureStatusItemVisible() {
        guard timerModel.showMenuBarIcon else { return }
        if !statusItem.isVisible {
            statusItem.isVisible = true
        }
        if statusItem.button == nil {
            self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            self.statusItem.behavior = [.removalAllowed]
            self.statusItem.autosaveName = "TimelistStatusBarItem"
            self.statusItem.isVisible = true
            setupVisibilityObserver()
            setupStatusButton()
        }
        updateStatusItem()
    }

    private func setupStandaloneWindowIfNeeded() -> NSWindow {
        if let window = standaloneWindow {
            return window
        }

        let cardView = TimerCardView(timerModel: timerModel)
        let hostingController = NSHostingController(rootView: cardView)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = .clear

        let additionalTasks = min(6, max(0, timerModel.tasks.count - 1))
        let initialHeight: CGFloat
        if !timerModel.isTaskMode || timerModel.tasks.count <= 1 {
            initialHeight = 186
        } else {
            initialHeight = 186 + CGFloat(additionalTasks) * 36
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: initialHeight),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Timelist"
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.setFrameAutosaveName("TimelistStandaloneWindow")
        window.contentViewController = hostingController
        window.delegate = self
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.setContentSize(NSSize(width: 360, height: initialHeight))
        window.center()

        self.standaloneWindow = window
        updatePopoverAppearance()
        return window
    }

    public func showStandaloneWindow() {
        if popover.isShown {
            closePopover()
        }
        let window = setupStandaloneWindowIfNeeded()
        updatePopoverAppearance()
        window.initialFirstResponder = nil
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        DispatchQueue.main.async {
            window.makeFirstResponder(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    public func closeStandaloneWindow() {
        standaloneWindow?.orderOut(nil)
    }

    public func restoreAndShow() {
        if timerModel.showMenuBarIcon && statusItem.isVisible {
            if popover.isShown {
                if let popoverWindow = popover.contentViewController?.view.window {
                    popoverWindow.initialFirstResponder = nil
                    popoverWindow.makeKeyAndOrderFront(nil)
                    popoverWindow.makeFirstResponder(nil)
                }
                NSApp.activate(ignoringOtherApps: true)
                return
            }

            // Allow menu bar window layout to finish if visibility was just restored
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self = self else { return }
                self.showPopover()
            }
        } else {
            // Menu bar icon is hidden/deleted: appear as a separate window, not dropdown from menu bar
            showStandaloneWindow()
        }
    }

    private func getOrCreateAnchorView(for screenRect: NSRect) -> NSView {
        let window: NSWindow
        let view: NSView
        if let existingWin = anchorWindow, let existingView = anchorView {
            window = existingWin
            view = existingView
        } else {
            let win = NSWindow(
                contentRect: screenRect,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.ignoresMouseEvents = true
            win.level = .statusBar
            win.hasShadow = false
            win.isReleasedWhenClosed = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let v = NSView(frame: NSRect(origin: .zero, size: screenRect.size))
            win.contentView = v

            self.anchorWindow = win
            self.anchorView = v
            window = win
            view = v
        }

        window.setFrame(screenRect, display: false)
        view.frame = NSRect(origin: .zero, size: screenRect.size)
        window.orderFront(nil)
        return view
    }

    public func showPopover(_ sender: AnyObject? = nil, retryCount: Int = 0) {
        guard timerModel.showMenuBarIcon else {
            showStandaloneWindow()
            return
        }

        ensureStatusItemVisible()
        guard let button = statusItem.button else { return }

        closeStandaloneWindow()

        if popover.isShown {
            if let popoverWindow = popover.contentViewController?.view.window {
                popoverWindow.initialFirstResponder = nil
                popoverWindow.makeKeyAndOrderFront(nil)
                popoverWindow.makeFirstResponder(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let buttonWindow = button.window else {
            if retryCount < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.showPopover(sender, retryCount: retryCount + 1)
                }
            } else {
                showStandaloneWindow()
            }
            return
        }

        updateStatusItem()

        let buttonBounds = button.bounds
        let rectInWindow = button.convert(buttonBounds, to: nil)
        let screenRect = buttonWindow.convertToScreen(rectInWindow)

        let targetScreen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
        let minAcceptableY = (targetScreen?.visibleFrame.maxY ?? 500) - 120

        // If the status item has not yet been assigned its menu bar position by macOS WindowServer
        // (origin at or near (0, 0), or below the top menu bar area), wait for layout to complete.
        let isUnpositioned = screenRect.origin.y < minAcceptableY ||
                             screenRect.origin.y <= 50 ||
                             (screenRect.origin.x <= 0 && screenRect.origin.y <= 0) ||
                             buttonBounds.width <= 0 ||
                             buttonBounds.height <= 0

        if isUnpositioned {
            if retryCount < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.showPopover(sender, retryCount: retryCount + 1)
                }
                return
            } else {
                showStandaloneWindow()
                return
            }
        }

        updatePopoverHeight()

        let anchor = getOrCreateAnchorView(for: screenRect)

        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        if let popoverWindow = popover.contentViewController?.view.window {
            popoverWindow.isOpaque = false
            popoverWindow.backgroundColor = .clear
            popoverWindow.hasShadow = true
            popoverWindow.initialFirstResponder = nil
            popoverWindow.makeKey()
            popoverWindow.makeFirstResponder(nil)
            DispatchQueue.main.async {
                popoverWindow.makeFirstResponder(nil)
            }
        }
        popover.contentViewController?.view.wantsLayer = true
        popover.contentViewController?.view.layer?.backgroundColor = .clear
        NSApp.activate(ignoringOtherApps: true)
        startLocalEventMonitor()
    }

    public func closePopover(_ sender: AnyObject? = nil) {
        popover.performClose(sender)
        stopLocalEventMonitor()
        anchorWindow?.orderOut(nil)
    }

    private func setupKeyboardShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            let isPopoverShown = self.popover.isShown
            let isWindowKey = self.standaloneWindow?.isKeyWindow == true
            guard isPopoverShown || isWindowKey else { return event }

            // Find the active window and responder for Timelist
            let candidateWindows = [
                NSApp.keyWindow,
                self.popover.isShown ? self.popover.contentViewController?.view.window : nil,
                self.standaloneWindow
            ].compactMap { $0 }

            var activeResponder: NSResponder?
            var activeWindow: NSWindow?
            for win in candidateWindows {
                if let responder = win.firstResponder,
                   (responder is NSText || responder is NSTextView || responder is NSTextField || responder is NSTextInputClient) {
                    activeResponder = responder
                    activeWindow = win
                    break
                }
            }

            // If a text field or text editor currently has focus, allow editing shortcuts & normal typing
            if let firstResponder = activeResponder {
                // If user presses Escape while typing, unfocus the text field
                if event.keyCode == 53 { // Esc
                    activeWindow?.makeFirstResponder(nil)
                    return nil
                }

                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if flags == .command {
                    switch event.charactersIgnoringModifiers?.lowercased() {
                    case "c": // Copy
                        if let text = firstResponder as? NSText {
                            text.copy(nil)
                            return nil
                        }
                        if NSApp.sendAction(#selector(NSText.copy(_:)), to: firstResponder, from: nil) ||
                           NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) ||
                           firstResponder.tryToPerform(#selector(NSText.copy(_:)), with: nil) {
                            return nil
                        }
                    case "v": // Paste
                        if let text = firstResponder as? NSText {
                            text.paste(nil)
                            return nil
                        }
                        if NSApp.sendAction(#selector(NSText.paste(_:)), to: firstResponder, from: nil) ||
                           NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) ||
                           firstResponder.tryToPerform(#selector(NSText.paste(_:)), with: nil) {
                            return nil
                        }
                        if let client = firstResponder as? NSTextInputClient,
                           let str = NSPasteboard.general.string(forType: .string) {
                            client.insertText(str, replacementRange: NSRange(location: NSNotFound, length: 0))
                            return nil
                        }
                    case "x": // Cut
                        if let text = firstResponder as? NSText {
                            text.cut(nil)
                            return nil
                        }
                        if NSApp.sendAction(#selector(NSText.cut(_:)), to: firstResponder, from: nil) ||
                           NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) ||
                           firstResponder.tryToPerform(#selector(NSText.cut(_:)), with: nil) {
                            return nil
                        }
                    case "a": // Select All
                        if let text = firstResponder as? NSText {
                            text.selectAll(nil)
                            return nil
                        }
                        if let tf = firstResponder as? NSTextField {
                            tf.selectText(nil)
                            return nil
                        }
                        if NSApp.sendAction(#selector(NSText.selectAll(_:)), to: firstResponder, from: nil) ||
                           NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) ||
                           firstResponder.tryToPerform(#selector(NSText.selectAll(_:)), with: nil) {
                            return nil
                        }
                    case "z": // Undo
                        if let undoManager = (firstResponder as? NSView)?.undoManager ?? activeWindow?.undoManager,
                           undoManager.canUndo {
                            undoManager.undo()
                            return nil
                        }
                        if NSApp.sendAction(Selector(("undo:")), to: firstResponder, from: nil) ||
                           NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) ||
                           firstResponder.tryToPerform(Selector(("undo:")), with: nil) {
                            return nil
                        }
                    default:
                        break
                    }
                } else if flags == [.command, .shift] {
                    if event.charactersIgnoringModifiers?.lowercased() == "z" { // Redo
                        if let undoManager = (firstResponder as? NSView)?.undoManager ?? activeWindow?.undoManager,
                           undoManager.canRedo {
                            undoManager.redo()
                            return nil
                        }
                        if NSApp.sendAction(Selector(("redo:")), to: firstResponder, from: nil) ||
                           NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) ||
                           firstResponder.tryToPerform(Selector(("redo:")), with: nil) {
                            return nil
                        }
                    }
                }

                return event
            }

            // Space key: toggle play/pause
            if event.keyCode == 49 { // Space
                self.timerModel.togglePlayPause()
                return nil
            }
            // 'R' or 'r': restart
            if event.keyCode == 15 { // R
                self.timerModel.restart()
                return nil
            }
            // Esc: close popover or standalone window
            if event.keyCode == 53 { // Esc
                if isPopoverShown {
                    self.closePopover()
                } else if isWindowKey {
                    self.closeStandaloneWindow()
                }
                return nil
            }

            return event
        }
    }

    private func startLocalEventMonitor() {
        stopLocalEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.popover.isShown else { return }
            self.closePopover()
        }
    }

    private func stopLocalEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    public func popoverDidShow(_ notification: Notification) {
        if let popoverWindow = popover.contentViewController?.view.window {
            popoverWindow.initialFirstResponder = nil
            popoverWindow.makeFirstResponder(nil)
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        stopLocalEventMonitor()
        anchorWindow?.orderOut(nil)
    }
}
