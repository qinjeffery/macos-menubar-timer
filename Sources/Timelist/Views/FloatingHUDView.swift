import SwiftUI
import AppKit
import Combine

enum HUDLayoutKind: Hashable {
    case compact, completion, expanded, expandedCompletion

    init(isExpanded: Bool, isTaskMode: Bool, isHandOffActive: Bool) {
        if isExpanded && isTaskMode {
            self = isHandOffActive ? .expandedCompletion : .expanded
        } else {
            self = isHandOffActive && isTaskMode ? .completion : .compact
        }
    }
}

struct HUDLayoutIdentity: Hashable {
    let kind: HUDLayoutKind
    let revision: Int
}

struct HUDLayoutMeasurement {
    let identity: HUDLayoutIdentity
    let size: CGSize
}

private struct HUDSizePreferenceKey: PreferenceKey {
    static var defaultValue: [HUDLayoutIdentity: CGSize] = [:]
    static func reduce(value: inout [HUDLayoutIdentity: CGSize], nextValue: () -> [HUDLayoutIdentity: CGSize]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

@MainActor
public class HUDPresentationState: ObservableObject {
    @Published public var isPresented: Bool = false
    @Published public var isExpanded: Bool = false {
        didSet {
            if isExpanded != oldValue {
                layoutRevision += 1
            }
        }
    }
    private(set) var layoutRevision = 0
    private var lastWindowMoveTime: TimeInterval = -.infinity

    var acceptsSurfaceClick: Bool {
        ProcessInfo.processInfo.systemUptime - lastWindowMoveTime > 0.18
    }

    func noteWindowMoved() {
        lastWindowMoveTime = ProcessInfo.processInfo.systemUptime
    }

    public init(isPresented: Bool = false, isExpanded: Bool = false) {
        self.isPresented = isPresented
        self.isExpanded = isExpanded
    }
}

@MainActor
public struct FloatingHUDView: View {
    @ObservedObject var timerModel: TimerModel
    @ObservedObject var presentationState: HUDPresentationState
    @State private var isHovering: Bool = false
    @State private var isHandOffHovering: Bool = false
    @State private var isExpandedCardHovering: Bool = false
    @State private var baseScale: Double = 1.2
    @State private var dragStartChars: Double? = nil
    @State private var hoveredTaskId: UUID? = nil
    @State private var hoveringCompleteTaskId: UUID? = nil
    @State private var newTaskTitle: String = ""
    @State private var isAddingTaskInline: Bool = false
    @State private var hoveredHandOffAction: HandOffPillAction? = nil
    @Namespace private var hudSurfaceNamespace
    public var onSizeChange: ((CGSize) -> Void)? = nil
    var onLayoutChange: ((HUDLayoutMeasurement) -> Void)? = nil

    private enum HandOffPillAction: Hashable {
        case primary
        case addTime
        case restart
        case stop
    }

    private func expandHUD() {
        guard timerModel.isTaskMode else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.90, blendDuration: 0.04)) {
            presentationState.isExpanded = true
        }
    }

    private func collapseHUD() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.90, blendDuration: 0.04)) {
            presentationState.isExpanded = false
        }
    }

    public init(
        timerModel: TimerModel,
        presentationState: HUDPresentationState,
        onSizeChange: ((CGSize) -> Void)? = nil
    ) {
        self.timerModel = timerModel
        self.presentationState = presentationState
        self.onSizeChange = onSizeChange
    }

    public init(
        timerModel: TimerModel,
        onSizeChange: ((CGSize) -> Void)? = nil
    ) {
        self.timerModel = timerModel
        self.presentationState = HUDPresentationState()
        self.onSizeChange = onSizeChange
    }

    private var isDark: Bool {
        timerModel.isDarkMode(for: timerModel.hudAppearance)
    }

    private var hudPrimaryTextColor: Color {
        isDark ? Color.white.opacity(0.94) : Color.black.opacity(0.88)
    }

    private var hudSecondaryTextColor: Color {
        isDark ? Color.white.opacity(0.72) : Color.black.opacity(0.66)
    }

    private var hudTertiaryTextColor: Color {
        isDark ? Color.white.opacity(0.48) : Color.black.opacity(0.42)
    }

    private var hudSubtleFillColor: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    private var hudHoverFillColor: Color {
        isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.10)
    }

    private var clampedLiquidGlassStrength: CGFloat {
        CGFloat(max(0.40, min(timerModel.liquidGlassStrength, 1.60)))
    }

    @ViewBuilder
    private func hudSurfaceBackground<S: InsettableShape>(in shape: S) -> some View {
        switch timerModel.hudBackgroundStyle {
        case .solid:
            shape
                .fill(isDark ? Color.black : Color.white)
                .overlay(
                    shape.strokeBorder(Color.primary.opacity(isDark ? 0.12 : 0.10), lineWidth: 0.6)
                )

        case .clear:
            LiquidGlassSurface(shape: shape, isDark: isDark, strength: clampedLiquidGlassStrength)
        }
    }

    // MARK: - Pill Container
    @ViewBuilder
    private func pillContainer<Content: View>(scale: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let shape = Capsule()
        content()
            .background(
                hudSurfaceBackground(in: shape)
                    .matchedGeometryEffect(id: "hudSurface", in: hudSurfaceNamespace)
            )
            .contentShape(shape)
    }

    // MARK: - Card Container
    @ViewBuilder
    private func cardContainer<Content: View>(scale: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let cornerRadius: CGFloat = 16 * min(scale, 1.3)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background(
                hudSurfaceBackground(in: shape)
                    .matchedGeometryEffect(id: "hudSurface", in: hudSurfaceNamespace)
            )
            .clipShape(shape)
    }

    private var targetOpacity: Double {
        presentationState.isPresented ? 1.0 : 0.0
    }

    private var dotColor: Color {
        switch timerModel.state {
        case .running:
            return Color.runningDot
        case .paused:
            return isDark ? Color(red: 1.0, green: 0.68, blue: 0.20) : Color(red: 1.0, green: 0.66, blue: 0.16)
        case .finished, .idle:
            return isDark ? Color(white: 0.72) : Color(white: 0.64)
        }
    }

    private var dotGlowColor: Color {
        switch timerModel.state {
        case .running:
            return Color.runningDot.opacity(isDark ? 0.78 : 0.58)
        case .paused:
            return (isDark ? Color(red: 1.0, green: 0.68, blue: 0.20) : Color(red: 1.0, green: 0.66, blue: 0.16)).opacity(isDark ? 0.72 : 0.56)
        case .finished, .idle:
            return isDark ? Color.white.opacity(0.42) : Color.white.opacity(0.48)
        }
    }

    @ViewBuilder
    private func indicatorDot(scale: CGFloat, dotSize: CGFloat) -> some View {
        Circle()
            .fill(dotColor)
            .frame(width: dotSize, height: dotSize)
            .shadow(color: dotGlowColor, radius: 3.5 * scale, x: 0, y: 0)
            .shadow(color: dotGlowColor.opacity(0.7), radius: 1.5 * scale, x: 0, y: 0)
            .animation(.easeInOut(duration: 0.25), value: timerModel.state)
    }

    private var taskBadgeFgColor: Color {
        switch timerModel.state {
        case .running:
            return Color.runningDot
        case .paused:
            return isDark ? Color(red: 1.0, green: 0.72, blue: 0.24) : Color(red: 0.96, green: 0.52, blue: 0.08)
        case .finished, .idle:
            return isDark ? Color(white: 0.80) : Color(white: 0.60)
        }
    }

    // MARK: - Main Body
    public var body: some View {
        let scale = max(0.40, min(timerModel.hudScale, 2.60))

        Group {
            if presentationState.isExpanded && timerModel.isTaskMode {
                measuredContent(kind: timerModel.isHandOffActive ? .expandedCompletion : .expanded) {
                    expandedCardView(scale: scale)
                }
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .center)),
                            removal: .opacity.combined(with: .scale(scale: 0.985, anchor: .center))
                        )
                    )
                    .zIndex(1)
            } else if timerModel.isHandOffActive && timerModel.isTaskMode {
                measuredContent(kind: .completion) {
                    compactHandOffPillView(scale: scale)
                }
                    .transition(
                        .opacity.combined(with: .scale(scale: 0.96, anchor: .center))
                    )
                    .zIndex(0)
            } else {
                measuredContent(kind: .compact) {
                    compactPillView(scale: scale)
                }
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .center)),
                            removal: .opacity.combined(with: .scale(scale: 0.985, anchor: .center))
                        )
                    )
                    .zIndex(0)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.92, blendDuration: 0.06), value: presentationState.isExpanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.90), value: timerModel.isHandOffActive)
        .preferredColorScheme(timerModel.hudColorScheme)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .scaleEffect(presentationState.isPresented ? 1.0 : 0.78, anchor: .center)
        .opacity(targetOpacity)
        .animation(
            presentationState.isPresented
                ? .spring(response: 0.34, dampingFraction: 0.76)
                : .easeInOut(duration: 0.20),
            value: presentationState.isPresented
        )
        .allowsHitTesting(presentationState.isPresented)
        .onPreferenceChange(HUDSizePreferenceKey.self) { measurements in
            let identity = HUDLayoutIdentity(
                kind: HUDLayoutKind(isExpanded: presentationState.isExpanded,
                                    isTaskMode: timerModel.isTaskMode,
                                    isHandOffActive: timerModel.isHandOffActive),
                revision: presentationState.layoutRevision
            )
            guard let size = measurements[identity], size.width > 0, size.height > 0 else { return }
            onSizeChange?(size)
            onLayoutChange?(HUDLayoutMeasurement(identity: identity, size: size))
        }
        .gesture(
            MagnificationGesture()
                .onChanged { factor in
                    let target = min(max(baseScale * factor, 0.40), 2.60)
                    timerModel.hudScale = (target * 20).rounded() / 20
                }
                .onEnded { _ in
                    baseScale = timerModel.hudScale
                }
        )
        .onAppear {
            baseScale = timerModel.hudScale
        }
        .onChange(of: timerModel.hudScale) { newScale in
            baseScale = newScale
        }
    }

    /// Measure the selected content before its transition is applied. During a
    /// crossfade, outgoing and incoming branches can coexist with different sizes.
    private func measuredContent<Content: View>(kind: HUDLayoutKind, @ViewBuilder content: () -> Content) -> some View {
        let identity = HUDLayoutIdentity(kind: kind, revision: presentationState.layoutRevision)
        return content()
            .padding(8)
            .fixedSize()
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(key: HUDSizePreferenceKey.self, value: [identity: geometry.size])
                }
            )
    }

    private func capitalizedTaskTitle(_ raw: String, fallback: String = "") -> String {
        TimerModel.capitalizeFirstLetter(raw, fallback: fallback)
    }

    private var handOffTaskTitle: String {
        capitalizedTaskTitle(timerModel.handOffTaskName, fallback: "Current task")
    }

    private var handOffNextTask: FocusTaskSlot? {
        let currentIndex = timerModel.currentTaskIndex
        return timerModel.tasks.indices
            .first(where: { $0 != currentIndex && !timerModel.tasks[$0].isCompleted })
            .map { timerModel.tasks[$0] }
    }

    private var handOffNextTaskTitle: String {
        guard let nextTask = handOffNextTask else { return "Finish" }
        return capitalizedTaskTitle(nextTask.title, fallback: "Next task")
    }

    private var handOffActionColor: Color {
        Color.runningDot
    }

    @ViewBuilder
    private func handOffAddTimeMenu(compact: Bool, scale: CGFloat = 1, completionFontSize: CGFloat = 20) -> some View {
        let isHoveredAddTime = hoveredHandOffAction == .addTime
        Menu {
            ForEach([5, 10, 15, 25], id: \.self) { minutes in
                Button("\(minutes) minutes") {
                    timerModel.snoozeCurrentTask(minutes: Double(minutes))
                }
            }
        } label: {
            Group {
                if compact {
                    Image(systemName: "plus")
                        .font(.system(size: max(11, min(15, completionFontSize * 0.66)), weight: .medium))
                        .foregroundStyle(isHoveredAddTime ? hudPrimaryTextColor : hudSecondaryTextColor)
                        .padding(max(5, completionFontSize * 0.30))
                        .background(
                            Circle().fill(isHoveredAddTime ? hudHoverFillColor : .clear)
                        )
                        .contentShape(Circle())
                        .animation(.easeOut(duration: 0.12), value: isHoveredAddTime)
                } else {
                    HStack(spacing: 3.5 * scale) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5 * scale, weight: .medium))
                        Text("Add Time")
                            .font(.system(size: 11 * scale, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7 * scale, weight: .medium))
                            .opacity(0.65)
                    }
                    .padding(.horizontal, 9 * scale)
                    .padding(.vertical, 5.5 * scale)
                    .background(
                        RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
                            .fill(hudSubtleFillColor)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
                            .strokeBorder(Color.primary.opacity(isDark ? 0.08 : 0.07), lineWidth: 0.5)
                    )
                }
            }
            .foregroundColor(hudSecondaryTextColor)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hudControlRegion()
        .onHover { isHovered in
            guard compact else { return }
            withAnimation(.easeOut(duration: 0.12)) {
                hoveredHandOffAction = isHovered ? .addTime : nil
            }
        }
        .help("Add more time and continue")
    }

    // MARK: - Compact Hand-Off
    @ViewBuilder
    private func compactHandOffPillView(scale: CGFloat) -> some View {
        // Completion copy should remain a compact status label, even when the
        // countdown itself uses a large HUD font or scale.
        let completionFontSize = max(13, min(24, CGFloat(timerModel.hudFontSize) * 0.72))
        let completionIconSize = completionFontSize * 0.72
        // Action glyphs should support the status label, not visually overpower
        // it. Keep their hit padding generous while bounding the visible icon.
        let iconSize: CGFloat = max(11, min(15, completionFontSize * 0.66))
        let buttonPad: CGFloat = max(5, min(6, completionFontSize * 0.28))
        // Keep spacing proportional at normal sizes without letting a very
        // large HUD scale create an oversized empty gap around the divider.
        let compactLayoutScale = min(1.25, max(0.85, scale))

        pillContainer(scale: scale) {
            HStack(alignment: .center, spacing: 7 * compactLayoutScale) {
                // ── Status group (left) ──────────────────────────────────────
                HStack(alignment: .center, spacing: 6 * compactLayoutScale) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: completionIconSize * 0.88, weight: .medium))
                        .foregroundStyle(hudPrimaryTextColor)

                    Text("Time's up")
                        .font(.system(size: completionFontSize, weight: .semibold, design: timerModel.hudFontDesign.design))
                        .foregroundColor(hudPrimaryTextColor)
                        .tracking(-0.2)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }

                // Subtle vertical divider
                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.14))
                    .frame(width: 0.5, height: max(18, completionFontSize * 1.05))

                // ── Action group (right) ─────────────────────────────────────
                // Each button uses symmetric padding for its hit area.
                // .padding(.leading, -buttonPad) on the group pulls the first
                // glyph flush so its visual gap from the divider equals the
                // text-to-divider gap on the left (both = 10 * scale).
                HStack(alignment: .center, spacing: 0) {
                    // Primary: Done / Next task
                    let isPrimaryHovered = hoveredHandOffAction == .primary
                    Button(action: {
                        hoveredHandOffAction = nil
                        timerModel.advanceToNextTask()
                    }) {
                        Image(systemName: handOffNextTask == nil ? "checkmark" : "forward.end")
                            .font(.system(size: iconSize, weight: .medium))
                            .foregroundStyle(isPrimaryHovered ? hudPrimaryTextColor : hudSecondaryTextColor)
                            .padding(buttonPad)
                            .background(
                                Circle().fill(isPrimaryHovered ? hudHoverFillColor : .clear)
                            )
                            .contentShape(Circle())
                            .animation(.easeOut(duration: 0.12), value: isPrimaryHovered)
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                    .onHover { isHovered in
                        withAnimation(.easeOut(duration: 0.12)) {
                            hoveredHandOffAction = isHovered ? .primary : nil
                        }
                    }
                    .help(handOffNextTask == nil ? "Finish this task" : "Start \(handOffNextTaskTitle)")

                    // Add Time menu
                    handOffAddTimeMenu(compact: true, scale: scale, completionFontSize: completionFontSize)
                }
                .padding(.leading, -buttonPad)
            }
            .padding(.leading, 10 * compactLayoutScale)
            .padding(.trailing, 6 * compactLayoutScale)
            .padding(.vertical, 6 * compactLayoutScale)
            .fixedSize(horizontal: true, vertical: false)
        }
        .scaleEffect(isHandOffHovering ? 1.025 : 1.0, anchor: .center)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHandOffHovering)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHandOffHovering = hovering
            }
        }
        .onDisappear {
            hoveredHandOffAction = nil
            isHandOffHovering = false
        }
    }

    // MARK: - Compact Pill View
    @ViewBuilder
    private func compactPillView(scale: CGFloat) -> some View {
        let isTaskMode = timerModel.isTaskMode
        let rawTask = timerModel.taskName.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTask: String = capitalizedTaskTitle(rawTask)
        let limit = timerModel.hudTaskCharacterLimit
        let displayedTask: String = {
            if effectiveTask.count > limit {
                return String(effectiveTask.prefix(limit)) + "…"
            } else {
                return effectiveTask
            }
        }()

        let shouldShowTaskTitle = timerModel.showTaskInHUD && !effectiveTask.isEmpty
        let shouldShowBadge = isTaskMode && timerModel.showTaskCompletionBadgeInHUD && timerModel.totalTasksCount > 1
        let shouldShowTask = shouldShowTaskTitle || shouldShowBadge

        let baseFontSize = timerModel.hudFontSize
        let timerFontSize: CGFloat = shouldShowTaskTitle ? (baseFontSize * scale) : ((baseFontSize + 2.5) * scale)
        let timerFontWeight: Font.Weight = shouldShowTaskTitle ? .medium : .semibold
        let taskFontSize: CGFloat = baseFontSize * scale
        let dotSize: CGFloat = shouldShowTask ? (6.0 * scale) : (6.5 * scale)
        let hPadding: CGFloat = 12.0 * scale
        let vPadding: CGFloat = 5.0 * scale
        let fontDesign = timerModel.hudFontDesign.design
        let baseBadgeFontSize: CGFloat = 10.75 * (scale / 1.2) * sqrt(baseFontSize / 17.0)
        let badgeFontSize: CGFloat = max(7.5, min(38.0, baseBadgeFontSize))
        let minPillWidth: CGFloat = (isTaskMode ? 122 : 92) * scale

        let taskCharCount = displayedTask.count
        let minTaskFontSize = max(11.0 * scale, taskFontSize * 0.70)
        let effectiveTaskFontSize: CGFloat = {
            guard shouldShowTaskTitle, taskCharCount > 8 else { return taskFontSize }
            let progress = min(1.0, CGFloat(taskCharCount - 8) / 18.0)
            return taskFontSize - (taskFontSize - minTaskFontSize) * progress
        }()
        let maxTaskWidth: CGFloat = min(CGFloat(limit) * (effectiveTaskFontSize * 0.76) + 32.0 * scale, 580.0 * scale)

        pillContainer(scale: scale) {
            normalPillContent(
                scale: scale,
                isTaskMode: isTaskMode,
                shouldShowBadge: shouldShowBadge,
                shouldShowTaskTitle: shouldShowTaskTitle,
                displayedTask: displayedTask,
                taskFontSize: effectiveTaskFontSize,
                maxTaskWidth: maxTaskWidth,
                timerFontSize: timerFontSize,
                timerFontWeight: timerFontWeight,
                fontDesign: fontDesign,
                badgeFontSize: badgeFontSize,
                dotSize: dotSize,
                shouldShowTask: shouldShowTask
            )
            .opacity(isHovering ? 0 : 1)
            .allowsHitTesting(!isHovering)
            .padding(.horizontal, hPadding)
            .padding(.vertical, vPadding)
            .frame(minWidth: minPillWidth)
            .overlay(
                GeometryReader { geo in
                    hoveredPillContent(
                        contentWidth: geo.size.width,
                        contentHeight: geo.size.height,
                        scale: scale,
                        isTaskMode: isTaskMode,
                        shouldShowTaskTitle: shouldShowTaskTitle,
                        displayedTask: displayedTask,
                        fontDesign: fontDesign,
                        baseTimerFontSize: timerFontSize
                    )
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                }
                .padding(.horizontal, hPadding)
                .padding(.vertical, vPadding)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
            )
            .contentShape(Capsule())
        }
        .scaleEffect(isHovering ? 1.025 : 1.0, anchor: .center)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isHovering)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHovering = hovering
            }
        }
        .onDisappear {
            isHovering = false
        }
    }

    // MARK: - Normal Pill Content
    @ViewBuilder
    private func normalPillContent(
        scale: CGFloat,
        isTaskMode: Bool,
        shouldShowBadge: Bool,
        shouldShowTaskTitle: Bool,
        displayedTask: String,
        taskFontSize: CGFloat,
        maxTaskWidth: CGFloat,
        timerFontSize: CGFloat,
        timerFontWeight: Font.Weight,
        fontDesign: Font.Design,
        badgeFontSize: CGFloat,
        dotSize: CGFloat,
        shouldShowTask: Bool
    ) -> some View {
        HStack(alignment: .center, spacing: shouldShowTask ? (5.0 * scale) : (6.0 * scale)) {
            // Use the dot unless a multi-task queue is showing its completion badge.
            if !isTaskMode || !shouldShowBadge {
                indicatorDot(scale: scale, dotSize: dotSize)
            }

            // Task mode completion badge if enabled
            if shouldShowBadge {
                Text(timerModel.currentTaskIndexFormatted)
                    .font(.system(size: badgeFontSize, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(taskBadgeFgColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
                    .animation(.easeInOut(duration: 0.25), value: timerModel.state)
            }

            // Task title if enabled in settings
            if shouldShowTaskTitle {
                Text(displayedTask)
                    .font(.system(size: taskFontSize, weight: .medium, design: fontDesign))
                    .foregroundColor(hudSecondaryTextColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.80)
                    .frame(maxWidth: maxTaskWidth)
                    .offset(y: -0.75 * scale)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if dragStartChars == nil {
                                    dragStartChars = Double(timerModel.hudTaskCharacterLimit)
                                }
                                let start = dragStartChars ?? 50
                                let deltaChars = (value.translation.width / scale) / 8.5
                                let newLimit = min(max(start + deltaChars, 15), 150)
                                timerModel.hudTaskCharacterLimit = Int(newLimit.rounded())
                            }
                            .onEnded { _ in
                                dragStartChars = nil
                            }
                    )

                Text("·")
                    .font(.system(size: (taskFontSize - 1.5), weight: .bold, design: fontDesign))
                    .foregroundColor(hudTertiaryTextColor)
                    .fixedSize()
                    .offset(y: -0.75 * scale)
            }

            // Countdown timer
            HUDCountdownText(
                clock: timerModel.clock,
                showLeft: timerModel.showLeftInHUD,
                fontSize: timerFontSize,
                weight: timerFontWeight,
                design: fontDesign,
                isDark: isDark,
                scale: scale
            )
            .offset(y: shouldShowTaskTitle ? (-0.75 * scale) : 0)
        }
        .fixedSize()
    }

    // MARK: - Hovered Pill Content
    @ViewBuilder
    private func hoveredPillContent(
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        scale: CGFloat,
        isTaskMode: Bool,
        shouldShowTaskTitle: Bool,
        displayedTask: String,
        fontDesign: Font.Design,
        baseTimerFontSize: CGFloat
    ) -> some View {
        let leftBtnCount: CGFloat = 2
        let rightBtnCount: CGFloat = (isTaskMode && (timerModel.state == .running || timerModel.state == .paused)) ? 2 : 1
        let totalBtns = leftBtnCount + rightBtnCount

        let availHeight = max(16.0, contentHeight)
        let availWidth = max(50.0, contentWidth)

        // 1. Dynamic Button Sizing:
        // When space is available, buttons are large (~20-22pt) and comfortable.
        // When space is tight, buttons adapt down to fit cleanly.
        let maxBtnSize: CGFloat = min(availHeight * 0.90, 20.5 * scale)
        let minBtnSize: CGFloat = max(11.0, 12.0 * scale)

        // Spacing between adjacent buttons on the same side
        let btnSpacing: CGFloat = max(1.0, min(3.0 * scale, maxBtnSize * 0.12))
        let totalBtnSpacing = (leftBtnCount > 1 ? btnSpacing : 0) + (rightBtnCount > 1 ? btnSpacing : 0)

        // Minimum width reserved for middle content and spacers
        let reservedMiddleWidth: CGFloat = max(availWidth * 0.28, 30.0 * scale)
        let spacerWidth: CGFloat = 3.0 * scale * 2

        let widthAvailableForBtns = max(minBtnSize * totalBtns, availWidth - reservedMiddleWidth - spacerWidth - totalBtnSpacing)
        let btnSizeCandidate = totalBtns > 0 ? (widthAvailableForBtns / totalBtns) : maxBtnSize
        let btnSize: CGFloat = max(minBtnSize, min(maxBtnSize, btnSizeCandidate))

        let iconSize: CGFloat = btnSize * 0.52

        // 2. Dynamic Middle Text Sizing:
        let leftGroupWidth = leftBtnCount * btnSize + (leftBtnCount > 1 ? btnSpacing : 0)
        let rightGroupWidth = rightBtnCount * btnSize + (rightBtnCount > 1 ? btnSpacing : 0)
        let availableMiddleWidth = max(20.0, availWidth - leftGroupWidth - rightGroupWidth - spacerWidth)

        // Adapt font size to available space: larger when space is available, smaller when tight
        let maxMiddleFontSize: CGFloat = min(availHeight * 0.72, baseTimerFontSize * 0.85)
        let minMiddleFontSize: CGFloat = max(8.0, 7.5 * scale)
        let dynamicMiddleFontSize = min(maxMiddleFontSize, max(minMiddleFontSize, availableMiddleWidth * (isTaskMode && shouldShowTaskTitle ? 0.22 : 0.28)))

        HStack(alignment: .center, spacing: 0) {
            // Left buttons group
            HStack(spacing: btnSpacing) {
                Button(action: {
                    timerModel.cancel()
                }) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: iconSize * 0.92, weight: .bold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: btnSize, height: btnSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Stop timer and hide HUD")

                Button(action: {
                    timerModel.restart()
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: iconSize * 0.92, weight: .bold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: btnSize, height: btnSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Restart current timer")
            }

            Spacer(minLength: 2 * scale)

            // Middle: Task name on hover in task mode (if showTaskInHUD enabled and non-empty), else timer
            Group {
                if isTaskMode && shouldShowTaskTitle {
                    Text(displayedTask)
                        .font(.system(size: dynamicMiddleFontSize, weight: .medium, design: fontDesign))
                        .foregroundColor(hudPrimaryTextColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.55)
                } else {
                    HUDCountdownText(
                        clock: timerModel.clock,
                        showLeft: false,
                        fontSize: dynamicMiddleFontSize,
                        weight: .semibold,
                        design: fontDesign,
                        isDark: isDark,
                        scale: scale,
                        minScale: 0.55,
                        customColor: hudPrimaryTextColor
                    )
                }
            }
            .layoutPriority(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Spacer(minLength: 2 * scale)

            // Right buttons group
            HStack(spacing: btnSpacing) {
                Button(action: {
                    timerModel.togglePlayPause()
                }) {
                    Image(systemName: timerModel.state == .running ? "pause.fill" : "play.fill")
                        .font(.system(size: iconSize * 1.05, weight: .semibold))
                        .foregroundColor(hudPrimaryTextColor)
                        .frame(width: btnSize, height: btnSize)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help(timerModel.state == .running ? "Pause" : "Start")

                if isTaskMode && (timerModel.state == .running || timerModel.state == .paused) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            timerModel.completeCurrentTask()
                        }
                    }) {
                        Image(systemName: "checkmark")
                            .font(.system(size: iconSize * 1.0, weight: .bold))
                            .foregroundColor(Color.runningDot)
                            .frame(width: btnSize, height: btnSize)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                    .help(timerModel.isLastTask ? "Finish all tasks" : "Complete task")
                }
            }
        }
    }

    // MARK: - Expanded Card View
    @ViewBuilder
    private func expandedCardView(scale: CGFloat) -> some View {
        let isTaskMode = timerModel.isTaskMode
        let fontDesign = timerModel.hudFontDesign.design
        let cardWidth: CGFloat = 310

        cardContainer(scale: scale) {
            Group {
                if timerModel.isHandOffActive {
                    expandedHandOffContent(scale: scale)
                        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        // 1. Header row
                        HStack(alignment: .center, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(isTaskMode ? "Tasks" : "Focus Timer")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(hudPrimaryTextColor)

                                if isTaskMode && timerModel.totalTasksCount > 0 {
                                    Text("\(timerModel.completedTasksCount)/\(timerModel.totalTasksCount) done")
                                        .font(.system(size: 10.75, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(taskBadgeFgColor)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: true)
                                }
                            }
                            Spacer()

                            // Collapse button
                            Button(action: {
                                collapseHUD()
                            }) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(hudSecondaryTextColor)
                                    .frame(width: 22, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .hudControlRegion()
                            .help("Collapse to pill")
                        }
                        .padding(.horizontal, 2)
            
                        // 2. Main Content Section
                        if isTaskMode {
                            // Task mode: Purely view-only task list
                            taskFlowContent
                        } else {
                            // Single timer mode: Countdown + Quick Presets
                            singleTimerContent(fontDesign: fontDesign)
                        }

                        // 3. Footer row: Only Pause and Next/Finish for task mode, or simple timer controls
                        footerControlsRow(fontDesign: fontDesign)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(width: cardWidth)
            .animation(.spring(response: 0.38, dampingFraction: 0.90), value: timerModel.isHandOffActive)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16 * min(scale, 1.3), style: .continuous))
        .scaleEffect(isExpandedCardHovering ? 1.015 : 1.0, anchor: .center)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isExpandedCardHovering)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                isExpandedCardHovering = hovering
            }
        }
        .onDisappear {
            isExpandedCardHovering = false
        }
    }

    // MARK: - Expanded Hand-Off
    @ViewBuilder
    private func expandedHandOffContent(scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(hudPrimaryTextColor)

                Text("Time’s up")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(hudPrimaryTextColor)

                Spacer()

                Button(action: {
                    timerModel.restart()
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Restart current timer")

                Button(action: {
                    timerModel.cancel()
                }) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Stop timer and hide HUD")

                Button(action: {
                    collapseHUD()
                }) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Collapse to pill")
            }

            HStack(spacing: 8) {
                Text(handOffTaskTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(hudPrimaryTextColor)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(timerModel.currentTaskActiveTimeFormatted)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(hudTertiaryTextColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
                    .layoutPriority(3)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hudSubtleFillColor.opacity(0.72))
            )

            HStack(spacing: 8) {
                if let nextTask = handOffNextTask {
                    Button(action: {
                        timerModel.advanceToNextTask()
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text(handOffNextTaskTitle)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(nextTask.formattedMinutes)
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                                .opacity(0.72)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: true)
                        }
                        .foregroundColor(handOffActionColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(handOffActionColor.opacity(isDark ? 0.16 : 0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(handOffActionColor.opacity(0.22), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                    .help("Complete this task and start \(handOffNextTaskTitle)")
                } else {
                    Button(action: {
                        timerModel.advanceToNextTask()
                    }) {
                        Label("Finish", systemImage: "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(handOffActionColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(handOffActionColor.opacity(isDark ? 0.16 : 0.10))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(handOffActionColor.opacity(0.22), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                    .fixedSize()
                    .help("Complete this task and finish")

                    Spacer()
                }

                handOffAddTimeMenu(compact: false)
            }
        }
    }

    // MARK: - Task Flow Content (View Only)
    @ViewBuilder
    private var taskFlowContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Segmented / Linear Progress Track
            GeometryReader { barGeo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(hudSubtleFillColor)
                        .frame(height: 3)

                    Capsule()
                        .fill(Color.runningDot)
                        .frame(
                            width: max(3, barGeo.size.width * CGFloat(timerModel.taskProgressRatio)),
                            height: 3
                        )
                        .animation(.easeInOut(duration: 0.25), value: timerModel.taskProgressRatio)
                }
            }
            .frame(height: 3)
            .padding(.horizontal, 1)

            // Tasks List (View Only - No checkboxes, no text editing, no add/delete)
            let taskRowPitch: CGFloat = 27.0
            let maxHUDTasksHeight: CGFloat = 190.0
            let listHeight = min(maxHUDTasksHeight, max(taskRowPitch, CGFloat(timerModel.tasks.count) * taskRowPitch))

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(Array(timerModel.tasks.enumerated()), id: \.element.id) { index, task in
                            hudTaskRow(task: task, index: index)
                                .id(task.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: listHeight)
                .onChange(of: timerModel.currentTaskIndex) { newIndex in
                    if newIndex < timerModel.tasks.count {
                        let taskId = timerModel.tasks[newIndex].id
                        withAnimation(.easeInOut(duration: 0.28)) {
                            scrollProxy.scrollTo(taskId, anchor: .center)
                        }
                    }
                }
                .onAppear {
                    guard timerModel.currentTaskIndex < timerModel.tasks.count else { return }
                    let taskId = timerModel.tasks[timerModel.currentTaskIndex].id
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.28)) {
                            scrollProxy.scrollTo(taskId, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    // MARK: - HUD Task Row (Interactive)
    @ViewBuilder
    private func hudTaskRow(task: FocusTaskSlot, index: Int) -> some View {
        let isCurrent = (index == timerModel.currentTaskIndex && !task.isCompleted)
        let isRunning = (timerModel.state == .running && isCurrent)
        let isHoveringComplete = hoveringCompleteTaskId == task.id

        HStack(spacing: 6) {
            // Checkmark button: toggles task completion (matches card view behaviour)
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if let taskIdx = timerModel.tasks.firstIndex(where: { $0.id == task.id }) {
                        timerModel.completeTask(at: taskIdx)
                    }
                }
            }) {
                Group {
                    if task.isCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color.runningDot)
                    } else if isHoveringComplete {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 13))
                            .foregroundColor(
                                isCurrent ? Color.runningDot.opacity(0.72) : hudSecondaryTextColor.opacity(0.65)
                            )
                    } else {
                        Circle()
                            .strokeBorder(
                                isCurrent
                                    ? (isDark ? Color.white.opacity(0.70) : Color.black.opacity(0.60))
                                    : hudTertiaryTextColor,
                                lineWidth: isCurrent ? 1.25 : 1.0
                            )
                            .frame(width: 8.5, height: 8.5)
                            .padding(2.25)
                    }
                }
                .frame(width: 15, height: 15)
                .contentShape(Rectangle())
                .animation(.easeInOut(duration: 0.12), value: isHoveringComplete)
                .animation(.easeInOut(duration: 0.2), value: task.isCompleted)
            }
            .buttonStyle(.plain)
            .hudControlRegion()
            .onHover { hovering in
                hoveringCompleteTaskId = hovering ? task.id : nil
            }
            .help(task.isCompleted ? "Mark as uncompleted" : (isCurrent ? "Mark current task complete" : "Mark task complete"))

            // Task title (read-only)
            let taskTitle = capitalizedTaskTitle(task.title, fallback: "Task \(index + 1)")
            Text(taskTitle)
                .font(.system(size: 12, weight: isCurrent ? .medium : .regular))
                .foregroundColor(task.isCompleted ? hudTertiaryTextColor.opacity(0.75) : (isCurrent ? hudPrimaryTextColor : hudSecondaryTextColor))
                .strikethrough(task.isCompleted, color: hudTertiaryTextColor.opacity(0.55))
                .lineLimit(1)

            Spacer(minLength: 0)

            // Duration or time spent pill with hourglass icon
            HStack(spacing: 2.5) {
                if task.isCompleted {
                    Image(systemName: "hourglass")
                        .font(.system(size: 8.5, weight: .medium))
                    Text(task.timeSpentFormatted)
                } else {
                    Text(task.formattedMinutes)
                }
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(task.isCompleted ? hudTertiaryTextColor.opacity(0.80) : hudSecondaryTextColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: true)
            .layoutPriority(2)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(hudSubtleFillColor)
            )
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    isCurrent
                        ? (isRunning ? Color.runningDot.opacity(0.09) : Color.runningDot.opacity(0.05))
                        : Color.clear
                )
        )
        .overlay(
            Group {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.runningDot.opacity(isRunning ? 0.35 : 0.22), lineWidth: 0.75)
                }
            }
        )
    }

    // MARK: - Single Timer Content (Simple controller)
    @ViewBuilder
    private func singleTimerContent(fontDesign: Font.Design) -> some View {
        VStack(spacing: 10) {
            // Large Countdown Display
            HUDCountdownText(
                clock: timerModel.clock,
                showLeft: false,
                fontSize: 28,
                weight: .semibold,
                design: fontDesign,
                isDark: isDark,
                scale: 1.0
            )
            .padding(.top, 2)

            // Quick Presets chips row
            HStack(spacing: 6) {
                ForEach(timerModel.activePresets, id: \.self) { mins in
                    let isSelected = Int(round(timerModel.duration / 60)) == mins
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            timerModel.setDuration(minutes: Double(mins))
                            if timerModel.state == .idle || timerModel.state == .finished {
                                timerModel.start()
                            }
                        }
                    }) {
                        Text("\(mins)m")
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            .foregroundColor(isSelected ? hudPrimaryTextColor : hudSecondaryTextColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? hudSubtleFillColor.opacity(1.35) : hudSubtleFillColor)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? hudTertiaryTextColor.opacity(0.55) : Color.clear, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Footer Controls Row
    @ViewBuilder
    private func footerControlsRow(fontDesign: Font.Design) -> some View {
        let isTaskMode = timerModel.isTaskMode

        HStack(alignment: .center, spacing: 6) {
            if isTaskMode {
                // Task mode keeps timer lifecycle controls together in the footer.
                HUDCountdownText(
                    clock: timerModel.clock,
                    showLeft: false,
                    fontSize: 14.5,
                    weight: .semibold,
                    design: fontDesign,
                    isDark: isDark,
                    scale: 1.0
                )
                .layoutPriority(4)

                Button(action: {
                    timerModel.cancel()
                }) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Stop timer and hide HUD")

                Button(action: {
                    timerModel.restart()
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(hudSecondaryTextColor)
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .help("Restart current timer")

                Spacer(minLength: 2)

                // Play / Pause Button
                Button(action: {
                    timerModel.togglePlayPause()
                }) {
                    HStack(spacing: 3.5) {
                        Image(systemName: timerModel.state == .running ? "pause.fill" : "play.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(timerModel.state == .running ? "Pause" : "Start")
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(isDark ? .black : .white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(isDark ? Color.white : Color.black)
                    )
                }
                .buttonStyle(.plain)
                .hudControlRegion()
                .fixedSize(horizontal: true, vertical: false)

                // Blue checkmark button to finish/complete task
                if timerModel.state == .running || timerModel.state == .paused {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            timerModel.completeCurrentTask()
                        }
                    }) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                            Text(timerModel.isLastTask ? "Finish" : "Complete")
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundColor(Color.runningDot)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule()
                                .fill(Color.runningDot.opacity(isDark ? 0.20 : 0.12))
                        )
                    }
                    .buttonStyle(.plain)
                    .hudControlRegion()
                    .fixedSize(horizontal: true, vertical: false)
                    .help(timerModel.isLastTask ? "Complete final task and finish" : "Complete current task and move to next")
                }
            } else {
                // Single Timer Mode: Simple Controls (Cancel / Restart + Play/Pause)
                if timerModel.state != .idle {
                    HStack(spacing: 6) {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                timerModel.cancel()
                            }
                        }) {
                            Text("Cancel")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(hudSecondaryTextColor)
                        }
                        .buttonStyle(.plain)
                        .hudControlRegion()

                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                timerModel.restart()
                            }
                        }) {
                            Text("Restart")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(hudSecondaryTextColor)
                        }
                        .buttonStyle(.plain)
                        .hudControlRegion()
                    }
                }

                Spacer()

                // Primary Play / Pause Button
                Button(action: {
                    timerModel.togglePlayPause()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: timerModel.state == .running ? "pause.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(timerModel.state == .running ? "Pause" : "Start")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(isDark ? .black : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(isDark ? Color.white : Color.black)
                    )
                }
                .buttonStyle(.plain)
                .hudControlRegion()
            }
        }
        .padding(.top, 2)
        .padding(.horizontal, 2)
    }
}

// MARK: - HUD Countdown Text
private struct HUDCountdownText: View {
    @ObservedObject var clock: TimerClock
    var showLeft: Bool = false
    let fontSize: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let isDark: Bool
    var scale: CGFloat = 1.0
    var minScale: CGFloat = 0.80
    var customColor: Color? = nil

    private var textColor: Color {
        customColor ?? (isDark ? Color.white.opacity(0.96) : Color.black.opacity(0.90))
    }

    var body: some View {
        Text(showLeft ? "\(clock.rawHUDFormattedTime) left" : clock.rawHUDFormattedTime)
            .font(.system(size: fontSize, weight: weight, design: design))
            .monospacedDigit()
            .foregroundColor(textColor)
            .lineLimit(1)
            .minimumScaleFactor(minScale)
            // Time values are short and semantically indivisible. Allow their
            // container to grow instead of ever replacing seconds with an
            // ellipsis under horizontal layout pressure.
            .fixedSize(horizontal: true, vertical: true)
            .layoutPriority(4)
    }
}

// MARK: - Floating HUD Window
private class FloatingHUDWindow: NSWindow {
    private static let clickDragThreshold: CGFloat = 7

    var onEscapeKey: (() -> Void)?
    var onLeftClick: (() -> Void)?
    var onPointerDragged: (() -> Void)?
    var onPrimaryInteractionEnded: ((Bool) -> Void)?
    var primaryStateToken: (() -> Int)?
    var onDragStarted: (() -> Void)?
    var onDragEnded: ((NSRect, NSRect) -> Void)?
    private var primaryDownScreenLocation: NSPoint?
    private var primaryInteractionDragged = false
    private var primaryInteractionBeganOnControl = false
    private var primaryDownStateToken: Int?
    private var dragStartFrame: NSRect?
    private var isDraggingSurface = false

    override func performDrag(with event: NSEvent) {
        let initialFrame = frame
        onDragStarted?()
        super.performDrag(with: event)
        let finalFrame = frame
        let dragDistance = hypot(finalFrame.minX - initialFrame.minX, finalFrame.minY - initialFrame.minY)
        if dragDistance < Self.clickDragThreshold, finalFrame.origin != initialFrame.origin {
            setFrameOrigin(initialFrame.origin)
        }
        onDragEnded?(initialFrame, dragDistance >= Self.clickDragThreshold ? finalFrame : initialFrame)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let screenLocation = convertPoint(toScreen: event.locationInWindow)
            primaryDownScreenLocation = screenLocation
            dragStartFrame = frame
            isDraggingSurface = false
            primaryInteractionDragged = false
            primaryInteractionBeganOnControl = isInteractiveControl(at: screenLocation)
            primaryDownStateToken = primaryStateToken?()
            super.sendEvent(event)
            updatePrimaryInteractionDistance(with: event)
            if NSEvent.pressedMouseButtons & 1 == 0 {
                finishPrimaryInteraction()
            }

        case .leftMouseDragged:
            let wasDragging = primaryInteractionDragged
            updatePrimaryInteractionDistance(with: event)
            if primaryInteractionDragged && !wasDragging {
                onPointerDragged?()
            }
            if primaryInteractionDragged, !primaryInteractionBeganOnControl,
               let start = primaryDownScreenLocation, let initialFrame = dragStartFrame {
                if !isDraggingSurface {
                    isDraggingSurface = true
                    onDragStarted?()
                }
                let pointer = convertPoint(toScreen: event.locationInWindow)
                setFrameOrigin(NSPoint(
                    x: initialFrame.minX + pointer.x - start.x,
                    y: initialFrame.minY + pointer.y - start.y
                ))
                return
            }
            super.sendEvent(event)

        case .leftMouseUp:
            updatePrimaryInteractionDistance(with: event)
            if isDraggingSurface {
                isDraggingSurface = false
                if let initialFrame = dragStartFrame {
                    onDragEnded?(initialFrame, frame)
                }
                finishPrimaryInteraction(with: event)
                dragStartFrame = nil
                return
            }
            super.sendEvent(event)
            finishPrimaryInteraction(with: event)
            dragStartFrame = nil

        default:
            super.sendEvent(event)
        }
    }

    private func updatePrimaryInteractionDistance(with event: NSEvent? = nil) {
        if let start = primaryDownScreenLocation {
            let current = event.map { convertPoint(toScreen: $0.locationInWindow) } ?? NSEvent.mouseLocation
            if hypot(current.x - start.x, current.y - start.y) >= Self.clickDragThreshold {
                primaryInteractionDragged = true
            }
        }
        // Deliberately do not compare the window frame here. The HUD may still
        // be animating under a stationary pointer, which must remain a click.
    }

    private func finishPrimaryInteraction(with event: NSEvent? = nil) {
        guard primaryDownScreenLocation != nil else { return }
        updatePrimaryInteractionDistance(with: event)
        let presentationChanged = primaryDownStateToken != nil && primaryDownStateToken != primaryStateToken?()
        let shouldClick = !primaryInteractionDragged && !primaryInteractionBeganOnControl && !presentationChanged
        let wasDrag = primaryInteractionDragged
        primaryDownScreenLocation = nil
        primaryInteractionDragged = false
        primaryInteractionBeganOnControl = false
        primaryDownStateToken = nil
        onPrimaryInteractionEnded?(wasDrag)
        if shouldClick {
            onLeftClick?()
        }
    }

    private func isInteractiveControl(at screenPoint: NSPoint) -> Bool {
        if let contentView,
           containsMarkedControl(in: contentView, at: screenPoint) {
            return true
        }

        if var element = contentView?.accessibilityHitTest(screenPoint) as? NSAccessibilityProtocol {
            for _ in 0..<12 {
                if isInteractiveAccessibilityRole(element.accessibilityRole()) {
                    return true
                }
                guard let parent = element.accessibilityParent() as? NSAccessibilityProtocol else { break }
                element = parent
            }
        }

        // SwiftUI's accessibility hit-test can return a drawing/group element
        // instead of the Button or Menu that owns it. Search the accessibility
        // subtree by screen-space frame as a fallback so control clicks never
        // fall through to the window-level expand/collapse gesture.
        guard let root = contentView as NSAccessibilityProtocol? else { return false }
        var visited = Set<ObjectIdentifier>()
        return containsInteractiveAccessibilityElement(
            root,
            at: screenPoint,
            depthRemaining: 16,
            visited: &visited
        )
    }

    private func containsInteractiveAccessibilityElement(
        _ element: NSAccessibilityProtocol,
        at screenPoint: NSPoint,
        depthRemaining: Int,
        visited: inout Set<ObjectIdentifier>
    ) -> Bool {
        guard depthRemaining > 0 else { return false }
        let identifier = ObjectIdentifier(element as AnyObject)
        guard visited.insert(identifier).inserted else { return false }

        if isInteractiveAccessibilityRole(element.accessibilityRole()),
           element.accessibilityFrame().contains(screenPoint) {
            return true
        }

        for child in element.accessibilityChildren() ?? [] {
            if let child = child as? NSAccessibilityProtocol,
               containsInteractiveAccessibilityElement(
                    child,
                    at: screenPoint,
                    depthRemaining: depthRemaining - 1,
                    visited: &visited
               ) {
                return true
            }
        }
        return false
    }

    private func containsMarkedControl(in view: NSView, at screenPoint: NSPoint) -> Bool {
        for subview in view.subviews {
            if let marker = subview as? HUDControlRegionView,
               marker.window === self {
                let windowRect = marker.convert(marker.bounds, to: nil)
                if convertToScreen(windowRect).contains(screenPoint) {
                    return true
                }
            }
            if containsMarkedControl(in: subview, at: screenPoint) {
                return true
            }
        }
        return false
    }

    private func isInteractiveAccessibilityRole(_ role: NSAccessibility.Role?) -> Bool {
        role == .button || role == .menuButton || role == .popUpButton ||
        role == .textField || role == .checkBox || role == .radioButton || role == .slider
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc key
            onEscapeKey?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - HUD Control Hit Regions
// SwiftUI controls inside a non-key NSWindow are not consistently returned by
// AppKit accessibility hit-testing. These transparent background views give the
// window an exact, deterministic screen-space region for each control without
// intercepting the control's own mouse events.
final class HUDControlRegionView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct HUDControlRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> HUDControlRegionView {
        HUDControlRegionView(frame: .zero)
    }

    func updateNSView(_ nsView: HUDControlRegionView, context: Context) {}
}

private extension View {
    func hudControlRegion() -> some View {
        background(HUDControlRegion())
    }
}

// MARK: - Floating HUD Controller
@MainActor
public class FloatingHUDController: NSObject {
    private(set) var window: NSWindow?
    private var timerModel: TimerModel
    let presentationState = HUDPresentationState(isPresented: false)
    private var isCurrentlyVisible = false
    private var hideWorkItem: DispatchWorkItem?
    private var resizeWorkItem: DispatchWorkItem?
    private var frameAnimationTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var placement: HUDWindowPlacement
    private var selectedPosition: HUDPosition
    private var draggedPresentation: (identity: HUDLayoutIdentity, placement: HUDWindowPlacement)?
    private let positionDefaults: UserDefaults
    private var placementScreenNumber: NSNumber?
    private var isUserDragging = false
    private var isApplyingLayout = false
    private var lastManagedFrame: NSRect?
    private var frameAnimationIdentity: HUDLayoutIdentity?
    private var frameAnimationStartFrame = NSRect.zero
    private var frameAnimationTargetFrame = NSRect.zero
    private var frameAnimationStartTime: TimeInterval = 0
    private var activeFrameAnimationDuration: TimeInterval = 0
    private var interactionInterruptedFrameAnimation = false
    private let layoutTransitionDuration: TimeInterval
    private(set) var lastMeasurement: HUDLayoutMeasurement?

    public init(
        timerModel: TimerModel,
        positionDefaults: UserDefaults = .standard,
        layoutTransitionDuration: TimeInterval = 0.28
    ) {
        self.timerModel = timerModel
        self.selectedPosition = timerModel.hudPosition
        self.positionDefaults = positionDefaults
        self.layoutTransitionDuration = layoutTransitionDuration
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var center = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
        if timerModel.hudPosition == .free {
            if let x = positionDefaults.object(forKey: "hudCustomCenterX") as? Double,
               let y = positionDefaults.object(forKey: "hudCustomCenterY") as? Double {
                center = CGPoint(x: x, y: y)
            } else if let x = positionDefaults.object(forKey: "hudCustomPositionX") as? Double,
                      let y = positionDefaults.object(forKey: "hudCustomPositionY") as? Double {
                center = CGPoint(x: x + 80, y: y + 30)
            }
        }
        self.placement = HUDWindowPlacement(center: center)
        let anchorScreen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? screen
        self.placementScreenNumber = anchorScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        super.init()
        setupWindow()
        bindModel()
        updateVisibility(animated: false)
    }

    private var layoutIdentity: HUDLayoutIdentity {
        HUDLayoutIdentity(
            kind: HUDLayoutKind(isExpanded: presentationState.isExpanded,
                                isTaskMode: timerModel.isTaskMode,
                                isHandOffActive: timerModel.isHandOffActive),
            revision: presentationState.layoutRevision
        )
    }

    private var placementScreen: NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber) == placementScreenNumber
        } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func bindModel() {
        timerModel.$hudPosition
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] position in
                guard let self, self.timerModel.hudPosition == position else { return }
                if position == .free, self.selectedPosition != .free, let frame = self.window?.frame {
                    // Choosing Free in settings keeps the current visible location.
                    self.placement.center = CGPoint(x: frame.midX, y: frame.midY)
                    self.persistAnchor()
                }
                self.selectedPosition = position
                if position != .free, let screen = self.window?.screen ?? NSScreen.main {
                    self.draggedPresentation = nil
                    self.placementScreenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                }
                self.applyCurrentLayout()
            }
            .store(in: &cancellables)

        timerModel.$hudAppearance
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateWindowAppearance() }
            .store(in: &cancellables)

        Publishers.Merge(
            Publishers.CombineLatest4(timerModel.$showFloatingHUD, timerModel.$state, timerModel.$tasks, timerModel.$hasActiveTaskSession).map { _ in () }.eraseToAnyPublisher(),
            timerModel.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.updateVisibility(animated: true) }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyCurrentLayout() }
            .store(in: &cancellables)

        // isMovableByWindowBackground can move a borderless NSWindow without
        // calling performDrag(with:). Observe the window itself so every real
        // movement detaches the HUD from its named preset and becomes Custom.
        if let window {
            NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: window)
                .sink { [weak self] _ in self?.captureUnmanagedWindowMove() }
                .store(in: &cancellables)
        }
    }

    private func setupWindow() {
        let screenRect = placementScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let initialFrame = placement.frame(for: CGSize(width: 160, height: 60),
                                           position: timerModel.hudPosition, visibleFrame: screenRect)
        let window = FloatingHUDWindow(contentRect: initialFrame, styleMask: [.borderless],
                                       backing: .buffered, defer: false)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.onEscapeKey = { [weak self] in self?.presentationState.isExpanded = false }
        window.onLeftClick = { [weak self] in self?.toggleExpandedFromHUD() }
        window.primaryStateToken = { [weak self] in self?.presentationState.layoutRevision ?? 0 }
        window.onPointerDragged = { [weak self] in self?.handlePointerDragged() }
        window.onPrimaryInteractionEnded = { [weak self] wasDrag in
            self?.finishPointerInteraction(wasDrag: wasDrag)
        }
        window.onDragStarted = { [weak self] in self?.beginUserDrag() }
        window.onDragEnded = { [weak self] initialFrame, finalFrame in
            self?.finishUserDrag(from: initialFrame, to: finalFrame)
        }

        var hudView = FloatingHUDView(timerModel: timerModel, presentationState: presentationState)
        hudView.onLayoutChange = { [weak self] measurement in self?.scheduleLayout(measurement) }
        let hostingView = NSHostingView(rootView: hudView)
        // The controller owns the window frame. NSHostingView must not apply
        // another automatic resize while outgoing/incoming views coexist.
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView = hostingView
        self.window = window
        lastManagedFrame = initialFrame
        updateWindowAppearance()
    }

    private func updateWindowAppearance() {
        switch timerModel.hudAppearance {
        case .light: window?.appearance = NSAppearance(named: .aqua)
        case .dark: window?.appearance = NSAppearance(named: .darkAqua)
        case .system: window?.appearance = nil
        }
    }

    func toggleExpandedFromHUD() {
        guard timerModel.isTaskMode else { return }
        presentationState.isExpanded.toggle()
    }

    func beginUserDrag() {
        isUserDragging = true
        resizeWorkItem?.cancel()
        presentationState.noteWindowMoved()
        interruptFrameAnimationForInteraction()
    }

    private func handlePointerDragged() {
        presentationState.noteWindowMoved()
        interruptFrameAnimationForInteraction()
    }

    private func finishPointerInteraction(wasDrag: Bool) {
        guard wasDrag, interactionInterruptedFrameAnimation else { return }
        animateCurrentLayout(isExpanding: Self.isExpandedLayout(layoutIdentity.kind))
    }

    /// Only an actual drag changes the saved position. Window resize/move
    /// notifications and animation callbacks never write to the anchor.
    func finishUserDrag(from initialFrame: NSRect, to finalFrame: NSRect) {
        isUserDragging = false
        guard initialFrame.origin != finalFrame.origin else {
            return
        }
        presentationState.noteWindowMoved()
        let shouldResumeFrameAnimation = interactionInterruptedFrameAnimation
        cancelFrameAnimation()
        placement.userDragged(from: initialFrame, to: finalFrame, position: timerModel.hudPosition)
        // A clamped expanded card can be offset from its logical pill anchor.
        // Keep the user's visible drag until the next toggle; don't snap it back
        // by immediately reapplying that earlier clamp.
        draggedPresentation = (layoutIdentity, HUDWindowPlacement(center: CGPoint(x: finalFrame.midX, y: finalFrame.midY)))
        if let screen = window?.screen {
            placementScreenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        }
        lastManagedFrame = finalFrame
        selectedPosition = .free
        timerModel.hudPosition = .free
        persistAnchor()
        if shouldResumeFrameAnimation {
            animateCurrentLayout(isExpanding: Self.isExpandedLayout(layoutIdentity.kind))
        } else {
            applyCurrentLayout()
        }
    }

    private func captureUnmanagedWindowMove() {
        guard !isApplyingLayout, !isUserDragging, let window,
              let initialFrame = lastManagedFrame else { return }
        let finalFrame = window.frame
        guard initialFrame.origin != finalFrame.origin else { return }

        presentationState.noteWindowMoved()
        placement.userDragged(from: initialFrame, to: finalFrame, position: timerModel.hudPosition)
        draggedPresentation = (layoutIdentity, HUDWindowPlacement(center: CGPoint(x: finalFrame.midX, y: finalFrame.midY)))
        if let screen = window.screen {
            placementScreenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        }
        lastManagedFrame = finalFrame
        selectedPosition = .free
        if timerModel.hudPosition != .free {
            timerModel.hudPosition = .free
        }
        persistAnchor()
    }

    private func persistAnchor() {
        positionDefaults.set(placement.center.x, forKey: "hudCustomCenterX")
        positionDefaults.set(placement.center.y, forKey: "hudCustomCenterY")
        // Centers are now canonical; retire legacy origin-only values on drag.
        positionDefaults.removeObject(forKey: "hudCustomPositionX")
        positionDefaults.removeObject(forKey: "hudCustomPositionY")
    }

    private func scheduleLayout(_ measurement: HUDLayoutMeasurement) {
        guard measurement.identity == layoutIdentity else { return }
        resizeWorkItem?.cancel()
        // Defer out of SwiftUI's layout pass, retaining the presentation identity.
        // A rapid second toggle invalidates this measurement before it can resize.
        let work = DispatchWorkItem { [weak self] in self?.acceptLayout(measurement) }
        resizeWorkItem = work
        DispatchQueue.main.async(execute: work)
    }

    func acceptLayout(_ measurement: HUDLayoutMeasurement) {
        guard measurement.identity == layoutIdentity,
              measurement.size.width.isFinite, measurement.size.height.isFinite,
              measurement.size.width > 0, measurement.size.height > 0 else { return }
        let previousKind = lastMeasurement?.identity.kind
        lastMeasurement = measurement
        let changedPresentation = previousKind.map {
            Self.isExpandedLayout($0) != Self.isExpandedLayout(measurement.identity.kind)
        } ?? false
        if changedPresentation && layoutTransitionDuration > 0 {
            animateCurrentLayout(isExpanding: Self.isExpandedLayout(measurement.identity.kind))
        } else {
            cancelFrameAnimation()
            applyCurrentLayout()
        }
    }

    private static func isExpandedLayout(_ kind: HUDLayoutKind) -> Bool {
        kind == .expanded || kind == .expandedCompletion
    }

    private func cancelFrameAnimation() {
        frameAnimationTimer?.invalidate()
        frameAnimationTimer = nil
        frameAnimationIdentity = nil
        isApplyingLayout = false
    }

    private func interruptFrameAnimationForInteraction() {
        guard frameAnimationIdentity != nil || frameAnimationTimer != nil,
              let window else { return }
        let presentationFrame = window.frame
        interactionInterruptedFrameAnimation = true
        cancelFrameAnimation()
        // A direct frame write stops AppKit's animator at the exact frame the
        // user pressed, making that partially expanded/collapsed HUD draggable.
        isApplyingLayout = true
        window.setFrame(presentationFrame, display: true, animate: false)
        lastManagedFrame = presentationFrame
        isApplyingLayout = false
    }

    private func animateCurrentLayout(isExpanding _: Bool) {
        guard let window, let measurement = lastMeasurement,
              measurement.identity == layoutIdentity,
              let targetFrame = targetFrame(for: measurement) else { return }
        guard window.frame != targetFrame else {
            cancelFrameAnimation()
            return
        }

        cancelFrameAnimation()
        interactionInterruptedFrameAnimation = false
        let identity = measurement.identity
        frameAnimationIdentity = identity
        let startFrame = window.frame
        let duration = max(0.08, layoutTransitionDuration)
        frameAnimationStartFrame = startFrame
        frameAnimationTargetFrame = targetFrame
        frameAnimationStartTime = ProcessInfo.processInfo.systemUptime
        activeFrameAnimationDuration = duration
        isApplyingLayout = true

        // Drive every frame ourselves instead of handing ownership to
        // NSWindow.animator(). This starts on the current run-loop turn and can
        // be invalidated immediately when the pointer begins to drag.
        let timer = Timer(timeInterval: 1.0 / 120.0, target: self,
                          selector: #selector(advanceFrameAnimation(_:)),
                          userInfo: nil, repeats: true)
        frameAnimationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func advanceFrameAnimation(_ timer: Timer) {
        guard timer === frameAnimationTimer,
              let window,
              frameAnimationIdentity == layoutIdentity else {
            timer.invalidate()
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - frameAnimationStartTime
        let progress = min(1, max(0, elapsed / activeFrameAnimationDuration))
        let eased = 1 - pow(1 - progress, 3)
        let start = frameAnimationStartFrame
        let target = frameAnimationTargetFrame
        let frame = NSRect(
            x: start.minX + (target.minX - start.minX) * eased,
            y: start.minY + (target.minY - start.minY) * eased,
            width: start.width + (target.width - start.width) * eased,
            height: start.height + (target.height - start.height) * eased
        )
        lastManagedFrame = frame
        window.setFrame(frame, display: true, animate: false)

        if progress >= 1 {
            timer.invalidate()
            frameAnimationTimer = nil
            frameAnimationIdentity = nil
            isApplyingLayout = false
            lastManagedFrame = target
        }
    }

    private func targetFrame(for measurement: HUDLayoutMeasurement) -> NSRect? {
        guard let screen = placementScreen else { return nil }
        let size = CGSize(width: ceil(measurement.size.width), height: ceil(measurement.size.height))
        let currentPlacement = draggedPresentation?.identity == measurement.identity
            ? draggedPresentation!.placement : placement
        return currentPlacement.frame(for: size, position: timerModel.hudPosition, visibleFrame: screen.visibleFrame)
    }

    private func applyCurrentLayout() {
        guard !isUserDragging, let window, let measurement = lastMeasurement,
              measurement.identity == layoutIdentity,
              let frame = targetFrame(for: measurement) else { return }
        guard window.frame != frame else { return }
        if frameAnimationIdentity == measurement.identity {
            return
        }
        // One synchronous frame writer prevents overlapping AppKit animations
        // from applying stale frames. SwiftUI still animates the content.
        lastManagedFrame = frame
        isApplyingLayout = true
        window.setFrame(frame, display: true, animate: false)
        isApplyingLayout = false
    }

    public func updateVisibility(animated: Bool = true) {
        let shouldBeVisible = timerModel.shouldShowFloatingHUD
        guard shouldBeVisible != isCurrentlyVisible else { return }
        isCurrentlyVisible = shouldBeVisible
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if shouldBeVisible {
            // Default to expanded view in task mode when the HUD first appears
            if timerModel.isTaskMode && !presentationState.isExpanded {
                presentationState.isExpanded = true
            }
            applyCurrentLayout()
            window?.orderFrontRegardless()
            if animated {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isCurrentlyVisible else { return }
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                        self.presentationState.isPresented = true
                    }
                }
            } else {
                presentationState.isPresented = true
            }
        } else if animated {
            withAnimation(.easeInOut(duration: 0.20)) {
                presentationState.isPresented = false
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.isCurrentlyVisible else { return }
                self.window?.orderOut(nil)
            }
            hideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
        } else {
            presentationState.isPresented = false
            window?.orderOut(nil)
        }
    }

    public func setVisible(_ visible: Bool, animated: Bool = true) {
        updateVisibility(animated: animated)
    }
}
