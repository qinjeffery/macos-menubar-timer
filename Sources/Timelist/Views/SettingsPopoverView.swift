import SwiftUI
import AppKit

public enum SettingsTab: Int, CaseIterable, Identifiable {
    case tasks = 0
    case hud = 1
    case menuBar = 2
    case general = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .tasks: return "Tasks"
        case .hud: return "HUD"
        case .menuBar: return "Menu Bar"
        case .general: return "General"
        }
    }

    public var icon: String {
        switch self {
        case .tasks: return "checklist"
        case .hud: return "macwindow.on.rectangle"
        case .menuBar: return "menubar.rectangle"
        case .general: return "gearshape"
        }
    }
}

public struct SettingsPopoverView: View {
    @ObservedObject var timerModel: TimerModel
    var defaultTab: Int = 0
    var onClose: () -> Void

    @State private var selectedTab: SettingsTab = .tasks
    @State private var editingPresets: [String] = []
    @State private var newPresetInput: String = ""
    @State private var customTaskDurationInput: String = ""
    @State private var showCustomSizeSliders: Bool = false
    @State private var isHoveringFineTune: Bool = false
    @State private var isTestingSound: Bool = false
    @State private var showResetConfirmation: Bool = false

    private let availableSounds: [(id: String, name: String)] = [
        ("Glass", "Glass"),
        ("Ping", "Ping"),
        ("Pop", "Pop"),
        ("Purr", "Purr"),
        ("Tink", "Tink"),
        ("Submarine", "Submarine"),
        ("Hero", "Hero"),
        ("Blow", "Blow"),
        ("Bottle", "Bottle")
    ]

    public init(
        timerModel: TimerModel,
        defaultTab: Int = 0,
        onClose: @escaping () -> Void
    ) {
        self.timerModel = timerModel
        self.defaultTab = defaultTab
        self.onClose = onClose
        let initial = SettingsTab(rawValue: defaultTab) ?? .tasks
        self._selectedTab = State(initialValue: initial)
    }

    public init(
        timerModel: TimerModel,
        tab: SettingsTab,
        onClose: @escaping () -> Void
    ) {
        self.timerModel = timerModel
        self.defaultTab = tab.rawValue
        self.onClose = onClose
        self._selectedTab = State(initialValue: tab)
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerView

            tabBarView

            Divider()
                .opacity(0.35)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    switch selectedTab {
                    case .tasks:
                        tasksSection
                    case .hud:
                        hudSection
                    case .menuBar:
                        menuBarSection
                    case .general:
                        generalSection
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .frame(maxHeight: 370)

            Divider()
                .opacity(0.35)

            footerView
        }
        .frame(
            width: 360,
            height: 480
        )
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
        .onAppear {
            if let target = SettingsTab(rawValue: defaultTab) {
                selectedTab = target
            }
            syncPresets()
            customTaskDurationInput = "\(Int(round(timerModel.defaultTaskDuration / 60)))"
        }
        .alert(isPresented: $showResetConfirmation) {
            Alert(
                title: Text("Reset Settings to Defaults?"),
                message: Text("This will restore all timer, HUD, sound, and display options to their initial values."),
                primaryButton: .destructive(Text("Reset")) {
                    withAnimation {
                        timerModel.resetAllSettingsToDefaults()
                        syncPresets()
                        customTaskDurationInput = "\(Int(round(timerModel.defaultTaskDuration / 60)))"
                    }
                },
                secondaryButton: .cancel()
            )
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack(spacing: 8) {
            AppLogoView(size: 17)

            Text("Settings")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary.opacity(0.75))
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()
            .help("Close Settings")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Custom Animated Tab Bar
    private var tabBarView: some View {
        HStack(spacing: 3) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selectedTab = tab
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundColor(isSelected ? .primary : .secondary.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Color.primary.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disableDefaultFocusRing()
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    // MARK: - Footer
    private var footerView: some View {
        HStack {
            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "power")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Quit")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .disableDefaultFocusRing()

            Spacer()

            Text("v1.0")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.secondary.opacity(0.5))

            Spacer()

            Button("Done") {
                onClose()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disableDefaultFocusRing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func syncPresets() {
        editingPresets = timerModel.presets.map { "\($0)" }
        if editingPresets.count < 2 {
            editingPresets = ["5", "25"]
            timerModel.presets = [5, 25]
        }
    }

    private func applyCustomTaskDuration() {
        if let mins = TimerModel.parseDurationInputToMinutes(customTaskDurationInput), mins > 0 {
            let clampedMinutes = min(mins, Double(TimerModel.maximumTaskDurationMinutes))
            withAnimation(.easeInOut(duration: 0.15)) {
                timerModel.defaultTaskDuration = clampedMinutes * 60
                customTaskDurationInput = clampedMinutes == floor(clampedMinutes) ? "\(Int(clampedMinutes))" : String(format: "%.1f", clampedMinutes)
            }
        }
    }

    // MARK: - TAB 1: Tasks & Workflow
    @ViewBuilder
    private var tasksSection: some View {
        VStack(spacing: 12) {
            // Task Automation & Flow
            SettingsGroup(title: "Task Automation", icon: "arrow.triangle.branch") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        HStack(spacing: 4) {
                            Text("Auto-Flow Next Task")
                                .font(.system(size: 11.5))
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { timerModel.autoFlowEnabled },
                            set: { enabled in

                                timerModel.autoFlowEnabled = enabled

                            }
                        ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    Text("Automatically starts the next task in your queue when the current timer completes.")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Default Task Duration
            SettingsGroup(title: "Default Task Duration", icon: "clock.arrow.circlepath") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("New Task Length")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Text(TimerModel.formatMinutesToHoursMinutes(Int(round(timerModel.defaultTaskDuration / 60))))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundColor(.secondary)
                    }

                    // Duration Chips
                    HStack(alignment: .center, spacing: 5) {
                        ForEach([15, 25, 45, 60], id: \.self) { mins in
                            let isCurrent = Int(round(timerModel.defaultTaskDuration / 60)) == mins
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    timerModel.defaultTaskDuration = Double(mins * 60)
                                    customTaskDurationInput = "\(mins)"
                                }
                            }) {
                                Text("\(mins)m")
                                    .font(.system(size: 10.5, weight: isCurrent ? .semibold : .medium))
                                    .foregroundColor(isCurrent ? .white : .primary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule().fill(isCurrent ? Color.runningDot : Color.primary.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                            .disableDefaultFocusRing()
                        }

                        Spacer(minLength: 4)

                        // Custom minutes input
                        ZStack {
                            HStack(alignment: .center, spacing: 4) {
                                TextField("min", text: $customTaskDurationInput)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 38, height: 22)
                                    .font(.system(size: 10).monospacedDigit())
                                    .multilineTextAlignment(.center)
                                    .onSubmit {
                                        applyCustomTaskDuration()
                                    }

                                Button(action: {
                                    applyCustomTaskDuration()
                                }) {
                                    Text("Set")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: true)
                                        .padding(.horizontal, 9)
                                        .frame(height: 22)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(Color.primary.opacity(0.08))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .stroke(Color.primary.opacity(0.14), lineWidth: 0.5)
                                        )
                                }
                                .buttonStyle(.plain)
                                .disableDefaultFocusRing()
                                .fixedSize()
                            }

                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    // MARK: - TAB 2: Menu Bar
    @ViewBuilder
    private var menuBarSection: some View {
        VStack(spacing: 12) {
            SettingsGroup(title: "Display in Menu Bar", icon: "menubar.arrow.up.rectangle") {
                HStack {
                    HStack(spacing: 4) {
                        Text("Show Task in Menu Bar")
                            .font(.system(size: 11.5))
                    }
                    Spacer()
                    ZStack {
                        Toggle("", isOn: Binding(
                            get: { timerModel.showTaskInMenuBar },
                            set: { enabled in

                                timerModel.showTaskInMenuBar = enabled

                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)

                    }
                    .fixedSize()
                }

                if timerModel.showTaskInMenuBar {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Task Character Limit")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Spacer()
                            Text("\(timerModel.menuBarTaskCharacterLimit)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundColor(.secondary)
                        }

                        ZStack {
                            Slider(
                                value: Binding(
                                    get: { Double(timerModel.menuBarTaskCharacterLimit) },
                                    set: {

                                        timerModel.menuBarTaskCharacterLimit = Int($0.rounded())

                                    }
                                ),
                                in: 5...60,
                                step: 1
                            )

                        }
                    }
                    .padding(.leading, 2)
                }

                Divider().opacity(0.2)

                HStack {
                    Text("Hide \"left\" in menu bar")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: Binding<Bool>(
                        get: { !timerModel.showLeftInMenuBar },
                        set: { timerModel.showLeftInMenuBar = !$0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                HStack {
                    Text("Show Menu Bar Icon")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: $timerModel.showMenuBarIcon)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            SettingsGroup(title: "Format & Appearance", icon: "paintpalette") {
                HStack {
                    HStack(spacing: 4) {
                        Text("Menu Bar Time Format")
                            .font(.system(size: 11.5))
                    }
                    Spacer()
                    Picker("", selection: Binding<TimerFormat>(
                        get: { timerModel.menuBarTimerFormat },
                        set: { fmt in

                            timerModel.menuBarTimerFormat = fmt

                        }
                    )) {
                        Text("HH:MM:SS").tag(TimerFormat.digital)
                        Text("Hh Mm Ss").tag(TimerFormat.units)
                    }
                    .labelsHidden()
                }

                Divider().opacity(0.2)

                HStack {
                    Text("Icon Theme")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $timerModel.cardAppearance) {
                        ForEach(AppAppearance.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    // MARK: - TAB 3: Floating HUD
    @ViewBuilder
    private var hudSection: some View {
        VStack(spacing: 12) {
            SettingsGroup(title: "Visibility & Content", icon: "eye") {
                HStack {
                    Text("Enable Floating HUD")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: $timerModel.showFloatingHUD)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                HStack {
                    HStack(spacing: 4) {
                        Text("Show Task in HUD")
                            .font(.system(size: 11.5))
                    }
                    Spacer()
                    ZStack {
                        Toggle("", isOn: Binding(
                            get: { timerModel.showTaskInHUD },
                            set: { enabled in

                                timerModel.showTaskInHUD = enabled

                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(!timerModel.showFloatingHUD)

                    }
                    .fixedSize()
                }

                if timerModel.showFloatingHUD && timerModel.showTaskInHUD {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("HUD Task Character Limit")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Spacer()
                            Text("\(timerModel.hudTaskCharacterLimit)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundColor(.secondary)
                        }

                        ZStack {
                            Slider(
                                value: Binding(
                                    get: { Double(timerModel.hudTaskCharacterLimit) },
                                    set: {

                                        timerModel.hudTaskCharacterLimit = Int($0.rounded())

                                    }
                                ),
                                in: 15...150,
                                step: 1
                            )

                        }
                    }
                    .padding(.leading, 2)
                }

                HStack {
                    Text("Show Task Completion Badge")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: $timerModel.showTaskCompletionBadgeInHUD)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(!timerModel.showFloatingHUD)
                }

                Divider().opacity(0.2)

                HStack {
                    Text("Hide \"left\" in HUD")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: Binding<Bool>(
                        get: { !timerModel.showLeftInHUD },
                        set: { timerModel.showLeftInHUD = !$0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!timerModel.showFloatingHUD)
                }

                HStack {
                    HStack(spacing: 4) {
                        Text("HUD Time Format")
                            .font(.system(size: 11.5))
                    }
                    Spacer()
                    Picker("", selection: Binding<TimerFormat>(
                        get: { timerModel.hudTimerFormat },
                        set: { fmt in

                            timerModel.hudTimerFormat = fmt

                        }
                    )) {
                        Text("HH:MM:SS").tag(TimerFormat.digital)
                        Text("Hh Mm Ss").tag(TimerFormat.units)
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)
            }

            SettingsGroup(title: "Placement & Appearance", icon: "slider.horizontal.3") {
                HStack {
                    Text("HUD Position")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $timerModel.hudPosition) {
                        if timerModel.hudPosition == .free {
                            Text("Custom").tag(HUDPosition.free)
                        }
                        ForEach(HUDPosition.allCases.filter { $0 != .free }) { pos in
                            Text(pos.displayName).tag(pos)
                        }
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)

                HStack {
                    Text("HUD Theme")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $timerModel.hudAppearance) {
                        ForEach(AppAppearance.allCases) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)

                HStack {
                    Text("Background")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $timerModel.hudBackgroundStyle) {
                        Text("Solid").tag(HUDBackgroundStyle.solid)
                        Text("Translucent").tag(HUDBackgroundStyle.clear)
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)

                HStack {
                    Text("Font Design")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: $timerModel.hudFontDesign) {
                        ForEach(HUDFontDesign.allCases) { font in
                            Text(font.displayName).tag(font)
                        }
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)

                HStack {
                    Text("Size Preset")
                        .font(.system(size: 11.5))
                    Spacer()
                    Picker("", selection: Binding<Double>(
                        get: { timerModel.hudScale },
                        set: { scale in
                            timerModel.hudScale = scale
                            if abs(scale - 0.60) < 0.01 { timerModel.hudFontSize = 10.5 }
                            else if abs(scale - 0.85) < 0.01 { timerModel.hudFontSize = 13.5 }
                            else if abs(scale - 1.0) < 0.01 { timerModel.hudFontSize = 15.0 }
                            else if abs(scale - 1.2) < 0.01 { timerModel.hudFontSize = 17.0 }
                            else if abs(scale - 1.5) < 0.01 { timerModel.hudFontSize = 21.0 }
                            else if abs(scale - 1.9) < 0.01 { timerModel.hudFontSize = 26.0 }
                            else if abs(scale - 2.4) < 0.01 { timerModel.hudFontSize = 33.0 }
                            else { timerModel.hudFontSize = max(8.0, min(36.0, 17.0 * (scale / 1.2))) }
                        }
                    )) {
                        Text("Mini").tag(0.60)
                        Text("Small").tag(0.85)
                        Text("Medium").tag(1.0)
                        Text("Default").tag(1.2)
                        Text("Large").tag(1.5)
                        Text("Extra Large").tag(1.9)
                        Text("Jumbo").tag(2.4)
                    }
                    .labelsHidden()
                }
                .disabled(!timerModel.showFloatingHUD)

                // Fine-tune Sliders Accordion
                VStack(alignment: .leading, spacing: 4) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showCustomSizeSliders.toggle()
                        }
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: showCustomSizeSliders ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .frame(width: 10)
                            Text("Fine-tune size & font")
                                .font(.system(size: 11, weight: .medium))
                            Spacer()
                        }
                        .foregroundColor(isHoveringFineTune ? .primary : .secondary)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                    .onHover { isHoveringFineTune = $0 }

                    if showCustomSizeSliders {
                        VStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text("Scale")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Text("\(Int(round(timerModel.hudScale * 100)))%")
                                        .font(.caption2.monospacedDigit())
                                }
                                Slider(value: $timerModel.hudScale, in: 0.40...2.60, step: 0.05)

                            }

                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text("Font Size")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Text(String(format: "%.1f pt", timerModel.hudFontSize))
                                        .font(.caption2.monospacedDigit())
                                }
                                Slider(value: $timerModel.hudFontSize, in: 8.0...36.0, step: 0.5)

                            }
                        }
                        .padding(.leading, 8)
                        .padding(.top, 2)
                    }
                }
                .disabled(!timerModel.showFloatingHUD)

                if timerModel.showFloatingHUD {
                    Divider().opacity(0.2)

                    Button(action: {
                        timerModel.showFloatingHUD = false
                        onClose()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "eye.slash")
                                .font(.system(size: 10))
                            Text("Hide Floating HUD")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .disableDefaultFocusRing()
                }
            }
        }
    }

    // MARK: - TAB 4: General & Alerts
    @ViewBuilder
    private var generalSection: some View {
        VStack(spacing: 12) {
            // Launch & Sound Alerts
            SettingsGroup(title: "Launch & Sound", icon: "speaker.wave.2") {
                HStack {
                    Text("Open at Login")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { timerModel.launchAtLogin },
                        set: { timerModel.launchAtLogin = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider().opacity(0.2)

                HStack {
                    Text("Chime on Finish")
                        .font(.system(size: 11.5))
                    Spacer()
                    Toggle("", isOn: $timerModel.soundEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                if timerModel.soundEnabled {
                    HStack {
                        Text("Alert Sound")
                            .font(.system(size: 11.5))

                        Spacer()

                        Picker("", selection: Binding<String>(
                            get: { timerModel.completionSound },
                            set: { val in
                                timerModel.completionSound = val
                                timerModel.testSound(val)
                            }
                        )) {
                            ForEach(availableSounds, id: \.id) { s in
                                Text(s.name).tag(s.id)
                            }
                        }
                        .labelsHidden()

                        // Audition sound button
                        Button(action: {
                            timerModel.testSound(timerModel.completionSound)
                        }) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color.runningDot)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(Color.runningDot.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .disableDefaultFocusRing()
                        .help("Test Chime Sound")
                    }
                    .padding(.leading, 2)
                }

            }

            // Quick Presets Manager
            SettingsGroup(title: "Quick Presets", icon: "square.grid.2x2") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        HStack(spacing: 4) {
                            Text("Preset Durations")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        Spacer()
                        Text("\(editingPresets.count)/10")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }

                    // Compact, editable presets in the same order as the timer shortcuts.
                    let displayCount = editingPresets.count
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(0..<displayCount, id: \.self) { idx in
                            HStack(spacing: 5) {
                                TextField("min", text: Binding(
                                    get: { idx < editingPresets.count ? editingPresets[idx] : "" },
                                    set: { val in
                                        if idx < editingPresets.count {
                                            if let mins = Int(val), mins > 0 {
                                                let clamped = min(mins, TimerModel.maximumTaskDurationMinutes)
                                                editingPresets[idx] = "\(clamped)"
                                                timerModel.updatePreset(index: idx, minutes: clamped)
                                            } else {
                                                editingPresets[idx] = val
                                            }
                                        }
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 48)
                                .multilineTextAlignment(.center)
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .accessibilityLabel("Preset \(idx + 1) duration in minutes")

                                Text("min")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)

                                Spacer()

                                if editingPresets.count > 2 {
                                    Button(action: {
                                        if idx < editingPresets.count {
                                            editingPresets.remove(at: idx)
                                            timerModel.removePreset(at: idx)
                                        }
                                    }) {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundColor(.secondary.opacity(0.7))
                                            .frame(width: 22, height: 24)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disableDefaultFocusRing()
                                    .help("Remove preset \(idx + 1)")
                                    .accessibilityLabel("Remove preset \(idx + 1)")
                                }
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.045))
                            )
                        }
                    }

                    // Add Preset Action
                    HStack {
                        Button(action: {
                            if editingPresets.count < 10 {
                                let defaultNext = 15
                                editingPresets.append("\(defaultNext)")
                                timerModel.addPreset(minutes: defaultNext)
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 11))
                                Text("Add Preset")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundColor(Color.runningDot)
                        }
                        .buttonStyle(.plain)
                        .disableDefaultFocusRing()
                        .disabled(editingPresets.count >= 10)

                        Spacer()
                    }
                    .padding(.top, 2)
                }
            }

            // Maintenance & Reset
            SettingsGroup(title: "Preferences", icon: "arrow.counterclockwise") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset to Defaults")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("Revert all options to standard factory settings.")
                            .font(.system(size: 9.5))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Button(action: {
                        showResetConfirmation = true
                    }) {
                        Text("Reset...")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disableDefaultFocusRing()
                }
            }
        }
    }
}

// MARK: - Reusable Settings Group Container
private struct SettingsGroup<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
                Text(title.uppercased())
                    .font(.system(size: 8.5, weight: .bold))
            }
            .foregroundColor(.secondary.opacity(0.8))
            .padding(.leading, 3)

            VStack(spacing: 8) {
                content
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
        }
    }
}
