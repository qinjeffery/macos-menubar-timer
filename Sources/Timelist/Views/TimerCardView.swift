import SwiftUI
import AppKit

public struct TimerCardView: View {
    @ObservedObject var timerModel: TimerModel
    @State private var isHoveringCancel: Bool = false
    @State private var isHoveringRestart: Bool = false
    @State private var isHoveringControl: Bool = false
    @State private var isHoveringMore: Bool = false
    @State private var isShowingSettings: Bool = false
    @State private var isHoveringAddTask: Bool = false
    @State private var isHoveringClearAll: Bool = false
    @State private var hoveredModeTab: String? = nil
    @Namespace private var modePickerNamespace
    @State private var hoveringCompleteTaskId: UUID? = nil
    @State private var isHoveringNext: Bool = false
    @State private var hoveredTaskId: UUID? = nil
    @State private var hoveringDeleteTaskId: UUID? = nil
    @State private var hoveredPreset: Int? = nil
    @State private var draggedTaskId: UUID? = nil
    @State private var dragOffset: CGFloat = 0
    @State private var dragTargetIndex: Int? = nil
    @State private var hoveredDragHandleTaskId: UUID? = nil
    @State private var isCursorOpenHand: Bool = false
    @State private var isCursorClosedHand: Bool = false
    @FocusState private var focusedTaskIndex: Int?

    public init(timerModel: TimerModel) {
        self.timerModel = timerModel
    }

    private var cardHeight: CGFloat {
        if timerModel.state == .finished || timerModel.isHandOffActive || !timerModel.isTaskMode || timerModel.tasks.count <= 1 {
            return 186
        } else {
            let additionalTasks = min(6, timerModel.tasks.count - 1)
            return 186 + CGFloat(additionalTasks) * 36
        }
    }

    private var cardWidth: CGFloat {
        360
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if timerModel.isTaskMode && timerModel.isHandOffActive {
                SprintHandOffView(timerModel: timerModel)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else if !timerModel.isTaskMode && timerModel.state == .finished {
                SingleTimerFinishedView(timerModel: timerModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                mainTimerContent
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(width: cardWidth, height: cardHeight, alignment: .top)
        .background(
            LiquidGlassSurface(
                shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                isDark: timerModel.isCardDark,
                strength: CGFloat(timerModel.liquidGlassStrength),
                contrast: 0.45
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .preferredColorScheme(timerModel.cardColorScheme)
        .environment(\.colorScheme, timerModel.isCardDark ? .dark : .light)
        .animation(.easeInOut(duration: 0.22), value: timerModel.tasks.count)
        .animation(.easeInOut(duration: 0.22), value: timerModel.isTaskMode)
        .animation(.easeInOut(duration: 0.22), value: timerModel.state == .idle)
        .animation(.easeInOut(duration: 0.22), value: timerModel.state == .finished)
        .animation(.easeInOut(duration: 0.22), value: timerModel.isHandOffActive)
        .animation(.easeInOut(duration: 0.22), value: timerModel.isCardDark)
    }

    private var mainTimerContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Top Controls (Cancel/Restart when active, Settings ...)
            topControlRow

            if !timerModel.isTaskMode {
                // 1. Slider ruler time selector feature on top
                RulerScrubberView(timerModel: timerModel)
                    .padding(.top, 2)
                    .padding(.bottom, 2)

                // 2. Quick time presets under the ruler (start on click)
                quickPresetsRow

                Spacer(minLength: 0)
            } else {
                // Task Slots & Queue Management.
                ZStack {
                    taskQueueSection

                }

                Spacer(minLength: 0)
            }

            // Bottom Row: Action (start/pause) + Large Typography Countdown
            ZStack {
                bottomActionAndCountdownRow

            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.2), value: timerModel.isTaskMode)
    }

    private func formatPresetTime(_ minutes: Int) -> String {
        guard minutes > 0 else { return "\(minutes)m" }
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        if hours > 0 {
            if remainingMinutes > 0 {
                return "\(hours)h\(remainingMinutes)m"
            } else {
                return "\(hours)h"
            }
        } else {
            return "\(minutes)m"
        }
    }

    private var quickPresetsRow: some View {
        let isRunning = timerModel.state == .running
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(timerModel.activePresets, id: \.self) { mins in
                    let isSelected = Int(round(timerModel.duration / 60)) == mins
                    let formattedTime = formatPresetTime(mins)
                    Button(action: {
                        guard !isRunning else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            timerModel.setDuration(minutes: Double(mins))
                            if timerModel.state == .idle || timerModel.state == .finished {
                                timerModel.start()
                            }
                        }
                    }) {
                        Text(formattedTime)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundColor(
                                isRunning
                                    ? .secondary.opacity(0.35)
                                    : (isSelected ? .primary : (hoveredPreset == mins ? .primary : .secondary.opacity(0.85)))
                            )
                            .fixedSize()
                            .padding(.horizontal, 4)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                    .disabled(isRunning)
                    .onHover { isHovered in
                        if !isRunning {
                            hoveredPreset = isHovered ? mins : nil
                        }
                    }
                    .help(isRunning ? "Timer is running" : (timerModel.state == .paused ? "Set to \(formattedTime)" : "Start \(formattedTime) timer"))
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .allowsHitTesting(!isRunning)
        .frame(height: 28)
        .padding(.horizontal, 2)
    }

    private var modeSegmentedPicker: some View {
        let isTasksSelected = timerModel.isTaskMode

        return HStack(spacing: 16) {
            // Timer Tab
            Button(action: {
                guard isTasksSelected else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    timerModel.switchToSingleTimerMode()
                }
            }) {
                VStack(spacing: 3.5) {
                    Text("Timer")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(!isTasksSelected ? .primary : .primary.opacity(hoveredModeTab == "timer" ? 0.75 : 0.45))

                    if !isTasksSelected {
                        Circle()
                            .fill(Color.primary.opacity(0.9))
                            .frame(width: 4, height: 4)
                            .matchedGeometryEffect(id: "activeModeUnderlineDot", in: modePickerNamespace)
                    } else {
                        Circle()
                            .fill(Color.clear)
                            .frame(width: 4, height: 4)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .onHover { isHovered in
                hoveredModeTab = isHovered ? "timer" : nil
            }
            .help("Switch to timer mode")

            // Tasks Tab
            Button(action: {
                guard !isTasksSelected else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    timerModel.switchToTaskMode()
                }

                DispatchQueue.main.async {
                    focusedTaskIndex = 0
                }

            }) {
                HStack(spacing: 0) {
                    // Inner VStack keeps the dot centered under "Tasks" only
                    VStack(spacing: 3.5) {
                        Text("Tasks")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(isTasksSelected ? .primary : .primary.opacity(hoveredModeTab == "tasks" ? 0.75 : 0.45))

                        if isTasksSelected {
                            Circle()
                                .fill(Color.primary.opacity(0.9))
                                .frame(width: 4, height: 4)
                                .matchedGeometryEffect(id: "activeModeUnderlineDot", in: modePickerNamespace)
                        } else {
                            Circle()
                                .fill(Color.clear)
                                .frame(width: 4, height: 4)
                        }
                    }

                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .onHover { isHovered in
                hoveredModeTab = isHovered ? "tasks" : nil
            }
            .help("Switch to tasks mode")
        }
        .padding(.horizontal, 2)
    }

    private var topControlRow: some View {
        return HStack(alignment: .center) {
            if timerModel.state != .idle {
                HStack(spacing: 8) {
                    // Cancel button - subtle secondary
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            timerModel.cancel()
                        }
                    }) {
                        Text("Cancel")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(isHoveringCancel ? .primary : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isHoveringCancel ? Color.white.opacity(0.08) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                    .onHover { isHoveringCancel = $0 }

                    // Restart button - subtle secondary
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            timerModel.restart()
                        }
                    }) {
                        Text("Restart")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(isHoveringRestart ? .primary : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isHoveringRestart ? Color.white.opacity(0.08) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                    .onHover { isHoveringRestart = $0 }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.96)),
                    removal: .opacity
                ))
            } else {
                modeSegmentedPicker
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity
                    ))
            }

            Spacer()

            // More / Settings Button (...)
            Button(action: {
                isShowingSettings.toggle()
            }) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(isHoveringMore ? .primary : .secondary.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .background(
                        Circle()
                            .fill(isHoveringMore ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .fixedSize()
            .onHover { isHoveringMore = $0 }
            .popover(isPresented: $isShowingSettings, arrowEdge: .trailing) {
                SettingsPopoverView(
                    timerModel: timerModel,
                    defaultTab: 0,
                    onClose: { isShowingSettings = false }
                )
            }
        }
        .frame(height: 26)
        .padding(.horizontal, 2)
        .animation(.easeInOut(duration: 0.22), value: timerModel.state == .idle)
    }

    // Task Slots & Queue Management
    private var tasksListHeight: CGFloat {
        let count = timerModel.tasks.count
        let rowPitch: CGFloat = 36.0
        let visibleRows = min(7, max(1, count))
        return CGFloat(visibleRows) * rowPitch
    }

    private func taskRowVerticalOffset(for taskId: UUID, currentIndex: Int) -> CGFloat {
        guard let draggedId = draggedTaskId,
              let draggedOriginalIndex = timerModel.tasks.firstIndex(where: { $0.id == draggedId }),
              let targetIndex = dragTargetIndex else {
            return 0
        }
        if taskId == draggedId {
            return dragOffset
        }
        let rowPitch: CGFloat = 36.0
        if targetIndex > draggedOriginalIndex {
            if currentIndex > draggedOriginalIndex && currentIndex <= targetIndex {
                return -rowPitch
            }
        } else if targetIndex < draggedOriginalIndex {
            if currentIndex >= targetIndex && currentIndex < draggedOriginalIndex {
                return rowPitch
            }
        }
        return 0
    }

    private func taskRowZIndex(for taskId: UUID, currentIndex: Int) -> Double {
        if draggedTaskId == taskId {
            return 100
        }
        return Double(50 - currentIndex)
    }

    private func scrollToTop(proxy: ScrollViewProxy) {
        guard let firstId = timerModel.tasks.first?.id else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(firstId, anchor: .top)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            proxy.scrollTo(firstId, anchor: .top)
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        guard let lastId = timerModel.tasks.last?.id else { return }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.22)) {
                proxy.scrollTo(lastId, anchor: .bottom)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo(lastId, anchor: .bottom)
            }
        }
    }

    private func scrollTaskIntoView(taskId: UUID, proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.20)) {
                proxy.scrollTo(taskId, anchor: .bottom)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo(taskId, anchor: .bottom)
            }
        }
    }

    private var taskQueueSection: some View {
        ScrollViewReader { scrollProxy in
            VStack(alignment: .leading, spacing: 2) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(timerModel.tasks.enumerated()), id: \.element.id) { index, task in
                            taskRowView(task: task, index: index)
                                .id(task.id)
                                .offset(y: taskRowVerticalOffset(for: task.id, currentIndex: index))
                                .zIndex(taskRowZIndex(for: task.id, currentIndex: index))
                                .animation(draggedTaskId == task.id ? nil : .spring(response: 0.25, dampingFraction: 0.82), value: dragTargetIndex)
                                .transition(.opacity)
                        }
                    }
                    .coordinateSpace(name: "taskQueueArea")
                    .padding(.vertical, 2)
                }
                .id(timerModel.tasks.count <= 7 ? "compactTasks" : "scrollingTasks")
                .scrollDisabled(timerModel.tasks.count <= 7 || draggedTaskId != nil)
                .frame(height: tasksListHeight, alignment: .top)
                .onChange(of: timerModel.tasks.count) { newCount in
                    if newCount <= 7 {
                        scrollToTop(proxy: scrollProxy)
                    } else {
                        scrollToBottom(proxy: scrollProxy)
                    }
                }
                .onChange(of: focusedTaskIndex) { newIndex in
                    if let newIndex = newIndex {
                        timerModel.selectTask(at: newIndex)
                        if newIndex >= 6 && newIndex < timerModel.tasks.count {
                            let taskId = timerModel.tasks[newIndex].id
                            scrollTaskIntoView(taskId: taskId, proxy: scrollProxy)
                        }
                    }
                }

                // Unified Secondary Utility Toolbar (+ Add Task, Clear All, Auto-Flow)
                utilityToolbar
            }
        }
    }

    private var utilityToolbar: some View {
        return HStack(alignment: .center) {
            // Secondary utility actions: + Add Task & Clear All
            HStack(spacing: 5) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        _ = timerModel.addTask()
                    }
                    DispatchQueue.main.async {
                        focusedTaskIndex = timerModel.tasks.count - 1
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .medium))
                        Text("Add Task")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(isHoveringAddTask ? .primary : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isHoveringAddTask ? Color.white.opacity(0.08) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isHoveringAddTask ? Color.white.opacity(0.14) : Color.white.opacity(0.06), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
                .onHover { isHoveringAddTask = $0 }

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        focusedTaskIndex = nil
                        timerModel.clearAllTasks()
                    }
                }) {
                    HStack(spacing: 3.5) {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .medium))
                        Text("Clear")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(isHoveringClearAll ? Color(red: 1.0, green: 0.35, blue: 0.35) : .secondary.opacity(0.75))
                    .animation(.easeInOut(duration: 0.15), value: isHoveringClearAll)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
                .onHover { isHoveringClearAll = $0 }
                .help("Clear all tasks and reset to the default duration")
            }

            Spacer()

            // Auto-Flow utility toggle
            autoFlowButton
        }
        .padding(.horizontal, 2)
        .padding(.top, 3)
        .padding(.bottom, 2)
    }

    private var autoFlowButton: some View {
        let isEnabled = timerModel.autoFlowEnabled
        let tint = isEnabled
            ? Color(red: 1.0, green: 0.52, blue: 0.08)
            : Color(red: 0.56, green: 0.30, blue: 0.10)

        return Toggle(isOn: Binding(
            get: { timerModel.autoFlowEnabled },
            set: { enabled in

                timerModel.autoFlowEnabled = enabled

            }
        )) {
            Label {
                Text("Auto-Flow")
                    .font(.system(size: 11.5, weight: timerModel.autoFlowEnabled ? .semibold : .medium))
            } icon: {
                Image(systemName: timerModel.autoFlowEnabled ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .tint(tint)
        .disableDefaultFocusRing()
        .animation(.easeInOut(duration: 0.15), value: timerModel.autoFlowEnabled)
        .help(timerModel.autoFlowEnabled ? "Auto-Flow is on: automatically starts the next task" : "Enable Auto-Flow to automatically start tasks")
    }

    private func isTaskCompleted(task: FocusTaskSlot) -> Bool {
        return task.isCompleted
    }

    private func isCurrentPendingTask(task: FocusTaskSlot) -> Bool {
        return task.id == timerModel.currentTask?.id && !task.isCompleted
    }

    private func taskNumberColor(isCompleted: Bool, isCurrent: Bool, isRunning: Bool) -> Color {
        if isCompleted { return .secondary.opacity(0.40) }
        if isCurrent {
            return Color.runningDot
        }
        return .secondary.opacity(0.55)
    }

    private func taskRowBgColor(isCompleted: Bool, isCurrent: Bool, isRunning: Bool) -> Color {
        return Color.clear
    }

    private func taskRowStrokeColor(isCompleted: Bool, isCurrent: Bool, isRunning: Bool) -> Color {
        if isCompleted { return Color.clear }
        if isCurrent {
            return Color.runningDot.opacity(0.55)
        }
        return Color.clear
    }

    private func taskRowView(task: FocusTaskSlot, index: Int) -> some View {
        let isCompleted = isTaskCompleted(task: task)
        let isCurrent = isCurrentPendingTask(task: task)
        let isRunning = timerModel.state == .running
        let isHovered = hoveredTaskId == task.id
        let isBeingDragged = (draggedTaskId == task.id)
        let isHandleHovered = (hoveredDragHandleTaskId == task.id)

        return HStack(spacing: 5) {
            // Drag grip handle + Task index number
            HStack(spacing: 3) {
                if timerModel.tasks.count > 1 {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(
                            isBeingDragged ? Color.runningDot :
                            (isHandleHovered ? Color.primary.opacity(0.9) : Color.secondary.opacity(isHovered ? 0.65 : 0.24))
                        )
                        .frame(width: 12, height: 18)
                }

                Text("\(index + 1)")
                    .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundColor(isCompleted ? .secondary.opacity(0.35) : (isCurrent ? Color.runningDot.opacity(0.80) : .secondary.opacity(0.6)))
                    .frame(minWidth: 14, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onHover { isHov in
                if isHov {
                    hoveredDragHandleTaskId = task.id
                    if draggedTaskId == nil && timerModel.tasks.count > 1 {
                        if !isCursorOpenHand {
                            NSCursor.openHand.push()
                            isCursorOpenHand = true
                        }
                    }
                } else {
                    if hoveredDragHandleTaskId == task.id {
                        hoveredDragHandleTaskId = nil
                    }
                    if isCursorOpenHand && draggedTaskId == nil {
                        NSCursor.pop()
                        isCursorOpenHand = false
                    }
                }
            }
            .highPriorityGesture(
                timerModel.tasks.count > 1 ?
                DragGesture(minimumDistance: 1, coordinateSpace: .named("taskQueueArea"))
                    .onChanged { gesture in
                        if draggedTaskId == nil {
                            draggedTaskId = task.id
                            dragTargetIndex = index
                            focusedTaskIndex = nil
                            if isCursorOpenHand {
                                NSCursor.pop()
                                isCursorOpenHand = false
                            }
                            if !isCursorClosedHand {
                                NSCursor.closedHand.push()
                                isCursorClosedHand = true
                            }
                        }
                        let count = timerModel.tasks.count
                        let originalIndex = timerModel.tasks.firstIndex(where: { $0.id == task.id }) ?? index
                        let minOffset = -CGFloat(originalIndex) * 36.0
                        let maxOffset = CGFloat(count - 1 - originalIndex) * 36.0
                        dragOffset = max(minOffset, min(maxOffset, gesture.translation.height))

                        let offsetRows = Int(round(dragOffset / 36.0))
                        let calculated = max(0, min(count - 1, originalIndex + offsetRows))
                        if calculated != dragTargetIndex {
                            dragTargetIndex = calculated
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                        }
                    }
                    .onEnded { _ in
                        let from = timerModel.tasks.firstIndex(where: { $0.id == task.id }) ?? index
                        let to = dragTargetIndex ?? from

                        if isCursorClosedHand {
                            NSCursor.pop()
                            isCursorClosedHand = false
                        }
                        if hoveredDragHandleTaskId == task.id && !isCursorOpenHand {
                            NSCursor.openHand.push()
                            isCursorOpenHand = true
                        }

                        if from != to {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                timerModel.moveTask(from: from, to: to)
                                draggedTaskId = nil
                                dragOffset = 0
                                dragTargetIndex = nil
                            }
                        } else {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                draggedTaskId = nil
                                dragOffset = 0
                                dragTargetIndex = nil
                            }
                        }
                    }
                : nil
            )
            .help(timerModel.tasks.count > 1 ? "Drag to reorder task" : "")

            // Task title input field
            TextField(
                "Task...",
                text: Binding(
                    get: {
                        if let current = timerModel.tasks.first(where: { $0.id == task.id }) {
                            return current.title
                        }
                        return task.title
                    },
                    set: { newVal in
                        if let idx = timerModel.tasks.firstIndex(where: { $0.id == task.id }) {
                            timerModel.tasks[idx].title = newVal
                            if idx == timerModel.currentTaskIndex {
                                timerModel.taskName = newVal
                            }
                        }
                    }
                )
            )
            .focused($focusedTaskIndex, equals: index)
            .textFieldStyle(.plain)
            .font(.system(size: 13.5, weight: isCurrent ? .medium : .regular))
            .foregroundColor(isCompleted ? .secondary.opacity(0.40) : (isCurrent ? .primary : .secondary))
            .strikethrough(isCompleted, color: .secondary.opacity(0.30))
            .onSubmit {
                if index == timerModel.tasks.count - 1 {

                    withAnimation(.easeInOut(duration: 0.18)) {
                        _ = timerModel.addTask()
                    }
                    DispatchQueue.main.async {
                        focusedTaskIndex = timerModel.tasks.count - 1
                    }

                } else {
                    focusedTaskIndex = index + 1
                }
            }

            Spacer(minLength: 0)

            // Trailing actions cluster: [Close x] [Duration Pill] [Checkmark]
            HStack(spacing: 4.5) {
                // Delete / clear button slot (on hover)
                deleteButtonSlot(task: task, index: index, isHovered: isHovered)

                // Time selector button showing time spent for completed tasks
                if let taskIdx = timerModel.tasks.firstIndex(where: { $0.id == task.id }) {
                    TaskDurationPillView(
                        timerModel: timerModel,
                        taskIndex: taskIdx,
                        isCompleted: isCompleted
                    )
                }

                // Complete checkmark button
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if let taskIdx = timerModel.tasks.firstIndex(where: { $0.id == task.id }) {
                            timerModel.completeTask(at: taskIdx)
                        }
                    }
                }) {
                    Image(systemName: isCompleted ? "checkmark.circle.fill" : (hoveringCompleteTaskId == task.id ? "checkmark.circle" : "circle"))
                        .font(.system(size: 15.5))
                        .foregroundColor(
                            isCompleted ? Color.runningDot :
                            (isCurrent ? Color.runningDot.opacity(0.72) : (hoveringCompleteTaskId == task.id ? .secondary.opacity(0.65) : .secondary.opacity(0.35)))
                        )
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
                .onHover { isHovered in
                    hoveringCompleteTaskId = isHovered ? task.id : nil
                }
                .help(isCompleted ? "Mark as uncompleted" : (isCurrent ? "Mark current task complete" : "Mark task complete"))
            }
            .fixedSize()
        }
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    isBeingDragged ? Color.white.opacity(0.12) :
                    (isCurrent && isRunning ? Color.runningDot.opacity(0.08) :
                    (isHovered ? Color.white.opacity(0.04) : Color.clear))
                )
        )
        .overlay(
            Group {
                if isBeingDragged {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.runningDot.opacity(0.55), lineWidth: 1.0)
                } else if isCurrent {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isRunning ? Color.runningDot.opacity(0.38) : Color.runningDot.opacity(0.32),
                            lineWidth: 0.85
                        )
                }
            }
        )
        .animation(.easeInOut(duration: 0.2), value: isRunning)
        .shadow(
            color: isBeingDragged ? Color.black.opacity(0.35) : Color.clear,
            radius: isBeingDragged ? 6 : 0,
            x: 0,
            y: isBeingDragged ? 2 : 0
        )
        .scaleEffect(isBeingDragged ? 1.015 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { isHovered in
            if isHovered {
                hoveredTaskId = task.id
            } else if hoveredTaskId == task.id && hoveringDeleteTaskId != task.id {
                hoveredTaskId = nil
            }
        }
    }

    private func deleteButtonSlot(task: FocusTaskSlot, index: Int, isHovered: Bool) -> some View {
        let isDeleteHovered = hoveringDeleteTaskId == task.id
        let isVisible = isHovered || isDeleteHovered || focusedTaskIndex == index

        return ZStack {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if let idx = timerModel.tasks.firstIndex(where: { $0.id == task.id }) {
                        timerModel.removeTask(at: idx)
                    }
                }
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(
                        isDeleteHovered ? .red.opacity(0.9) : .secondary.opacity(0.70)
                    )
                    .frame(width: 18, height: 18)
                    .background(
                        Circle()
                            .fill(isDeleteHovered ? Color.red.opacity(0.14) : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .onHover { hovering in
                if hovering {
                    hoveringDeleteTaskId = task.id
                    hoveredTaskId = task.id
                } else if hoveringDeleteTaskId == task.id {
                    hoveringDeleteTaskId = nil
                }
            }
            .help(timerModel.tasks.count > 1 ? "Remove task" : "Remove task and switch mode")
            .opacity(isVisible ? 1.0 : 0.0)
            .animation(.easeInOut(duration: 0.12), value: isVisible)
            .allowsHitTesting(isVisible)
        }
        .frame(width: 18, height: 18)
    }

    private var bottomActionAndCountdownRow: some View {
        HStack(alignment: .bottom, spacing: 0) {
            playbackControlsCluster
                .frame(height: 48, alignment: .bottomLeading)
                .padding(.bottom, 2)

            Spacer()

            CardCountdownText(
                timerModel: timerModel,
                isSingleTimer: !timerModel.isTaskMode
            )
            .frame(height: 48, alignment: .bottomTrailing)
        }
        .frame(height: 48)
        .padding(.horizontal, 0)
    }

    private var isStartDisabled: Bool {
        (timerModel.state == .idle || timerModel.state == .finished) && !timerModel.hasUncompletedTasks
    }

    private var playbackControlsCluster: some View {
        HStack(spacing: 14) {
            // Primary Play/Pause/Resume action button (no background container)
            Button(action: {
                handleMainAction()
            }) {
                Text(mainActionLabel)
                    .font(.system(size: 17.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundColor(mainActionForegroundColor)
                    .scaleEffect(isHoveringControl ? 1.04 : 1.0)
                    .animation(.easeInOut(duration: 0.18), value: isHoveringControl)
                    .padding(.vertical, 4)
                    .padding(.trailing, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ModernActionButtonStyle())
            .disableDefaultFocusRing()
            .disabled(isStartDisabled)
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.18)) {
                    isHoveringControl = isStartDisabled ? false : hovering
                }
            }
            .help(isStartDisabled ? "All tasks completed (uncheck or add a task to start)" : mainActionLabel)

            // Secondary action button: 'Next' or 'Finish' (no background container)
            if (timerModel.state == .running || timerModel.state == .paused) && timerModel.isTaskMode {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        timerModel.completeCurrentTask()
                    }
                }) {
                    Text(secondaryActionLabel)
                        .font(.system(size: 17.5, weight: .medium))
                        .foregroundColor(secondaryActionTextColor)
                        .scaleEffect(isHoveringNext ? 1.04 : 1.0)
                        .animation(.easeInOut(duration: 0.18), value: isHoveringNext)
                        .animation(.easeInOut(duration: 0.18), value: isLastTask)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ModernActionButtonStyle())
                .disableDefaultFocusRing()
                .onHover { hovering in
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isHoveringNext = hovering
                    }
                }
                .help(isLastTask ? "Complete final task and finish" : "Complete current task and move to next")
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }

    private var isLastTask: Bool {
        let uncompleted = timerModel.tasks.filter { !$0.isCompleted }
        return uncompleted.count <= 1
    }

    private var secondaryActionLabel: String {
        isLastTask ? "Finish" : "Next"
    }

    private var mainActionLabel: String {
        switch timerModel.state {
        case .running:
            return "Pause"
        case .paused:
            return "Resume"
        case .idle:
            return "Start"
        case .finished:
            return !timerModel.isTaskMode ? "Restart" : secondaryActionLabel
        }
    }

    private var mainActionForegroundColor: Color {
        if isStartDisabled {
            return .secondary.opacity(0.35)
        }
        let isDark = timerModel.isCardDark
        switch timerModel.state {
        case .running:
            // "Pause" color should be grey, not orange
            if isDark {
                return isHoveringControl ? Color(white: 0.90) : Color(white: 0.65)
            } else {
                return isHoveringControl ? Color(white: 0.20) : Color(white: 0.50)
            }
        case .paused:
            // "Resume" stays neutral so pausing does not introduce an alert color.
            if isDark {
                return isHoveringControl ? Color(white: 0.90) : Color(white: 0.65)
            } else {
                return isHoveringControl ? Color(white: 0.20) : Color(white: 0.50)
            }
        case .finished where timerModel.isTaskMode:
            return secondaryActionTextColor
        case .idle, .finished:
            if isDark {
                return isHoveringControl ? Color.white : Color.white.opacity(0.70)
            } else {
                return isHoveringControl ? Color.black : Color.black.opacity(0.60)
            }
        }
    }

    private var secondaryActionTextColor: Color {
        isHoveringNext ? Color.runningDot : Color.runningDot.opacity(0.88)
    }

    private func handleMainAction() {
        switch timerModel.state {
        case .running:
            timerModel.pause()
        case .paused:
            timerModel.resume()
        case .idle:
            guard timerModel.hasUncompletedTasks else { return }
            timerModel.start()
        case .finished:
            guard timerModel.hasUncompletedTasks else { return }
            if !timerModel.isTaskMode {
                timerModel.restart()
            } else {
                timerModel.advanceToNextTask()
            }
        }
    }

    private var cancelTextColor: Color {
        if timerModel.state == .idle {
            return .secondary.opacity(0.35)
        }
        return isHoveringCancel ? .primary : .primary.opacity(0.85)
    }

    private var restartTextColor: Color {
        return isHoveringRestart ? .primary : .primary.opacity(0.85)
    }

    private var controlTextColor: Color {
        return isHoveringControl ? .primary : .primary.opacity(0.85)
    }
}

// MARK: - Single Timer Completion View
private struct SingleTimerFinishedView: View {
    @ObservedObject var timerModel: TimerModel
    @State private var isHoveringBack: Bool = false

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)

            Image(systemName: "bell.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(Color.runningDot)

            Text("Time’s up")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.primary)

            Button(action: {
                timerModel.cancel()
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                    Text("Back to timer")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundColor(isHoveringBack ? .primary : .primary.opacity(0.78))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(isHoveringBack ? 0.12 : 0.07))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .onHover { isHoveringBack = $0 }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Sprint Hand-Off Retrospective View
private struct SprintHandOffView: View {
    @ObservedObject var timerModel: TimerModel

    @State private var needMinutesText: String = "5"
    @FocusState private var isNeedFocused: Bool

    private var currentTaskDisplayName: String {
        let clean = timerModel.handOffTaskName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty && clean != "Focus Session" {
            return clean
        }
        let curIdx = timerModel.currentTaskIndex
        if curIdx < timerModel.tasks.count {
            let title = timerModel.tasks[curIdx].title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                return title
            }
            return "Task \(curIdx + 1)"
        }
        return "Focus Task"
    }

    private var nextUncompletedTask: FocusTaskSlot? {
        let curIdx = timerModel.currentTaskIndex
        return timerModel.tasks.indices
            .first(where: { $0 != curIdx && !timerModel.tasks[$0].isCompleted })
            .map { timerModel.tasks[$0] }
    }

    private var nextActionLabel: String {
        if let next = nextUncompletedTask {
            let title = next.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                return "Yes → \(title)"
            } else if let nextIdx = timerModel.tasks.firstIndex(where: { $0.id == next.id }) {
                return "Yes → Task \(nextIdx + 1)"
            }
        }
        return "Yes"
    }

    private var nextTaskDurationText: String? {
        nextUncompletedTask?.formattedMinutes
    }

    private var validMinutes: Int {
        let parsed = Int(needMinutesText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 5
        return max(1, min(180, parsed))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(alignment: .center) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(Color.runningDot)
                    .font(.system(size: 14))
                Text("Finished?")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)

                Spacer()

                Button(action: {
                    timerModel.dismissHandOff()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.7))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
            }

            // Actual task name below question
            Text(currentTaskDisplayName)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .padding(.leading, 2)

            VStack(spacing: 8) {
                // Option 1: Yes -> (task name)
                Button(action: {
                    timerModel.advanceToNextTask()
                }) {
                    HStack {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 12))
                        Text(nextActionLabel)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Spacer()
                        if let nextDuration = nextTaskDurationText {
                            Text(nextDuration)
                                .font(.system(size: 10, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: true)
                                .layoutPriority(2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.12)))
                        } else {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10))
                        }
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.runningDot.opacity(0.18))
                    )
                    .foregroundColor(.primary)
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()

                // Option 2: Need [text box user manually enters] minutes
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 12))
                        .foregroundColor(.primary)

                    Text("Need")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)

                    TextField("5", text: $needMinutesText)
                        .focused($isNeedFocused)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        .frame(width: 38, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(Color.primary.opacity(0.18), lineWidth: 0.75)
                        )
                        .onSubmit {
                            commitNeedMinutes()
                        }

                    Text("more minutes")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)

                    Spacer()

                    Button(action: {
                        commitNeedMinutes()
                    }) {
                        HStack(spacing: 2) {
                            Text("+\(validMinutes)m")
                                .font(.system(size: 10, weight: .semibold))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.07))
                        )
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.05))
                )
            }
        }
        .padding(.vertical, 4)
    }

    private func commitNeedMinutes() {
        timerModel.snoozeCurrentTask(minutes: Double(validMinutes))
    }
}

private struct CardCountdownText: View {
    @ObservedObject var timerModel: TimerModel
    @ObservedObject var clock: TimerClock
    let isSingleTimer: Bool

    @State private var isEditing: Bool = false
    @State private var inputMinutes: String = ""
    @State private var isHovering: Bool = false
    @FocusState private var isFieldFocused: Bool
    @State private var localClickMonitor: Any? = nil
    @State private var globalClickMonitor: Any? = nil
    @Environment(\.colorScheme) private var colorScheme

    init(timerModel: TimerModel, isSingleTimer: Bool) {
        self.timerModel = timerModel
        self.clock = timerModel.clock
        self.isSingleTimer = isSingleTimer
    }

    private var canEdit: Bool {
        isSingleTimer && timerModel.state != .running
    }

    private var countdownTextColor: Color {
        if timerModel.state == .running {
            return colorScheme == .dark ? Color.white : Color.primary
        } else if canEdit && isHovering {
            return colorScheme == .dark ? Color.white.opacity(0.85) : Color.primary
        } else {
            return colorScheme == .dark ? Color.white.opacity(0.35) : Color.black.opacity(0.35)
        }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            if isEditing {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    TextField("", text: $inputMinutes)
                        .font(.system(size: 42, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 40, maxWidth: 110)
                        .foregroundColor(colorScheme == .dark ? Color.white : Color.primary)
                        .focused($isFieldFocused)
                        .onSubmit {
                            commitEdit()
                        }
                        .onExitCommand {
                            cancelEdit()
                        }

                    Text("m")
                        .font(.system(size: 42, weight: .light, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? Color.white.opacity(0.35) : Color.black.opacity(0.35))
                }
                .contentShape(Rectangle())
                .onAppear {
                    isFieldFocused = true
                    startClickMonitor()
                }
                .onDisappear {
                    stopClickMonitor()
                }
            } else {
                Text(clock.rawDigitalTime)
                    .font(.system(size: 42, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
                    .layoutPriority(3)
                    .foregroundColor(countdownTextColor)
                    .animation(.easeInOut(duration: 0.2), value: timerModel.state)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if canEdit {
                            isHovering = hovering
                        }
                    }
                    .onTapGesture {
                        if canEdit {
                            startEditing()
                        }
                    }
                    .help(canEdit ? "Click to set minutes" : "")
            }
        }
        .frame(height: 50, alignment: .trailing)
        .onChange(of: timerModel.state) { newState in
            if newState == .running && isEditing {
                stopClickMonitor()
                isEditing = false
            }
        }
        .onChange(of: isSingleTimer) { single in
            if !single && isEditing {
                stopClickMonitor()
                isEditing = false
            }
        }
    }

    private func startEditing() {
        let currentMins = Int(round(timerModel.duration / 60))
        inputMinutes = "\(currentMins)"
        isEditing = true
        DispatchQueue.main.async {
            isFieldFocused = true
            startClickMonitor()
        }
    }

    private func startClickMonitor() {
        stopClickMonitor()
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard isEditing else { return event }
            if let window = event.window,
               let hitView = window.contentView?.hitTest(event.locationInWindow) {
                if hitView is NSTextView || hitView is NSTextField {
                    // Clicked inside the text field
                    return event
                }
            }
            // Clicked outside the text field
            DispatchQueue.main.async {
                commitEdit()
            }
            return event
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            DispatchQueue.main.async {
                commitEdit()
            }
        }
    }

    private func stopClickMonitor() {
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func commitEdit() {
        guard isEditing else { return }
        stopClickMonitor()
        isEditing = false
        let cleaned = inputMinutes.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mins = Double(cleaned), mins > 0 {
            let clamped = min(max(mins, 0.5), 180) // 30 sec to 3 hours
            withAnimation(.easeInOut(duration: 0.18)) {
                timerModel.setDuration(minutes: clamped)
                if isSingleTimer {
                    timerModel.start()
                }
            }
        } else if isSingleTimer {
            withAnimation(.easeInOut(duration: 0.18)) {
                timerModel.start()
            }
        }
    }

    private func cancelEdit() {
        stopClickMonitor()
        isEditing = false
    }
}

// MARK: - Interactive Duration Pill & Quick-Pick Popover

private struct PillScrollWheelOverlay: NSViewRepresentable {
    var onScroll: (Int) -> Void
    var onClick: () -> Void
    var onHover: (Bool) -> Void

    func makeNSView(context: Context) -> PillScrollWheelNSView {
        let view = PillScrollWheelNSView()
        view.onScroll = onScroll
        view.onClick = onClick
        view.onHover = onHover
        return view
    }

    func updateNSView(_ nsView: PillScrollWheelNSView, context: Context) {
        nsView.onScroll = onScroll
        nsView.onClick = onClick
        nsView.onHover = onHover
    }
}

private class PillScrollWheelNSView: NSView {
    var onScroll: ((Int) -> Void)?
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private var accumulatedDelta: CGFloat = 0

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
    }

    override func scrollWheel(with event: NSEvent) {
        let deltaY = event.scrollingDeltaY
        let deltaX = event.scrollingDeltaX
        let delta = abs(deltaY) >= abs(deltaX) ? deltaY : -deltaX
        accumulatedDelta += delta
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 7.0 : 1.0
        if abs(accumulatedDelta) >= threshold {
            let direction = accumulatedDelta > 0 ? 1 : -1
            onScroll?(direction)
            accumulatedDelta = 0
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

private struct TaskDurationPillView: View {
    @ObservedObject var timerModel: TimerModel
    let taskIndex: Int
    let isCompleted: Bool

    @State private var isHovered: Bool = false
    @State private var isPopoverPresented: Bool = false

    private var isInteractable: Bool {
        !isCompleted
    }

    private var formattedMinutes: String {
        guard taskIndex < timerModel.tasks.count else { return "25m" }
        return timerModel.tasks[taskIndex].formattedMinutes
    }

    private var currentMinutes: Int {
        guard taskIndex < timerModel.tasks.count else { return 25 }
        let duration = timerModel.tasks[taskIndex].duration
        let safeDuration = duration.isFinite ? min(max(duration, 60), 180 * 60) : 25 * 60
        return Int(round(safeDuration / 60))
    }

    private var pillBgColor: Color {
        if isCompleted {
            return Color.white.opacity(0.06)
        }
        return Color.white.opacity(isHovered && isInteractable ? 0.10 : 0.06)
    }

    private var pillStrokeColor: Color {
        if isCompleted {
            return Color.white.opacity(0.10)
        }
        return Color.white.opacity(isHovered && isInteractable ? 0.16 : 0.06)
    }

    private var pillFgColor: Color {
        if isCompleted { return .secondary.opacity(0.80) }
        return isHovered && isInteractable ? .primary : .secondary
    }

    private var tooltipText: String {
        if isCompleted {
            let spent = taskIndex < timerModel.tasks.count ? timerModel.tasks[taskIndex].timeSpentFormatted : "0m"
            return "Time spent: \(spent)"
        } else {
            return "Click to choose duration or scroll to adjust ±5m"
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            if isCompleted {
                Image(systemName: "hourglass")
                    .font(.system(size: 9.5, weight: .medium))
                Text(taskIndex < timerModel.tasks.count ? timerModel.tasks[taskIndex].timeSpentFormatted : "0m")
            } else {
                Text(formattedMinutes)
            }
        }
        .font(.system(size: 11, weight: isCompleted ? .medium : .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: true)
        .layoutPriority(2)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(pillBgColor)
            )
            .overlay(
                Capsule()
                    .strokeBorder(pillStrokeColor, lineWidth: 0.5)
            )
            .foregroundColor(pillFgColor)
            .overlay(
                Group {
                    if isInteractable {
                        PillScrollWheelOverlay(
                            onScroll: { direction in
                                handleScroll(direction: direction)
                            },
                            onClick: {
                                timerModel.selectTask(at: taskIndex)
                                isPopoverPresented = true
                            },
                            onHover: { hovering in
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    isHovered = hovering
                                }
                            }
                        )
                    }
                }
            )
            .fixedSize()
            .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
                TaskDurationQuickPickPopover(
                    currentMinutes: currentMinutes,
                    onCommit: { newMinutes in
                        timerModel.setDuration(forTaskAt: taskIndex, minutes: Double(newMinutes))
                        isPopoverPresented = false
                    }
                )
            }
            .help(tooltipText)
    }

    private func handleScroll(direction: Int) {
        guard isInteractable else { return }
        let step = 5
        let current = currentMinutes
        let newMin: Int
        if direction > 0 {
            newMin = min(180, max(1, (current / step + 1) * step))
        } else {
            newMin = max(1, min(180, ((current - 1) / step) * step))
        }
        timerModel.setDuration(forTaskAt: taskIndex, minutes: Double(newMin))
    }
}

private struct TaskDurationQuickPickPopover: View {
    let currentMinutes: Int
    var onCommit: (Int) -> Void

    @State private var minutesText: String
    @State private var selectedMinutes: Int
    @State private var hasCommitted: Bool = false
    @FocusState private var isFieldFocused: Bool

    private let presets: [Int] = [5, 10, 15, 25, 45, 60]

    init(currentMinutes: Int, onCommit: @escaping (Int) -> Void) {
        self.currentMinutes = currentMinutes
        self.onCommit = onCommit
        _selectedMinutes = State(initialValue: currentMinutes)
        _minutesText = State(initialValue: "\(currentMinutes)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Set Duration")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)

            // a) Preset Chips Row: [5m] [10m] [15m] [25m] [45m] [60m]
            HStack(spacing: 4) {
                ForEach(presets, id: \.self) { mins in
                    Button(action: {
                        selectedMinutes = mins
                        minutesText = "\(mins)"
                        commitAndClose(mins)
                    }) {
                        Text("\(mins)m")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundColor(selectedMinutes == mins ? .primary : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(selectedMinutes == mins ? Color.runningDot.opacity(0.18) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(selectedMinutes == mins ? Color.runningDot.opacity(0.35) : Color.clear, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                }
            }

            Divider()
                .opacity(0.6)

            // b) Custom Time Input with adjacent Stepper: ([ - ] [ 15 ] [ + ] min)
            HStack(spacing: 6) {
                // Stepper [ - ]
                Button(action: {
                    decrement()
                }) {
                    Image(systemName: "minus")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
                .help("Decrease 5 minutes")

                // Compact Numeric TextField
                TextField("min", text: $minutesText)
                    .focused($isFieldFocused)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .multilineTextAlignment(.center)
                    .frame(width: 42, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.primary.opacity(0.15), lineWidth: 0.75)
                    )
                    .onSubmit {
                        commitAndClose()
                    }
                    .onChange(of: minutesText) { newVal in
                        let filtered = newVal.filter { "0123456789".contains($0) }
                        if let val = Int(filtered) {
                            selectedMinutes = max(1, min(180, val))
                        }
                    }

                // Stepper [ + ]
                Button(action: {
                    increment()
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.primary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
                .help("Increase 5 minutes")

                Text("min")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(.secondary)

                Spacer()

                Button("Set") {
                    commitAndClose()
                }
                .buttonStyle(.borderedProminent)
                .disableDefaultFocusRing()
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(width: 254)
        // Dismissing the popover is a cancellation. Values are committed only
        // by Enter, Set, or one of the preset buttons above.
    }

    private func decrement() {
        let step = 5
        let current = selectedMinutes
        let newMin = max(1, ((current - 1) / step) * step)
        selectedMinutes = newMin
        minutesText = "\(newMin)"
    }

    private func increment() {
        let step = 5
        let current = selectedMinutes
        let newMin = min(180, (current / step + 1) * step)
        selectedMinutes = newMin
        minutesText = "\(newMin)"
    }

    private func commitAndClose(_ value: Int? = nil) {
        guard !hasCommitted else { return }
        hasCommitted = true
        let finalValue: Int
        if let val = value {
            finalValue = max(1, min(180, val))
        } else if let parsed = Int(minutesText) {
            finalValue = max(1, min(180, parsed))
        } else {
            finalValue = selectedMinutes
        }
        onCommit(finalValue)
    }
}

// MARK: - Modern Minimalist Action Button Style

private struct ModernActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
