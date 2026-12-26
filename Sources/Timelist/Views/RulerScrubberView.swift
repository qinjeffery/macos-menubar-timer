import SwiftUI
import AppKit

public struct RulerScrubberView: View {
    @ObservedObject var timerModel: TimerModel
    @ObservedObject var clock: TimerClock
    @State private var isDragging: Bool = false
    @State private var dragPositionX: CGFloat? = nil
    @State private var maxMinutesScale: Double = 60

    public init(timerModel: TimerModel) {
        self.timerModel = timerModel
        self.clock = timerModel.clock
    }

    private func appropriateMax(for minutes: Double) -> Double {
        if minutes > 120 {
            return 180
        } else if minutes > 60 {
            return 120
        } else {
            return 60
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height

            let inset: CGFloat = 4.0
            let usableWidth = max(10, width - 2 * inset)

            // Calculate current needle position X based on active display time
            let activeMinutes: Double = {
                if isDragging, let dragX = dragPositionX {
                    let fraction = max(0, min((dragX - inset) / usableWidth, 1.0))
                    return fraction * maxMinutesScale
                } else if !timerModel.isTaskMode {
                    return (timerModel.state == .running || timerModel.state == .paused) ? clock.remainingTime / 60.0 : timerModel.duration / 60.0
                } else if timerModel.selectedTaskIndex == 0 {
                    return clock.remainingTime / 60.0
                } else {
                    guard timerModel.selectedTaskIndex < timerModel.tasks.count else {
                        return clock.remainingTime / 60.0
                    }
                    return timerModel.tasks[timerModel.selectedTaskIndex].duration / 60.0
                }
            }()

            let needleFraction = max(0, min(activeMinutes / maxMinutesScale, 1.0))
            let needleX = inset + needleFraction * usableWidth

            ZStack(alignment: .leading) {
                // Background interactive surface
                Color.clear
                    .contentShape(Rectangle())

                // Ruler ticks
                Canvas { context, size in
                    let totalTicks = 60
                    let usable = size.width - 2 * inset
                    let spacing = usable / CGFloat(totalTicks)

                    for i in 0...totalTicks {
                        let x = inset + CGFloat(i) * spacing
                        let tickMinutes = Double(i) * (maxMinutesScale / 60.0)
                        let roundedMin = Int(round(tickMinutes))

                        let isSuperMajor: Bool
                        let isMajor: Bool

                        if maxMinutesScale <= 60 {
                            isSuperMajor = (roundedMin % 15 == 0)
                            isMajor = (roundedMin % 5 == 0)
                        } else if maxMinutesScale <= 120 {
                            isSuperMajor = (roundedMin % 30 == 0)
                            isMajor = (roundedMin % 10 == 0)
                        } else {
                            isSuperMajor = (roundedMin % 60 == 0)
                            isMajor = (roundedMin % 15 == 0)
                        }

                        let tickHeight: CGFloat
                        let opacity: Double

                        if isSuperMajor {
                            tickHeight = size.height * 0.78
                            opacity = 0.40
                        } else if isMajor {
                            tickHeight = size.height * 0.65
                            opacity = 0.28
                        } else {
                            tickHeight = size.height * 0.50
                            opacity = 0.18
                        }

                        let yStart = (size.height - tickHeight) / 2
                        let path = Path { p in
                            p.move(to: CGPoint(x: x, y: yStart))
                            p.addLine(to: CGPoint(x: x, y: yStart + tickHeight))
                        }

                        context.stroke(
                            path,
                            with: .color(Color.primary.opacity(opacity)),
                            lineWidth: 1.0
                        )
                    }
                }

                // Indicator needle (white/primary when idle, Apple blue when running)
                let appleBlue = Color.runningDot
                let needleColor = (timerModel.state == .running) ? appleBlue : Color.primary
                let needleShadow = (timerModel.state == .running) ? appleBlue.opacity(0.35) : Color.primary.opacity(0.25)

                RoundedRectangle(cornerRadius: 1.2)
                    .fill(needleColor)
                    .frame(width: 2.2, height: height * 0.88)
                    .shadow(color: needleShadow, radius: 1.5, x: 0, y: 0)
                    .position(x: max(inset, min(needleX, width - inset)), y: height / 2)
                    .animation(isDragging ? nil : .interactiveSpring(response: 0.25, dampingFraction: 0.85), value: needleX)
                    .animation(.easeInOut(duration: 0.6), value: timerModel.state)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard timerModel.state != .running else { return }
                        isDragging = true
                        dragPositionX = value.location.x

                        let fraction = max(0.01, min((value.location.x - inset) / usableWidth, 1.0))
                        let rawMinutes = fraction * maxMinutesScale

                        // Snap to nearest 30 seconds (0.5 min) or nearest minute
                        let snappedMinutes: Double
                        if rawMinutes <= 5 {
                            // High precision for small durations (snap to 0.5 min)
                            snappedMinutes = (rawMinutes * 2).rounded() / 2
                        } else {
                            snappedMinutes = round(rawMinutes)
                        }

                        let targetSeconds = max(30, snappedMinutes * 60)
                        if !timerModel.isTaskMode {
                            timerModel.setDuration(seconds: targetSeconds)
                        } else if timerModel.selectedTaskIndex == 0 {
                            timerModel.setDuration(seconds: targetSeconds)
                            if !timerModel.tasks.isEmpty {
                                timerModel.tasks[0].duration = targetSeconds
                            }
                        } else {
                            if timerModel.selectedTaskIndex < timerModel.tasks.count {
                                timerModel.tasks[timerModel.selectedTaskIndex].duration = targetSeconds
                                timerModel.objectWillChange.send()
                            }
                        }

                        // Provide subtle haptic feedback on integer minutes
                        if abs(rawMinutes - round(rawMinutes)) < 0.05 {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                        }
                    }
                    .onEnded { _ in
                        guard timerModel.state != .running else {
                            isDragging = false
                            dragPositionX = nil
                            return
                        }
                        isDragging = false
                        dragPositionX = nil

                        // Adaptive scale transition on mouse release / leave
                        let currentMinutes: Double = {
                            if !timerModel.isTaskMode {
                                return timerModel.duration / 60.0
                            } else if timerModel.selectedTaskIndex < timerModel.tasks.count {
                                return timerModel.tasks[timerModel.selectedTaskIndex].duration / 60.0
                            } else {
                                return timerModel.duration / 60.0
                            }
                        }()
                        let newMax = appropriateMax(for: currentMinutes)
                        if newMax != maxMinutesScale {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                maxMinutesScale = newMax
                            }
                        }
                    }
            )
            .allowsHitTesting(timerModel.state != .running)
        }
        .frame(height: 28)
        .onChange(of: timerModel.state) { newState in
            if newState == .running {
                isDragging = false
                dragPositionX = nil
                let targetMax = appropriateMax(for: max(timerModel.duration, clock.remainingTime) / 60.0)
                if targetMax != maxMinutesScale {
                    maxMinutesScale = targetMax
                }
            }
        }
        .onChange(of: timerModel.duration) { newDuration in
            if !isDragging {
                let targetMax = appropriateMax(for: newDuration / 60.0)
                if targetMax != maxMinutesScale {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        maxMinutesScale = targetMax
                    }
                }
            }
        }
        .onAppear {
            let initialMinutes = max(timerModel.duration, clock.remainingTime) / 60.0
            maxMinutesScale = appropriateMax(for: initialMinutes)
        }
    }
}
