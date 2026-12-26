import Foundation
import SwiftUI
import AppKit
import Combine
import ServiceManagement

public enum TimerState: Equatable {
    case idle
    case running
    case paused
    case finished
}

public enum TimerMode: String, Codable {
    case timer
    case tasks
}

public struct QueuedTask: Identifiable, Codable, Equatable {
    public var id: UUID
    public var title: String
    public var duration: TimeInterval

    public init(id: UUID = UUID(), title: String, duration: TimeInterval = 25 * 60) {
        self.id = id
        self.title = title
        self.duration = duration
    }

    public var formattedDuration: String {
        let safeDuration = duration.isFinite ? min(max(duration, 60), 180 * 60) : 25 * 60
        let mins = Int(round(safeDuration / 60))
        return TimerModel.formatMinutesToHoursMinutes(mins)
    }
}

public struct FocusTaskSlot: Identifiable, Equatable, Codable {
    public var id: UUID
    public var title: String
    public var duration: TimeInterval
    public var isCompleted: Bool
    public var timeSpent: TimeInterval

    public init(id: UUID = UUID(), title: String = "", duration: TimeInterval = 25 * 60, isCompleted: Bool = false, timeSpent: TimeInterval = 0) {
        self.id = id
        self.title = title
        self.duration = duration
        self.isCompleted = isCompleted
        self.timeSpent = timeSpent
    }

    public var timeSpentFormatted: String {
        guard timeSpent.isFinite else { return "0m" }
        let safeTimeSpent = min(max(timeSpent, 0), 365 * 24 * 60 * 60)
        if safeTimeSpent <= 0 {
            return "0m"
        } else if safeTimeSpent < 45 {
            return "<1m"
        } else {
            let totalMins = Int(round(safeTimeSpent / 60))
            return TimerModel.formatMinutesToHoursMinutes(max(1, totalMins))
        }
    }

    public var formattedMinutes: String {
        let safeDuration = duration.isFinite ? min(max(duration, 60), 180 * 60) : 25 * 60
        let mins = max(1, Int(round(safeDuration / 60)))
        return TimerModel.formatMinutesToHoursMinutes(mins)
    }

    public var capitalizedTitle: String {
        TimerModel.capitalizeFirstLetter(title)
    }
}

public enum HUDScale: Double, CaseIterable, Identifiable {
    case small = 0.85
    case regular = 1.0
    case large = 1.2
    case extraLarge = 1.4

    public var id: Double { rawValue }

    public var displayName: String {
        switch self {
        case .small: return "Small (85%)"
        case .regular: return "Medium (100%)"
        case .large: return "Large (120%)"
        case .extraLarge: return "Extra Large (140%)"
        }
    }
}

public enum HUDPosition: String, CaseIterable, Identifiable {
    case free = "Free (Draggable)"
    case topCenter = "Top Center"
    case topRight = "Top Right"
    case topLeft = "Top Left"
    case bottomCenter = "Bottom Center"
    case bottomRight = "Bottom Right"
    case bottomLeft = "Bottom Left"
    case centerLeft = "Center Left"
    case centerRight = "Center Right"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum HUDFontDesign: String, CaseIterable, Identifiable {
    case monospaced = "Monospaced"
    case standard = "Default"
    case rounded = "Rounded"
    case serif = "Serif"

    public var id: String { rawValue }
    public var displayName: String { rawValue }

    public var design: Font.Design {
        switch self {
        case .monospaced: return .monospaced
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        }
    }
}

public enum HUDBackgroundStyle: String, CaseIterable, Identifiable {
    case solid = "Solid"
    case clear = "Clear"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum AppAppearance: String, CaseIterable, Identifiable {
    case dark = "Dark"
    case light = "Light"
    case system = "System"

    public var id: String { rawValue }
    public var title: String { rawValue }
}

public enum TimerFormat: String, CaseIterable, Identifiable {
    case digital = "HH:MM:SS"
    case units = "Hh Mm Ss"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

@MainActor
public class TimerClock: ObservableObject {
    @Published public var remainingTime: TimeInterval = 25 * 60
    @Published public var menuBarTimerFormat: TimerFormat = .digital
    @Published public var hudTimerFormat: TimerFormat = .digital
    @Published public var showLeftSuffix: Bool = true

    public var timerFormat: TimerFormat {
        get { menuBarTimerFormat }
        set { menuBarTimerFormat = newValue }
    }

    public init(remainingTime: TimeInterval = 25 * 60, timerFormat: TimerFormat = .digital, hudTimerFormat: TimerFormat = .digital, showLeftSuffix: Bool = true) {
        self.remainingTime = remainingTime
        self.menuBarTimerFormat = timerFormat
        self.hudTimerFormat = hudTimerFormat
        self.showLeftSuffix = showLeftSuffix
    }

    public var rawFormattedTime: String {
        TimerModel.format(remainingTime, format: menuBarTimerFormat, showLeftSuffix: false)
    }

    public var rawMenuBarFormattedTime: String {
        TimerModel.format(remainingTime, format: menuBarTimerFormat, showLeftSuffix: false)
    }

    public var rawHUDFormattedTime: String {
        TimerModel.format(remainingTime, format: hudTimerFormat, showLeftSuffix: false)
    }

    public var rawDigitalTime: String {
        TimerModel.format(remainingTime, format: .digital, showLeftSuffix: false)
    }

    public var formattedRemainingTime: String {
        TimerModel.format(remainingTime, format: menuBarTimerFormat, showLeftSuffix: showLeftSuffix)
    }
}

@MainActor
public class TimerModel: ObservableObject {
    public static let maximumTaskDurationMinutes = 180
    public static let maximumTaskDuration: TimeInterval = TimeInterval(maximumTaskDurationMinutes * 60)
    @Published public var currentMode: TimerMode = .timer {
        didSet {
            UserDefaults.standard.set(currentMode.rawValue, forKey: "currentTimerMode")
        }
    }
    @Published public var singleTimerDuration: TimeInterval = 25 * 60 {
        didSet {
            UserDefaults.standard.set(singleTimerDuration, forKey: "savedSingleTimerDuration")
        }
    }
    @Published public var state: TimerState = .idle
    @Published public var duration: TimeInterval = 25 * 60 // default 25 min
    public let clock = TimerClock(remainingTime: 25 * 60)

    public var remainingTime: TimeInterval {
        get { clock.remainingTime }
        set {
            clock.remainingTime = newValue
            if state != .running {
                objectWillChange.send()
            }
        }
    }

    @Published public var soundEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled")
        }
    }
    @Published public var completionSound: String = "Glass" {
        didSet {
            UserDefaults.standard.set(completionSound, forKey: "completionSound")
        }
    }
    @Published public var defaultTaskDuration: TimeInterval = 25 * 60 {
        didSet {
            let sanitized = defaultTaskDuration.isFinite
                ? min(max(defaultTaskDuration, 10), Self.maximumTaskDuration)
                : 25 * 60
            if defaultTaskDuration != sanitized {
                defaultTaskDuration = sanitized
                return
            }
            UserDefaults.standard.set(defaultTaskDuration, forKey: "defaultTaskDuration")
        }
    }
    @Published public var showFloatingHUD: Bool = true {
        didSet {
            UserDefaults.standard.set(showFloatingHUD, forKey: "showFloatingHUD")
        }
    }
    @Published public var showPresetPicker: Bool = false
    @Published public var hasActiveTaskSession: Bool = false

    /// Floating HUD is eligible to be shown when enabled in settings AND:
    /// - The timer is active (running or paused), OR
    /// - In task mode, when the timer has run out / stopped (.finished state), OR
    /// - In task mode, when a task session is active (e.g. marked as complete with auto flow off, waiting with a grey dot).
    public var shouldShowFloatingHUD: Bool {
        guard showFloatingHUD else { return false }
        if isTaskMode && completedTasksCount >= tasks.count {
            return false
        }
        if state == .running || state == .paused {
            return true
        }
        if isTaskMode && (state == .finished || hasActiveTaskSession) {
            return true
        }
        return false
    }

    @Published public var hudScale: Double = 1.2 {
        didSet {
            UserDefaults.standard.set(hudScale, forKey: "hudScale")
        }
    }

    @Published public var hudFontSize: Double = 17.0 {
        didSet {
            UserDefaults.standard.set(hudFontSize, forKey: "hudFontSize")
            objectWillChange.send()
        }
    }

    @Published public var hudBadgeScale: Double = 1.0 {
        didSet {
            UserDefaults.standard.set(hudBadgeScale, forKey: "hudBadgeScale")
            objectWillChange.send()
        }
    }

    @Published public var hudTaskCharacterLimit: Int = 30 {
        didSet {
            UserDefaults.standard.set(hudTaskCharacterLimit, forKey: "hudTaskCharacterLimit")
        }
    }

    @Published public var hudPosition: HUDPosition = .topRight {
        didSet {
            UserDefaults.standard.set(hudPosition.rawValue, forKey: "hudPosition")
        }
    }

    @Published public var cardAppearance: AppAppearance = .system {
        didSet {
            UserDefaults.standard.set(cardAppearance.rawValue, forKey: "cardAppearance")
            menuBarAppearance = cardAppearance
            objectWillChange.send()
        }
    }

    public var appAppearance: AppAppearance {
        get { cardAppearance }
        set { cardAppearance = newValue }
    }

    @Published public var menuBarAppearance: AppAppearance = .system {
        didSet {
            UserDefaults.standard.set(menuBarAppearance.rawValue, forKey: "menuBarAppearance")
        }
    }

    @Published public var hudAppearance: AppAppearance = .system {
        didSet {
            UserDefaults.standard.set(hudAppearance.rawValue, forKey: "hudAppearance")
            objectWillChange.send()
        }
    }

    @Published public var menuBarTaskCharacterLimit: Int = 16 {
        didSet {
            UserDefaults.standard.set(menuBarTaskCharacterLimit, forKey: "menuBarTaskCharacterLimit")
        }
    }

    @Published public var hudBackgroundStyle: HUDBackgroundStyle = .clear {
        didSet {
            UserDefaults.standard.set(hudBackgroundStyle.rawValue, forKey: "hudBackgroundStyle")
        }
    }

    @Published public var liquidGlassStrength: Double = 1.0 {
        didSet {
            UserDefaults.standard.set(liquidGlassStrength, forKey: "liquidGlassStrength")
            objectWillChange.send()
        }
    }

    @Published public var hudFontDesign: HUDFontDesign = .standard {
        didSet {
            UserDefaults.standard.set(hudFontDesign.rawValue, forKey: "hudFontDesign")
        }
    }

    public var launchAtLogin: Bool {
        get {
            if #available(macOS 13.0, *) {
                return SMAppService.mainApp.status == .enabled
            }
            return false
        }
        set {
            if #available(macOS 13.0, *) {
                do {
                    if newValue {
                        if SMAppService.mainApp.status != .enabled {
                            try SMAppService.mainApp.register()
                        }
                    } else {
                        if SMAppService.mainApp.status == .enabled {
                            try SMAppService.mainApp.unregister()
                        }
                    }
                } catch {
                    print("Failed to update launch at login: \(error)")
                }
                objectWillChange.send()
            }
        }
    }

    @Published public var presets: [Int] = [5, 25, 60] {
        didSet {
            UserDefaults.standard.set(presets, forKey: "customPresets")
        }
    }

    @Published public var taskName: String = "" {
        didSet {
            // Timer mode deliberately clears its display-only task name. Do not
            // write that cleanup back into the persisted task list.
            guard currentMode == .tasks else { return }
            let idx = currentTaskIndex
            if idx < tasks.count && tasks[idx].title != taskName {
                tasks[idx].title = taskName
            }
        }
    }
    @Published public var tasks: [FocusTaskSlot] = [] {
        didSet {
            saveTasks()
        }
    }
    @Published public var selectedTaskIndex: Int = 0

    public func saveTasks() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: "savedFocusTasks")
        }
    }

    public func loadSavedTasks() {
        if let data = UserDefaults.standard.data(forKey: "savedFocusTasks"),
           let decoded = try? JSONDecoder().decode([FocusTaskSlot].self, from: data),
           !decoded.isEmpty {
            let sanitized = decoded.map { savedTask -> FocusTaskSlot in
                var task = savedTask
                if !task.duration.isFinite || task.duration < 10 || task.duration > 180 * 60 {
                    task.duration = defaultTaskDuration
                }
                if !task.timeSpent.isFinite || task.timeSpent < 0 {
                    task.timeSpent = 0
                } else {
                    task.timeSpent = min(task.timeSpent, 365 * 24 * 60 * 60)
                }
                return task
            }

            self.tasks = sanitized
            if let firstUncompletedIdx = sanitized.firstIndex(where: { !$0.isCompleted }) {
                self.selectedTaskIndex = firstUncompletedIdx
            } else {
                self.selectedTaskIndex = 0
            }
        }
    }

    public var currentTaskIndex: Int {
        if let idx = tasks.firstIndex(where: { !$0.isCompleted }) {
            return idx
        }
        return max(0, tasks.count - 1)
    }

    public var currentTask: FocusTaskSlot? {
        guard !tasks.isEmpty, currentTaskIndex < tasks.count else { return nil }
        return tasks[currentTaskIndex]
    }

    public var hasUncompletedTasks: Bool {
        guard isTaskMode else { return true }
        return tasks.isEmpty || tasks.contains(where: { !$0.isCompleted })
    }

    public var isTaskMode: Bool {
        get { currentMode == .tasks }
        set { currentMode = newValue ? .tasks : .timer }
    }

    public var isLastTask: Bool {
        let uncompleted = tasks.filter { !$0.isCompleted }
        return uncompleted.count <= 1
    }

    public var completedTasksCount: Int {
        tasks.filter { $0.isCompleted }.count
    }

    public var totalTasksCount: Int {
        tasks.count
    }

    public var taskProgressRatio: Double {
        guard isTaskMode, !tasks.isEmpty else { return 0.0 }
        return Double(completedTasksCount) / Double(totalTasksCount)
    }

    public var currentTaskIndexFormatted: String {
        guard isTaskMode, !tasks.isEmpty else { return "" }
        if completedTasksCount >= tasks.count {
            return "\(tasks.count)/\(tasks.count)"
        }
        let currentNum = min(currentTaskIndex + 1, tasks.count)
        return "\(currentNum)/\(tasks.count)"
    }

    /// Total active time on the current task, excluding time spent paused.
    /// Earlier timer phases are accumulated in `timeSpent`; the current phase
    /// comes from countdown progress so extensions are included exactly once.
    public var currentTaskActiveTime: TimeInterval {
        guard currentTaskIndex < tasks.count else { return 0 }
        let task = tasks[currentTaskIndex]
        let currentPhase: TimeInterval
        switch state {
        case .running, .paused, .finished:
            currentPhase = max(0, duration - remainingTime)
        case .idle:
            currentPhase = 0
        }
        return max(0, task.timeSpent + currentPhase)
    }

    public var currentTaskActiveTimeFormatted: String {
        Self.formatElapsedTime(currentTaskActiveTime)
    }
    @Published public var taskQueue: [QueuedTask] = []
    @Published public var autoFlowEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(autoFlowEnabled, forKey: "autoFlowEnabled")
        }
    }
    @Published public var isHandOffActive: Bool = false
    @Published public var handOffTaskName: String = ""
    @Published public var autoFlowBannerMessage: String? = nil

    @Published public var showTaskInMenuBar: Bool = true {
        didSet {
            UserDefaults.standard.set(showTaskInMenuBar, forKey: "showTaskInMenuBar")
        }
    }

    @Published public var showTaskInHUD: Bool = false {
        didSet {
            UserDefaults.standard.set(showTaskInHUD, forKey: "showTaskInHUD")
        }
    }

    @Published public var showTaskCompletionBadgeInHUD: Bool = true {
        didSet {
            UserDefaults.standard.set(showTaskCompletionBadgeInHUD, forKey: "showTaskCompletionBadgeInHUD")
            objectWillChange.send()
        }
    }

    @Published public var showMenuBarIcon: Bool = true {
        didSet {
            UserDefaults.standard.set(showMenuBarIcon, forKey: "showMenuBarIcon")
        }
    }

    @Published public var menuBarTimerFormat: TimerFormat = .digital {
        didSet {
            UserDefaults.standard.set(menuBarTimerFormat.rawValue, forKey: "menuBarTimerFormat")
            UserDefaults.standard.set(menuBarTimerFormat.rawValue, forKey: "timerFormat")
            clock.menuBarTimerFormat = menuBarTimerFormat
            objectWillChange.send()
        }
    }

    @Published public var hudTimerFormat: TimerFormat = .digital {
        didSet {
            UserDefaults.standard.set(hudTimerFormat.rawValue, forKey: "hudTimerFormat")
            clock.hudTimerFormat = hudTimerFormat
            objectWillChange.send()
        }
    }

    public var timerFormat: TimerFormat {
        get { menuBarTimerFormat }
        set { menuBarTimerFormat = newValue }
    }

    @Published public var showLeftInMenuBar: Bool = true {
        didSet {
            UserDefaults.standard.set(showLeftInMenuBar, forKey: "showLeftInMenuBar")
            objectWillChange.send()
        }
    }

    @Published public var showLeftInHUD: Bool = true {
        didSet {
            UserDefaults.standard.set(showLeftInHUD, forKey: "showLeftInHUD")
            clock.showLeftSuffix = showLeftInHUD
            objectWillChange.send()
        }
    }

    public var showLeftSuffix: Bool {
        get { showLeftInMenuBar }
        set {
            showLeftInMenuBar = newValue
            showLeftInHUD = newValue
        }
    }

    private var timerCancellable: AnyCancellable?
    private var targetEndTime: Date?
    private var pausedRemaining: TimeInterval = 0

    // Callback when timer completes so status bar or UI can react (e.g. open popover)
    public var onTimerFinished: (() -> Void)?

    private var activityToken: NSObjectProtocol?

    public init() {
        // Check if this is the first time the user opens the app
        let hasLaunchedBefore = UserDefaults.standard.bool(forKey: "hasLaunchedBefore")

        if !hasLaunchedBefore {
            // First time opening the app: save initial factory defaults
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            UserDefaults.standard.set(true, forKey: "showFloatingHUD")
            UserDefaults.standard.set(1.2, forKey: "hudScale")
            UserDefaults.standard.set(17.0, forKey: "hudFontSize")
            UserDefaults.standard.set(1.0, forKey: "hudBadgeScale")
            UserDefaults.standard.set(30, forKey: "hudTaskCharacterLimit")
            UserDefaults.standard.set(HUDPosition.bottomCenter.rawValue, forKey: "hudPosition")
            UserDefaults.standard.set(HUDBackgroundStyle.clear.rawValue, forKey: "hudBackgroundStyle")
            UserDefaults.standard.set(1.0, forKey: "liquidGlassStrength")
            UserDefaults.standard.set(HUDFontDesign.standard.rawValue, forKey: "hudFontDesign")
            UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "cardAppearance")
            UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "menuBarAppearance")
            UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "hudAppearance")
            UserDefaults.standard.set(false, forKey: "showTaskInMenuBar")
            UserDefaults.standard.set(false, forKey: "showTaskInHUD")
            UserDefaults.standard.set(true, forKey: "showTaskCompletionBadgeInHUD")
            UserDefaults.standard.set(true, forKey: "showMenuBarIcon")
            UserDefaults.standard.set(16, forKey: "menuBarTaskCharacterLimit")
            UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "menuBarTimerFormat")
            UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "timerFormat")
            UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "hudTimerFormat")
            UserDefaults.standard.set(false, forKey: "showLeftInMenuBar")
            UserDefaults.standard.set(false, forKey: "showLeftInHUD")
            UserDefaults.standard.set(true, forKey: "soundEnabled")
            UserDefaults.standard.set("Glass", forKey: "completionSound")
            UserDefaults.standard.set(false, forKey: "autoFlowEnabled")
            UserDefaults.standard.set(25.0 * 60.0, forKey: "defaultTaskDuration")
            UserDefaults.standard.set(25.0 * 60.0, forKey: "savedSingleTimerDuration")
            UserDefaults.standard.set(TimerMode.timer.rawValue, forKey: "currentTimerMode")
            UserDefaults.standard.set([5, 25], forKey: "customPresets")
        }

        // Timer runtime state starts idle at 25:00
        self.taskName = ""
        self.duration = 25 * 60
        self.remainingTime = 25 * 60
        self.state = .idle

        // Restore all saved user settings from UserDefaults
        if let savedPresets = UserDefaults.standard.array(forKey: "customPresets") as? [Int], !savedPresets.isEmpty {
            self.presets = savedPresets.map { min(max($0, 1), Self.maximumTaskDurationMinutes) }
        } else {
            self.presets = [5, 25, 60]
        }

        if let savedCardApp = UserDefaults.standard.string(forKey: "cardAppearance"),
           let app = AppAppearance(rawValue: savedCardApp) {
            self.cardAppearance = app
        } else {
            self.cardAppearance = .system
        }

        if let savedMenuBarApp = UserDefaults.standard.string(forKey: "menuBarAppearance"),
           let app = AppAppearance(rawValue: savedMenuBarApp) {
            self.menuBarAppearance = app
        } else {
            self.menuBarAppearance = .system
        }

        if let savedHUDApp = UserDefaults.standard.string(forKey: "hudAppearance"),
           let app = AppAppearance(rawValue: savedHUDApp) {
            self.hudAppearance = app
        } else {
            self.hudAppearance = .system
        }

        if UserDefaults.standard.object(forKey: "showFloatingHUD") != nil {
            self.showFloatingHUD = UserDefaults.standard.bool(forKey: "showFloatingHUD")
        } else {
            self.showFloatingHUD = true
        }

        if UserDefaults.standard.object(forKey: "showTaskInMenuBar") != nil {
            self.showTaskInMenuBar = UserDefaults.standard.bool(forKey: "showTaskInMenuBar")
        } else {
            self.showTaskInMenuBar = false
        }

        if UserDefaults.standard.object(forKey: "showTaskInHUD") != nil {
            self.showTaskInHUD = UserDefaults.standard.bool(forKey: "showTaskInHUD")
        } else {
            self.showTaskInHUD = false
        }

        if UserDefaults.standard.object(forKey: "showTaskCompletionBadgeInHUD") != nil {
            self.showTaskCompletionBadgeInHUD = UserDefaults.standard.bool(forKey: "showTaskCompletionBadgeInHUD")
        } else {
            self.showTaskCompletionBadgeInHUD = true
        }

        if UserDefaults.standard.object(forKey: "showMenuBarIcon") != nil {
            self.showMenuBarIcon = UserDefaults.standard.bool(forKey: "showMenuBarIcon")
        } else {
            self.showMenuBarIcon = true
        }

        if let limit = UserDefaults.standard.object(forKey: "menuBarTaskCharacterLimit") as? Int, limit >= 5 && limit <= 60 {
            self.menuBarTaskCharacterLimit = limit
        } else {
            self.menuBarTaskCharacterLimit = 16
        }

        if let limit = UserDefaults.standard.object(forKey: "hudTaskCharacterLimit") as? Int, limit >= 15 && limit <= 150 {
            self.hudTaskCharacterLimit = limit
        } else {
            self.hudTaskCharacterLimit = 30
        }

        if UserDefaults.standard.object(forKey: "showLeftInMenuBar") != nil {
            self.showLeftInMenuBar = UserDefaults.standard.bool(forKey: "showLeftInMenuBar")
        } else {
            self.showLeftInMenuBar = false
        }

        if UserDefaults.standard.object(forKey: "showLeftInHUD") != nil {
            self.showLeftInHUD = UserDefaults.standard.bool(forKey: "showLeftInHUD")
        } else {
            self.showLeftInHUD = false
        }
        self.clock.showLeftSuffix = self.showLeftInHUD

        if let rawFmt = UserDefaults.standard.string(forKey: "menuBarTimerFormat"),
           let fmt = TimerFormat(rawValue: rawFmt) {
            self.menuBarTimerFormat = fmt
            self.clock.menuBarTimerFormat = fmt
        } else {
            self.menuBarTimerFormat = .digital
            self.clock.menuBarTimerFormat = .digital
        }

        if let rawFmt = UserDefaults.standard.string(forKey: "hudTimerFormat"),
           let fmt = TimerFormat(rawValue: rawFmt) {
            self.hudTimerFormat = fmt
            self.clock.hudTimerFormat = fmt
        } else {
            self.hudTimerFormat = .digital
            self.clock.hudTimerFormat = .digital
        }

        if let rawPos = UserDefaults.standard.string(forKey: "hudPosition"),
           let pos = HUDPosition(rawValue: rawPos) {
            self.hudPosition = pos
        } else {
            self.hudPosition = .bottomCenter
        }

        if let rawStyle = UserDefaults.standard.string(forKey: "hudBackgroundStyle"),
           let style = HUDBackgroundStyle(rawValue: rawStyle) {
            self.hudBackgroundStyle = style
        } else {
            self.hudBackgroundStyle = .clear
        }

        if let rawFont = UserDefaults.standard.string(forKey: "hudFontDesign"),
           let font = HUDFontDesign(rawValue: rawFont) {
            self.hudFontDesign = font
        } else {
            self.hudFontDesign = .standard
        }

        if let scale = UserDefaults.standard.object(forKey: "hudScale") as? Double, scale >= 0.4 && scale <= 3.0 {
            self.hudScale = scale
        } else {
            self.hudScale = 1.2
        }

        if let fontSize = UserDefaults.standard.object(forKey: "hudFontSize") as? Double, fontSize >= 8.0 && fontSize <= 45.0 {
            self.hudFontSize = fontSize
        } else {
            self.hudFontSize = 17.0
        }

        if let badgeScale = UserDefaults.standard.object(forKey: "hudBadgeScale") as? Double, badgeScale >= 0.4 && badgeScale <= 3.0 {
            self.hudBadgeScale = badgeScale
        } else {
            self.hudBadgeScale = 1.0
        }

        if UserDefaults.standard.object(forKey: "soundEnabled") != nil {
            self.soundEnabled = UserDefaults.standard.bool(forKey: "soundEnabled")
        } else {
            self.soundEnabled = true
        }

        if let sound = UserDefaults.standard.string(forKey: "completionSound"), !sound.isEmpty {
            self.completionSound = sound
        } else {
            self.completionSound = "Glass"
        }

        if UserDefaults.standard.object(forKey: "autoFlowEnabled") != nil {
            self.autoFlowEnabled = UserDefaults.standard.bool(forKey: "autoFlowEnabled")
        } else {
            self.autoFlowEnabled = false
        }

        if let duration = UserDefaults.standard.object(forKey: "defaultTaskDuration") as? Double,
           duration.isFinite,
           duration >= 10,
           duration <= 180 * 60 {
            self.defaultTaskDuration = duration
        } else {
            self.defaultTaskDuration = 25 * 60
        }

        if let strength = UserDefaults.standard.object(forKey: "liquidGlassStrength") as? Double, strength >= 0.10 && strength <= 2.00 {
            self.liquidGlassStrength = strength
        } else {
            self.liquidGlassStrength = 1.0
        }

        // Open on login default: true
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status != .enabled {
                try? SMAppService.mainApp.register()
            }
        }

        // Restore saved tasks across sessions
        loadSavedTasks()

        if let savedSingleDuration = UserDefaults.standard.object(forKey: "savedSingleTimerDuration") as? Double,
           savedSingleDuration.isFinite,
           savedSingleDuration >= 10,
           savedSingleDuration <= 180 * 60 {
            self.singleTimerDuration = savedSingleDuration
        } else {
            self.singleTimerDuration = 25 * 60
        }

        if let savedMode = UserDefaults.standard.string(forKey: "currentTimerMode"),
           let mode = TimerMode(rawValue: savedMode) {
            self.currentMode = mode
        } else {
            self.currentMode = .timer
        }

        if self.currentMode == .tasks && !self.tasks.isEmpty {
            let activeIdx = self.currentTaskIndex
            self.selectedTaskIndex = activeIdx
            self.taskName = self.tasks[activeIdx].title
            self.duration = self.tasks[activeIdx].duration
            self.remainingTime = self.tasks[activeIdx].duration
            self.clock.remainingTime = self.tasks[activeIdx].duration
        } else {
            self.taskName = ""
            self.duration = self.singleTimerDuration
            self.remainingTime = self.singleTimerDuration
            self.clock.remainingTime = self.singleTimerDuration
        }

        setupWakeNotification()
        setupThemeChangeNotification()
    }

    public var activePresets: [Int] { Array(presets.prefix(10)) }

    @discardableResult
    public func addPreset(minutes: Int) -> Bool {
        guard presets.count < 10, minutes > 0,
              minutes <= Self.maximumTaskDurationMinutes else { return false }
        presets.append(minutes)
        return true
    }

    /// Remove a preset (minimum 2 must remain)
    public func removePreset(at index: Int) {
        guard index >= 0 && index < presets.count && presets.count > 2 else { return }
        presets.remove(at: index)
    }

    public func updatePreset(index: Int, minutes: Int) {
        guard index >= 0 && index < presets.count, minutes > 0 else { return }
        presets[index] = min(minutes, Self.maximumTaskDurationMinutes)
    }

    // MARK: - 3-Task Slots & Sprint Queue Management

    public func selectTask(at index: Int) {
        guard index >= 0 && index < tasks.count else { return }
        selectedTaskIndex = index
    }

    public func setDurationForSelectedTask(seconds: TimeInterval) {
        let clamped = max(30, min(seconds, 180 * 60))
        if selectedTaskIndex < tasks.count {
            tasks[selectedTaskIndex].duration = clamped
        }
        if selectedTaskIndex == currentTaskIndex {
            setDuration(seconds: clamped)
        }
        objectWillChange.send()
    }

    public func setDurationForSelectedTask(minutes: Double) {
        setDurationForSelectedTask(seconds: minutes * 60)
    }

    public func setDuration(forTaskAt index: Int, minutes: Double) {
        guard index >= 0 && index < tasks.count, !tasks[index].isCompleted else { return }
        let clamped = max(60, min(minutes * 60, 180 * 60))
        tasks[index].duration = clamped
        if index == currentTaskIndex {
            setDuration(seconds: clamped)
            if state == .running {
                start()
            }
        }
        objectWillChange.send()
    }

    public func advanceToNextTask() {
        isHandOffActive = false
        autoFlowBannerMessage = nil

        let curIdx = currentTaskIndex
        if curIdx < tasks.count {
            let currentRemaining = (state == .running && targetEndTime != nil) ? max(0, targetEndTime!.timeIntervalSince(Date())) : remainingTime
            let elapsed = max(0, duration - currentRemaining)
            tasks[curIdx].timeSpent += elapsed
            tasks[curIdx].isCompleted = true
        }

        if let nextIdx = tasks.firstIndex(where: { !$0.isCompleted }) {
            let nextDuration = tasks[nextIdx].duration
            taskName = tasks[nextIdx].title
            selectedTaskIndex = nextIdx
            duration = nextDuration
            remainingTime = nextDuration
            clock.remainingTime = nextDuration
            targetEndTime = Date().addingTimeInterval(nextDuration)
            state = .running
            startTicker()
        } else {
            cancel()
        }
        objectWillChange.send()
    }

    @discardableResult
    public func addTask(title: String = "", duration: TimeInterval? = nil) -> Bool {
        currentMode = .tasks
        let requestedDuration = duration ?? defaultTaskDuration
        let taskDuration = requestedDuration.isFinite
            ? min(max(requestedDuration, 10), Self.maximumTaskDuration)
            : defaultTaskDuration
        let wasEmpty = tasks.isEmpty
        let hadNoPendingTasks = !tasks.contains(where: { !$0.isCompleted })
        let shouldActivateNewTask = wasEmpty || hadNoPendingTasks

        if shouldActivateNewTask {
            cancel()
            let newSlot = FocusTaskSlot(title: title, duration: taskDuration, isCompleted: false)
            tasks.append(newSlot)
            selectedTaskIndex = tasks.count - 1
            taskName = newSlot.title
            setDuration(seconds: taskDuration)
        } else {
            let newSlot = FocusTaskSlot(title: title, duration: taskDuration, isCompleted: false)
            tasks.append(newSlot)
            selectedTaskIndex = tasks.count - 1
        }
        objectWillChange.send()
        return true
    }

    public func switchToSingleTimerMode() {
        currentMode = .timer
        cancel()
        taskName = ""
        hasActiveTaskSession = false
        duration = singleTimerDuration
        remainingTime = singleTimerDuration
        clock.remainingTime = singleTimerDuration
        pausedRemaining = singleTimerDuration
        objectWillChange.send()
    }

    public func switchToTaskMode() {
        currentMode = .tasks
        cancel()
        if tasks.isEmpty {
            addTask()
        } else {
            let activeIdx = currentTaskIndex
            selectedTaskIndex = activeIdx
            taskName = tasks[activeIdx].title
            let taskDuration = tasks[activeIdx].duration
            duration = taskDuration
            remainingTime = taskDuration
            clock.remainingTime = taskDuration
            pausedRemaining = taskDuration
        }
        objectWillChange.send()
    }

    public func removeTask(at index: Int) {
        guard index >= 0 && index < tasks.count else { return }
        let wasCurrent = (index == currentTaskIndex)
        let wasRunning = (state == .running)
        tasks.remove(at: index)

        if tasks.isEmpty {
            let newSlot = FocusTaskSlot(title: "", duration: defaultTaskDuration, isCompleted: false)
            tasks = [newSlot]
            taskName = ""
            selectedTaskIndex = 0
            cancel()
            setDuration(seconds: defaultTaskDuration)
        } else if wasCurrent {
            let newIdx = currentTaskIndex
            selectedTaskIndex = newIdx
            taskName = tasks[newIdx].title
            setDuration(seconds: tasks[newIdx].duration)
            if wasRunning && !tasks[newIdx].isCompleted {
                start()
            }
        } else {
            if index < selectedTaskIndex {
                selectedTaskIndex -= 1
            } else if selectedTaskIndex >= tasks.count {
                selectedTaskIndex = max(0, tasks.count - 1)
            }
        }
        objectWillChange.send()
    }

    // MARK: - Task Reordering

    /// Reorders a task from source index to destination index smoothly
    public func moveTask(from source: Int, to destination: Int) {
        guard source >= 0, source < tasks.count,
              destination >= 0, destination < tasks.count,
              source != destination else { return }

        let oldCurrentTaskId = currentTask?.id
        let selectedTaskId = (selectedTaskIndex < tasks.count) ? tasks[selectedTaskIndex].id : nil

        var reordered = tasks
        let item = reordered.remove(at: source)
        reordered.insert(item, at: destination)
        tasks = reordered

        // Restore selected index based on task identity
        if let selId = selectedTaskId, let newSelIdx = tasks.firstIndex(where: { $0.id == selId }) {
            selectedTaskIndex = newSelIdx
        }

        let newCurrentIdx = currentTaskIndex
        guard newCurrentIdx < tasks.count else {
            objectWillChange.send()
            return
        }

        let newCurrentTask = tasks[newCurrentIdx]
        let hasCurrentTaskChanged = (newCurrentTask.id != oldCurrentTaskId)

        if hasCurrentTaskChanged {
            taskName = newCurrentTask.title
            let newDuration = newCurrentTask.duration

            if autoFlowEnabled && !newCurrentTask.isCompleted {
                // Auto Flow is on: auto-start timer for the new current task
                cancel()
                duration = newDuration
                remainingTime = newDuration
                clock.remainingTime = newDuration
                pausedRemaining = newDuration
                start()
            } else {
                // Auto Flow is off: stop timer and change to the new current task
                cancel()
                duration = newDuration
                remainingTime = newDuration
                clock.remainingTime = newDuration
                pausedRemaining = newDuration
            }
        } else {
            // Current task remained the same (e.g. reordering upcoming queue items)
            taskName = newCurrentTask.title
            if state == .idle {
                let newDuration = newCurrentTask.duration
                duration = newDuration
                remainingTime = newDuration
                clock.remainingTime = newDuration
            }
        }

        objectWillChange.send()
    }

    /// Moves tasks using IndexSet
    public func moveTasks(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let sourceIndex = source.first else { return }
        let targetIndex = destination > sourceIndex ? destination - 1 : destination
        moveTask(from: sourceIndex, to: targetIndex)
    }

    public func clearAllTasks() {
        if tasks.count > 1 {
            tasks.removeSubrange(1...)
        }
        if !tasks.isEmpty {
            tasks[0].title = ""
            tasks[0].duration = defaultTaskDuration
            tasks[0].isCompleted = false
            tasks[0].timeSpent = 0
        } else {
            tasks = [FocusTaskSlot(title: "", duration: defaultTaskDuration, isCompleted: false)]
        }
        selectedTaskIndex = 0
        taskName = ""
        duration = defaultTaskDuration
        cancel()
        objectWillChange.send()
    }

    public func completeTask(at index: Int) {
        guard index < tasks.count else { return }
        let wasCurrent = (index == currentTaskIndex)
        let isNowCompleting = !tasks[index].isCompleted

        if isNowCompleting {
            playCompletionSound()
            if !tasks.isEmpty {
                hasActiveTaskSession = true
            }

            if wasCurrent {
                // Record total time used from starting to pressing complete
                let currentRemaining = (state == .running && targetEndTime != nil) ? max(0, targetEndTime!.timeIntervalSince(Date())) : remainingTime
                let elapsed = max(0, duration - currentRemaining)
                tasks[index].timeSpent += elapsed
                tasks[index].isCompleted = true

                if let nextIdx = tasks.firstIndex(where: { !$0.isCompleted }) {
                    let nextDuration = tasks[nextIdx].duration
                    taskName = tasks[nextIdx].title
                    selectedTaskIndex = nextIdx
                    duration = nextDuration
                    remainingTime = nextDuration
                    clock.remainingTime = nextDuration

                    // A checkmark is an explicit request to advance, so the next
                    // task starts regardless of Auto-Flow. Auto-Flow only controls
                    // what happens when a timer reaches zero on its own.
                    isHandOffActive = false
                    autoFlowBannerMessage = nil
                    targetEndTime = Date().addingTimeInterval(nextDuration)
                    state = .running
                    startTicker()
                } else {
                    hasActiveTaskSession = false
                    cancel()
                }
            } else {
                // Completed a non-current task: current task and its running timer continue uninterrupted!
                tasks[index].isCompleted = true
                if completedTasksCount >= tasks.count {
                    hasActiveTaskSession = false
                    cancel()
                }
            }
        } else {
            // Task unchecked: reset timeSpent
            let previousActiveIdx = currentTaskIndex
            tasks[index].isCompleted = false
            tasks[index].timeSpent = 0
            let newActiveIdx = currentTaskIndex

            // If the active task changed (e.g. unchecking a higher task took over active status)
            // or if the timer was idle, update the timer to the active task's duration.
            if newActiveIdx != previousActiveIdx || state != .running {
                selectedTaskIndex = newActiveIdx
                taskName = tasks[newActiveIdx].title
                let taskDuration = tasks[newActiveIdx].duration
                duration = taskDuration
                remainingTime = taskDuration
                clock.remainingTime = taskDuration

                if autoFlowEnabled && state == .running {
                    targetEndTime = Date().addingTimeInterval(taskDuration)
                    startTicker()
                } else {
                    cancel()
                }
            }
        }
        objectWillChange.send()
    }

    public func completeCurrentTask() {
        let idx = currentTaskIndex
        guard idx < tasks.count else { return }
        completeTask(at: idx)
    }

    @discardableResult
    public func enqueueTask(title: String, duration: TimeInterval) -> Bool {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, taskQueue.count < 3 else { return false }
        taskQueue.append(QueuedTask(title: clean, duration: duration))
        return true
    }

    public func removeQueuedTask(at index: Int) {
        guard index >= 0 && index < taskQueue.count else { return }
        taskQueue.remove(at: index)
    }

    public func removeQueuedTask(id: UUID) {
        taskQueue.removeAll { $0.id == id }
    }

    public func startNextQueuedTask() {
        advanceToNextTask()
    }

    public func snoozeCurrentTask(minutes: Double = 5.0) {
        isHandOffActive = false
        autoFlowBannerMessage = nil
        let cur = currentTaskIndex
        if cur < tasks.count {
            let currentRemaining = (state == .running && targetEndTime != nil) ? max(0, targetEndTime!.timeIntervalSince(Date())) : remainingTime
            let elapsed = max(0, duration - currentRemaining)
            tasks[cur].timeSpent += elapsed
            tasks[cur].duration += minutes * 60
            tasks[cur].isCompleted = false
            selectedTaskIndex = cur
            taskName = tasks[cur].title
        }
        let clamped = max(10, min(minutes * 60, 180 * 60))
        duration = clamped
        remainingTime = clamped
        clock.remainingTime = clamped
        start()
        objectWillChange.send()
    }

    public func takeBreak(minutes: Double = 5.0) {
        isHandOffActive = false
        autoFlowBannerMessage = nil
        let clamped = max(10, min(minutes * 60, 180 * 60))
        duration = clamped
        remainingTime = clamped
        clock.remainingTime = clamped
        taskName = "Break"
        start()
        objectWillChange.send()
    }

    public func dismissHandOff() {
        isHandOffActive = false
        autoFlowBannerMessage = nil
        cancel()
    }

    public var isCardDark: Bool {
        isDarkMode(for: cardAppearance)
    }

    public var cardColorScheme: ColorScheme? {
        colorScheme(for: cardAppearance)
    }

    public var isHUDDark: Bool {
        isDarkMode(for: hudAppearance)
    }

    public var hudColorScheme: ColorScheme? {
        colorScheme(for: hudAppearance)
    }

    public var isDarkMode: Bool {
        isCardDark
    }

    public var colorScheme: ColorScheme? {
        cardColorScheme
    }

    public func colorScheme(for appearance: AppAppearance) -> ColorScheme? {
        switch appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    public func isDarkMode(for appearance: AppAppearance) -> Bool {
        switch appearance {
        case .dark:
            return true
        case .light:
            return false
        case .system:
            if let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) {
                return match == .darkAqua
            }
            return false
        }
    }

    private func setupThemeChangeNotification() {
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                if self?.appAppearance == .system {
                    self?.objectWillChange.send()
                }
            }
        }
    }

    private func setupWakeNotification() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWake()
            }
        }
    }

    private func handleSystemWake() {
        guard state == .running, let target = targetEndTime else { return }
        let now = Date()
        let diff = target.timeIntervalSince(now)
        if diff <= 0 {
            finishTimer()
        } else {
            remainingTime = diff
            clock.remainingTime = diff
        }
    }

    public var formattedRemainingTime: String {
        formatMenuBarTime(remainingTime, showLeftSuffix: showLeftInMenuBar)
    }

    public var menuBarFormattedTime: String {
        formatMenuBarTime(remainingTime, showLeftSuffix: showLeftInMenuBar)
    }

    public var hudFormattedTime: String {
        formatHUDTime(remainingTime, showLeftSuffix: showLeftInHUD)
    }

    public var rawFormattedRemainingTime: String {
        TimerModel.format(remainingTime, format: menuBarTimerFormat, showLeftSuffix: false)
    }

    public var formattedDuration: String {
        TimerModel.format(duration, format: menuBarTimerFormat, showLeftSuffix: false)
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        let elapsed = duration - remainingTime
        return min(max(elapsed / duration, 0.0), 1.0)
    }

    public var remainingProgress: Double {
        guard duration > 0 else { return 0 }
        return min(max(remainingTime / duration, 0.0), 1.0)
    }

    public static func format(_ interval: TimeInterval, format: TimerFormat, showLeftSuffix: Bool = false) -> String {
        let totalSeconds = max(0, Int(ceil(interval)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        let formatted: String
        switch format {
        case .digital:
            if hours > 0 {
                formatted = String(format: "%d:%02d:%02d", hours, minutes, seconds)
            } else {
                formatted = String(format: "%02d:%02d", minutes, seconds)
            }
        case .units:
            var parts: [String] = []
            if hours > 0 {
                parts.append("\(hours)h")
            }
            if minutes > 0 {
                parts.append("\(minutes)m")
            }
            if hours > 0 || minutes > 0 {
                parts.append(String(format: "%02ds", seconds))
            } else {
                parts.append("\(seconds)s")
            }
            formatted = parts.joined(separator: " ")
        }

        if showLeftSuffix {
            return "\(formatted) left"
        } else {
            return formatted
        }
    }

    public func formatTime(_ interval: TimeInterval, showLeftSuffix: Bool? = nil) -> String {
        TimerModel.format(interval, format: menuBarTimerFormat, showLeftSuffix: showLeftSuffix ?? showLeftInMenuBar)
    }

    nonisolated public static func formatMinutesToHoursMinutes(_ mins: Int) -> String {
        guard mins > 0 else { return "\(mins)m" }
        if mins < 60 {
            return "\(mins)m"
        } else {
            let h = mins / 60
            let m = mins % 60
            return m > 0 ? "\(h)h\(m)m" : "\(h)h"
        }
    }

    nonisolated public static func formatElapsedTime(_ interval: TimeInterval) -> String {
        let safeInterval = interval.isFinite ? min(max(interval, 0), 365 * 24 * 60 * 60) : 0
        let totalSeconds = Int(round(safeInterval))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    nonisolated public static func parseDurationInputToMinutes(_ input: String) -> Double? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let direct = Double(trimmed), direct > 0 {
            return direct
        }
        var totalMinutes: Double = 0
        var matched = false
        if let hRange = trimmed.range(of: "h") {
            let hStr = String(trimmed[..<hRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            if let h = Double(hStr) {
                totalMinutes += h * 60
                matched = true
            }
            let remainder = String(trimmed[hRange.upperBound...]).replacingOccurrences(of: "m", with: "").trimmingCharacters(in: .whitespaces)
            if !remainder.isEmpty, let m = Double(remainder) {
                totalMinutes += m
            }
        } else if trimmed.hasSuffix("m") {
            let mStr = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
            if let m = Double(mStr) {
                totalMinutes += m
                matched = true
            }
        }
        return (matched && totalMinutes > 0) ? totalMinutes : nil
    }

    nonisolated public static func capitalizeFirstLetter(_ text: String, fallback: String = "") -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return fallback }
        return first.uppercased() + trimmed.dropFirst()
    }

    public func formatMenuBarTime(_ interval: TimeInterval, showLeftSuffix: Bool? = nil) -> String {
        TimerModel.format(interval, format: menuBarTimerFormat, showLeftSuffix: showLeftSuffix ?? showLeftInMenuBar)
    }

    public func formatHUDTime(_ interval: TimeInterval, showLeftSuffix: Bool? = nil) -> String {
        TimerModel.format(interval, format: hudTimerFormat, showLeftSuffix: showLeftSuffix ?? showLeftInHUD)
    }

    public func start() {
        guard hasUncompletedTasks else { return }

        if !tasks.isEmpty {
            hasActiveTaskSession = true
        }

        if state == .paused {
            resume()
            return
        }

        if remainingTime <= 0 {
            remainingTime = duration
        }

        targetEndTime = Date().addingTimeInterval(remainingTime)
        state = .running
        startTicker()
    }

    public func pause() {
        guard state == .running else { return }
        pausedRemaining = remainingTime
        state = .paused
        timerCancellable?.cancel()
        timerCancellable = nil
    }

    public func resume() {
        guard state == .paused else { return }
        guard hasUncompletedTasks else { return }
        targetEndTime = Date().addingTimeInterval(pausedRemaining)
        state = .running
        startTicker()
    }

    public func togglePlayPause() {
        if state == .running {
            pause()
        } else {
            guard hasUncompletedTasks else { return }
            start()
        }
    }

    public func cancel() {
        timerCancellable?.cancel()
        timerCancellable = nil
        state = .idle
        remainingTime = duration
        clock.remainingTime = duration
        pausedRemaining = duration
        targetEndTime = nil
        isHandOffActive = false
        autoFlowBannerMessage = nil
        hasActiveTaskSession = false
    }

    public func restart() {
        guard hasUncompletedTasks else { return }
        if !tasks.isEmpty && currentTaskIndex < tasks.count && state != .idle {
            let currentRemaining: TimeInterval
            if state == .running, let targetEndTime {
                currentRemaining = max(0, targetEndTime.timeIntervalSinceNow)
            } else {
                currentRemaining = remainingTime
            }
            let elapsed = max(0, duration - currentRemaining)
            tasks[currentTaskIndex].timeSpent += elapsed
            selectedTaskIndex = currentTaskIndex
            taskName = tasks[currentTaskIndex].title
            hasActiveTaskSession = true
        }
        timerCancellable?.cancel()
        timerCancellable = nil
        remainingTime = duration
        clock.remainingTime = duration
        pausedRemaining = duration
        targetEndTime = Date().addingTimeInterval(duration)
        isHandOffActive = false
        autoFlowBannerMessage = nil
        state = .running
        startTicker()
    }

    public func setDuration(seconds: TimeInterval) {
        let clamped = max(10, min(seconds, 180 * 60)) // between 10s and 3 hours
        duration = clamped
        if currentMode == .tasks {
            let idx = currentTaskIndex
            if idx < tasks.count {
                tasks[idx].duration = clamped
            }
        } else {
            singleTimerDuration = clamped
        }
        if state == .running {
            // Replacing an active task timer means the visible countdown and
            // its deadline both move to the newly selected time immediately.
            remainingTime = clamped
            targetEndTime = Date().addingTimeInterval(clamped)
        } else if state == .idle || state == .finished {
            remainingTime = clamped
        } else if state == .paused {
            remainingTime = clamped
            pausedRemaining = clamped
        }
    }

    public func setDuration(minutes: Double) {
        setDuration(seconds: minutes * 60)
    }

    private func startTicker() {
        timerCancellable?.cancel()
        timerCancellable = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.tick()
            }
    }

    private func tick() {
        guard state == .running, let target = targetEndTime else { return }
        let now = Date()
        let diff = target.timeIntervalSince(now)

        if diff <= 0 {
            finishTimer()
        } else {
            remainingTime = diff
            clock.remainingTime = diff
        }
    }

    /// Developer aid that exercises the same completion path as a naturally elapsed timer.
    public func finishCurrentTimerForTesting() {
        guard state == .running || state == .paused else { return }
        finishTimer()
    }

    private func finishTimer() {
        timerCancellable?.cancel()
        timerCancellable = nil
        remainingTime = 0
        clock.remainingTime = 0
        targetEndTime = nil
        state = .finished
        timerDidFinish()
    }

    private func timerDidFinish() {
        if isTaskMode {
            hasActiveTaskSession = true
        }
        let cleanTask = (isTaskMode && currentTaskIndex < tasks.count ? tasks[currentTaskIndex].title : taskName).trimmingCharacters(in: .whitespacesAndNewlines)
        handOffTaskName = cleanTask.isEmpty ? "Focus Session" : cleanTask

        if soundEnabled {
            playCompletionSound()
        }

        // Keep single timers in the finished state until the user dismisses the
        // completion screen. Resetting immediately made the menu-bar popover
        // open on its idle screen instead of showing that time had expired.
        if !isTaskMode {
            isHandOffActive = false
            autoFlowBannerMessage = nil
            onTimerFinished?()
            return
        }

        // Auto-Flow mode check with queued tasks
        let curIdx = currentTaskIndex
        let hasNextTask = tasks.indices.contains(where: { $0 != curIdx && !tasks[$0].isCompleted })
        if autoFlowEnabled && hasNextTask {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self else { return }
                self.autoFlowBannerMessage = nil
                self.advanceToNextTask()
            }
        } else {
            isHandOffActive = true
            onTimerFinished?()
        }
    }

    public func playCompletionSound() {
        guard soundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name(completionSound)) {
            sound.play()
        } else if let fallback = NSSound(named: "Glass") {
            fallback.play()
        } else {
            NSSound.beep()
        }
    }

    public func testSound(_ name: String) {
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    public func resetAllSettingsToDefaults() {
        // Timer mode
        currentMode = .timer
        singleTimerDuration = 25 * 60
        duration = 25 * 60
        remainingTime = 25 * 60
        clock.remainingTime = 25 * 60

        // Tasks settings
        autoFlowEnabled = false
        defaultTaskDuration = 25 * 60

        // HUD settings
        showFloatingHUD = true
        showTaskInHUD = false
        showTaskCompletionBadgeInHUD = true
        hudTaskCharacterLimit = 30
        showLeftInHUD = false
        hudTimerFormat = .digital
        hudPosition = .bottomCenter
        hudAppearance = .system
        hudBackgroundStyle = .clear
        hudFontDesign = .standard
        hudScale = 1.2
        hudFontSize = 17.0
        hudBadgeScale = 1.0
        liquidGlassStrength = 1.0

        // Menu bar settings
        showTaskInMenuBar = false
        menuBarTaskCharacterLimit = 16
        showLeftInMenuBar = false
        showMenuBarIcon = true
        menuBarTimerFormat = .digital
        cardAppearance = .system
        menuBarAppearance = .system
        soundEnabled = true
        completionSound = "Glass"
        presets = [5, 25]

        // Persist all defaults to UserDefaults
        UserDefaults.standard.set(TimerMode.timer.rawValue, forKey: "currentTimerMode")
        UserDefaults.standard.set(25.0 * 60.0, forKey: "savedSingleTimerDuration")
        UserDefaults.standard.set(false, forKey: "autoFlowEnabled")
        UserDefaults.standard.set(25.0 * 60.0, forKey: "defaultTaskDuration")
        UserDefaults.standard.set(true, forKey: "showFloatingHUD")
        UserDefaults.standard.set(false, forKey: "showTaskInHUD")
        UserDefaults.standard.set(true, forKey: "showTaskCompletionBadgeInHUD")
        UserDefaults.standard.set(30, forKey: "hudTaskCharacterLimit")
        UserDefaults.standard.set(false, forKey: "showLeftInHUD")
        UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "hudTimerFormat")
        UserDefaults.standard.set(HUDPosition.bottomCenter.rawValue, forKey: "hudPosition")
        UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "hudAppearance")
        UserDefaults.standard.set(HUDBackgroundStyle.clear.rawValue, forKey: "hudBackgroundStyle")
        UserDefaults.standard.set(HUDFontDesign.standard.rawValue, forKey: "hudFontDesign")
        UserDefaults.standard.set(1.2, forKey: "hudScale")
        UserDefaults.standard.set(17.0, forKey: "hudFontSize")
        UserDefaults.standard.set(1.0, forKey: "hudBadgeScale")
        UserDefaults.standard.set(1.0, forKey: "liquidGlassStrength")
        UserDefaults.standard.set(false, forKey: "showTaskInMenuBar")
        UserDefaults.standard.set(16, forKey: "menuBarTaskCharacterLimit")
        UserDefaults.standard.set(false, forKey: "showLeftInMenuBar")
        UserDefaults.standard.set(true, forKey: "showMenuBarIcon")
        UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "menuBarTimerFormat")
        UserDefaults.standard.set(TimerFormat.digital.rawValue, forKey: "timerFormat")
        UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "cardAppearance")
        UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: "menuBarAppearance")
        UserDefaults.standard.set(true, forKey: "soundEnabled")
        UserDefaults.standard.set("Glass", forKey: "completionSound")
        UserDefaults.standard.set([5, 25], forKey: "customPresets")

        objectWillChange.send()
    }

}
