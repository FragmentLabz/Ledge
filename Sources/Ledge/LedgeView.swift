import SwiftUI

struct LedgeView: View {
    /// Size of the real notch, so the closed island matches it exactly.
    let notch: CGSize
    let model: LedgeModel

    private var settings: AppSettings { model.settings }
    private var expanded: Bool { model.expanded }
    private var music: MusicController { model.music }

    /// Open island: the music player if a track is loaded, unless you tapped over to home.
    private var showsMusicPage: Bool { model.showsMusic && !model.showHome }

    /// How wide each "wing" either side of the notch is for each activity.
    private func wingWidth(_ kind: ActivityKind) -> CGFloat {
        switch kind {
        case .idle: return 0
        case .music: return 42
        case .timer, .timerDone: return 64
        case .volume, .brightness: return 70
        case .charging: return 58
        case .headphones: return 64
        case .lowBattery: return 58
        case .claude: return 76
        case .claudeDone: return 64
        }
    }

    /// Size of the open island before "Larger text" scaling.
    private var baseExpandedSize: CGSize {
        if showsMusicPage {
            // A bit wider with lyrics, so lines fit.
            let wide = model.showLyricsPage && settings.showLyrics
            return CGSize(width: wide ? 540 : 460, height: 180)
        }
        var height: CGFloat = 128
        if settings.showTimer { height += 38 }
        if model.showsCalendar && model.calendar.nextTitle != nil { height += 26 }
        if settings.showClaudeCode && model.claude.isActive { height += 26 }
        if model.music.deniedPlayer != nil { height += 26 }
        return CGSize(width: 460, height: height)
    }

    private var size: CGSize {
        if expanded {
            let s = settings.textScale
            return CGSize(width: baseExpandedSize.width * s, height: baseExpandedSize.height * s)
        }
        let wing = wingWidth(model.activityKind)
        if wing > 0 {
            return CGSize(width: notch.width + wing * 2, height: notch.height)
        }
        return notch
    }

    /// The little curved "ears" where the island meets the top of the screen.
    /// None when idle, so it matches the real notch exactly.
    private var earRadius: CGFloat {
        if expanded { return 14 }
        return model.activityKind == .idle ? 0 : 8
    }

    private var contentTransition: AnyTransition {
        if settings.effectiveReduceMotion { return .opacity }
        return .opacity.combined(with: .scale(scale: 0.85, anchor: .top))
    }

    var body: some View {
        ZStack(alignment: .top) {
            if expanded {
                Group {
                    if showsMusicPage {
                        ExpandedMusic(model: model, notchHeight: notch.height)
                    } else {
                        ExpandedHome(model: model, notchHeight: notch.height)
                    }
                }
                // Lay out at normal size, then scale up for "Larger text".
                .frame(width: baseExpandedSize.width, height: baseExpandedSize.height, alignment: .top)
                .scaleEffect(settings.textScale, anchor: .top)
                .transition(contentTransition)
            } else {
                collapsedContent
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(alignment: .top) {
            // Square top edge flush with the screen, ears at the top, rounded bottom corners.
            // Negative padding lets the ears poke out past the island's sides.
            LedgeShape(bottomRadius: expanded ? 32 : 10, earRadius: earRadius)
                .fill(.black)
                .padding(.horizontal, -earRadius)
                .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 14, y: 6)
                // Green glow when you plug in the charger.
                .shadow(color: model.activityKind == .charging && !expanded ? Color.green.opacity(0.8) : .clear, radius: 12)
        }
        .contentShape(Rectangle())
        // Animate size changes that aren't caused by hovering (a song starting, volume keys...).
        .animation(settings.animation, value: model.activityKind)
        .animation(settings.animation, value: showsMusicPage)
        .animation(settings.animation, value: settings.textScale)
        .animation(settings.animation, value: model.showLyricsPage)
        .onHover { hovering in
            model.hoverChanged(hovering)
        }
        // Click the closed island to open it (always works, and is the only way in "click" mode).
        .onTapGesture {
            if !model.expanded { model.toggle() }
        }
        .contextMenu {
            Button("Settings…") { model.onOpenSettings?() }
            if model.canLaunchAtLogin {
                Toggle("Open at Login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
            }
            Divider()
            Button("Quit Ledge") { NSApp.terminate(nil) }
        }
        // VoiceOver: treat the island as one container called "Ledge" that can be opened.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ledge")
        .accessibilityAction(named: Text(expanded ? "Close" : "Open")) { model.toggle() }
        // Pin the island to the top-centre of the transparent panel.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Closed island

    @ViewBuilder
    private var collapsedContent: some View {
        let kind = model.activityKind
        let wing = wingWidth(kind)

        switch kind {
        case .idle:
            EmptyView()

        case .music:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                ArtworkView(image: music.artwork, size: max(notch.height - 14, 14), corner: 5)
            } right: {
                Equaliser(
                    playing: music.isPlaying,
                    visualiser: model.visualiser,
                    tint: model.tintStyle,
                    live: settings.showVisualiser,
                    still: settings.effectiveReduceMotion
                )
            }
            .accessibilityLabel("Now playing: \(music.title) by \(music.artist)")

        case .timer:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)
            } right: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(formatCountdown(model.timer.remaining(at: context.date)))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                }
            }
            .accessibilityLabel(model.timer.isPaused ? "Timer paused" : "Timer running")

        case .timerDone:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)
            } right: {
                Text("Done")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
            }
            .accessibilityLabel("Timer finished")

        case .volume, .brightness:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: hudSymbol(kind))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22)
            } right: {
                LevelBar(level: model.hudMuted ? 0 : model.hudLevel, colour: .white)
            }
            .accessibilityLabel(hudDescription(kind))

        case .charging:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
            } right: {
                Text("\(model.chargingLevel)%")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.green)
            }
            .accessibilityLabel("Charging, \(model.chargingLevel) percent")

        case .lowBattery:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: "battery.25percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.red)
            } right: {
                Text("\(model.lowBatteryLevel)%")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.red)
            }
            .accessibilityLabel("Low battery, \(model.lowBatteryLevel) percent")

        case .claude:
            claudeWings

        case .claudeDone:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green)
            } right: {
                Text(formatCountdown(model.claudeDoneTime))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.green)
            }
            .accessibilityLabel("Claude Code finished")

        case .headphones:
            if let battery = model.transientHeadphones ?? model.headphones.connected {
                Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                    Image(systemName: battery.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                } right: {
                    Text(battery.main.map { "\($0)%" } ?? "")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(batteryColour(battery.main))
                }
                .accessibilityLabel("\(battery.name) connected, \(battery.main ?? 0) percent battery")
            }
        }
    }

    @ViewBuilder
    private var claudeWings: some View {
        switch model.claude.state {
        case .needsYou:
            Wings(notchWidth: notch.width, wingWidth: 76, height: notch.height) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.yellow)
            } right: {
                Text("Needs you")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.yellow)
            }
            .accessibilityLabel("Claude Code needs your input")
        case .working(_, _, let since):
            Wings(notchWidth: notch.width, wingWidth: 76, height: notch.height) {
                // Dims and brightens once a second, in step with the clock beside it.
                // (A smooth pulse redraws the whole island every frame: ~7% CPU for as long as
                // Claude works. This costs about nothing.)
                let still = settings.effectiveReduceMotion
                TimelineView(.periodic(from: since, by: 1)) { context in
                    let tick = Int(context.date.timeIntervalSince(since))
                    Image(systemName: "sparkle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.claude)
                        .opacity(still || tick.isMultiple(of: 2) ? 1 : 0.5)
                }
            } right: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(formatCountdown(context.date.timeIntervalSince(since)))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.claude)
                }
            }
            .accessibilityLabel("Claude Code is working")
        case .idle:
            EmptyView()
        }
    }

    private func batteryColour(_ level: Int?) -> Color {
        guard let level else { return .white }
        return level <= 20 ? .red : .green
    }

    private func hudSymbol(_ kind: ActivityKind) -> String {
        if kind == .brightness { return "sun.max.fill" }
        if model.hudMuted || model.hudLevel == 0 { return "speaker.slash.fill" }
        if model.hudLevel < 0.34 { return "speaker.wave.1.fill" }
        if model.hudLevel < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func hudDescription(_ kind: ActivityKind) -> String {
        let percent = Int((model.hudLevel * 100).rounded())
        if kind == .brightness { return "Brightness \(percent) percent" }
        if model.hudMuted { return "Volume muted" }
        return "Volume \(percent) percent"
    }
}

extension MusicController {
    /// The album art's colour as a SwiftUI colour, or white if there's no art yet.
    var accentColour: Color {
        accent.map { Color(nsColor: $0) } ?? .white
    }
}

extension LedgeModel {
    /// Colour for the equaliser and progress bar, following Settings → Equaliser colour.
    var barColour: Color {
        settings.barColour == .white ? .white : music.accentColour
    }

    /// What to paint the bars, progress bar and lyrics with (Settings → Bars, progress and lyrics).
    var tintStyle: TintStyle {
        switch settings.barColour {
        case .white:
            return .solid(.white)
        case .album:
            return .solid(music.accentColour)
        case .artwork:
            if let artwork = music.tintArtwork { return .artwork(artwork) }
            return .solid(music.accentColour)
        case .gradient:
            let colours = music.palette.map { Color(nsColor: $0) }
            return colours.count >= 2 ? .gradient(colours) : .solid(music.accentColour)
        }
    }
}

// MARK: - The island's outline

/// Like a rounded rectangle, but with concave "ears" at the top corners so the
/// island flows out of the screen edge, the way the iPhone's Dynamic Island does
/// out of the display. `rect` includes the ears.
struct LedgeShape: Shape {
    var bottomRadius: CGFloat
    var earRadius: CGFloat

    /// Lets SwiftUI smoothly animate both radii when the island opens/closes.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, earRadius) }
        set {
            bottomRadius = newValue.first
            earRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let ear = max(0, min(earRadius, rect.width / 4, rect.height / 2))
        let left = rect.minX + ear
        let right = rect.maxX - ear
        let r = max(0, min(bottomRadius, (right - left) / 2, rect.height - ear))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // right ear: curve from the top edge down into the island's side
        path.addQuadCurve(to: CGPoint(x: right, y: rect.minY + ear), control: CGPoint(x: right, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: rect.maxY - r))
        // bottom-right corner
        path.addQuadCurve(to: CGPoint(x: right - r, y: rect.maxY), control: CGPoint(x: right, y: rect.maxY))
        path.addLine(to: CGPoint(x: left + r, y: rect.maxY))
        // bottom-left corner
        path.addQuadCurve(to: CGPoint(x: left, y: rect.maxY - r), control: CGPoint(x: left, y: rect.maxY))
        path.addLine(to: CGPoint(x: left, y: rect.minY + ear))
        // left ear
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: left, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Building blocks

/// Something on the left of the notch and something on the right, with the camera in between.
struct Wings<Left: View, Right: View>: View {
    let notchWidth: CGFloat
    let wingWidth: CGFloat
    let height: CGFloat
    let left: Left
    let right: Right

    init(
        notchWidth: CGFloat,
        wingWidth: CGFloat,
        height: CGFloat,
        @ViewBuilder left: () -> Left,
        @ViewBuilder right: () -> Right
    ) {
        self.notchWidth = notchWidth
        self.wingWidth = wingWidth
        self.height = height
        self.left = left()
        self.right = right()
    }

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: wingWidth)
            Spacer(minLength: notchWidth) // the camera sits here
            right.frame(width: wingWidth)
        }
        .frame(height: height)
        // VoiceOver reads the two sides as one thing.
        .accessibilityElement(children: .combine)
    }
}

/// A thin bar filled to `level` (0...1), for volume and brightness.
struct LevelBar: View {
    let level: Float
    let colour: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(colour)
                    .frame(width: geo.size.width * CGFloat(min(max(level, 0), 1)))
            }
        }
        .frame(width: 44, height: 5)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

/// Four little bars beside the notch.
/// - live: each bar is one slice of the real sound (bass on the left, treble on the right).
/// - not live (visualiser off, or no audio permission): they fake it with sine waves.
/// - still (Reduce Motion): they don't move at all.
struct Equaliser: View {
    let playing: Bool
    let visualiser: AudioVisualiser
    let tint: TintStyle
    let live: Bool
    let still: Bool

    private let maxHeight: CGFloat = 14
    private let minHeight: CGFloat = 3
    private let stillLevels: [CGFloat] = [0.45, 0.9, 0.6, 0.75]

    var body: some View {
        Group {
            if still {
                bars { i in playing ? stillLevels[i] : 0 }
            } else if live && visualiser.hasSignal {
                // No .animation here on purpose: animating between updates made SwiftUI
                // redraw at the screen's full 120 Hz. ~23 plain updates a second looks the same.
                bars { i in CGFloat(visualiser.levels[i]) }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !playing)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    bars { i in
                        let phase = t * (4.0 + Double(i) * 1.7) + Double(i) * 2.0
                        return playing ? CGFloat((sin(phase) + 1.0) / 2.0) : 0
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func bars(_ level: @escaping (Int) -> CGFloat) -> some View {
        // The bars are a stencil over one tall gradient: short bars only show the deep colour
        // at the bottom, loud (tall) bars reach the bright colour at the top, like a level meter.
        Tint(style: tint, vertical: true)
            .mask(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule()
                            .frame(width: 3, height: minHeight + level(i) * (maxHeight - minHeight))
                    }
                }
            }
            .frame(width: 18, height: maxHeight)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// What VoiceOver says, e.g. "Next track".
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label) // tooltip
    }
}

/// A small rounded button like "5m".
struct PillButton: View {
    let title: String
    /// What VoiceOver says, if it should differ from the title.
    var accessibilityText: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(AppSettings.shared.pillOpacity)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText ?? title)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true) // the song title says it all
    }
}

// MARK: - Open island: music page

struct ExpandedMusic: View {
    let model: LedgeModel
    let notchHeight: CGFloat

    private var music: MusicController { model.music }

    var body: some View {
        VStack(spacing: 12) {
            // This row sits either side of the camera.
            HeaderRow(model: model)
                .frame(height: notchHeight)

            if model.showOutputs {
                OutputPicker(model: model)
                    .frame(height: 64)
            } else {
            HStack(spacing: 14) {
                if model.showLyricsPage && model.settings.showLyrics {
                    LyricsView(model: model)
                } else {
                    ArtworkView(image: music.artwork, size: 64, corner: 12)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(music.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Text(music.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)

                    Spacer(minLength: 8)
                }

                HStack(spacing: 16) {
                    ControlButton(symbol: "backward.fill", size: 16, label: "Previous track") { music.previous() }
                    ControlButton(
                        symbol: music.isPlaying ? "pause.fill" : "play.fill",
                        size: 22,
                        label: music.isPlaying ? "Pause" : "Play"
                    ) { music.playPause() }
                    ControlButton(symbol: "forward.fill", size: 16, label: "Next track") { music.next() }
                }
            }
            .frame(height: 64)
            }

            ProgressRow(music: music, tint: model.tintStyle)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }
}

/// The row beside the camera on the music page: time (or timer) on the left,
/// a button to the home page and the battery on the right.
struct HeaderRow: View {
    let model: LedgeModel

    var body: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if model.settings.showTimer && model.timer.isActive {
                    HStack(spacing: 4) {
                        Image(systemName: "timer")
                        Text(formatCountdown(model.timer.remaining(at: context.date)))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.orange)
                } else {
                    Text(context.date, format: .dateTime.hour().minute())
                        .monospacedDigit()
                }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))

            Spacer()

            OutputButton(model: model)

            if model.settings.showLyrics {
                Button {
                    withAnimation(model.settings.animation) { model.showLyricsPage.toggle() }
                } label: {
                    Image(systemName: model.showLyricsPage ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 12))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.showLyricsPage ? "Hide lyrics" : "Show lyrics")
                .help(model.showLyricsPage ? "Hide lyrics" : "Lyrics")
            }

            Button {
                withAnimation(model.settings.animation) { model.showHome = true }
            } label: {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show clock, calendar and timer")
            .help("Clock, calendar and timer")

            if model.battery.hasBattery {
                HStack(spacing: 4) {
                    Text("\(model.battery.level)%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Image(systemName: model.battery.isCharging ? "battery.100percent.bolt" : "battery.75percent")
                        .font(.system(size: 14))
                        .foregroundStyle(model.battery.isCharging ? Color.green : Color.white)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery \(model.battery.level) percent\(model.battery.isCharging ? ", charging" : "")")
            }
        }
        .foregroundStyle(.white.opacity(model.settings.effectiveHighContrast ? 1 : 0.8))
        .padding(.horizontal, 6)
    }
}

struct ProgressRow: View {
    let music: MusicController
    let tint: TintStyle

    var body: some View {
        // Redraw twice a second so the bar creeps along smoothly.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let playing = music.currentPosition(at: context.date)
            let dragging = music.scrubFraction != nil
            // While you drag, show where you're dragging to instead of where the song is.
            let current = music.scrubFraction.map { $0 * music.duration } ?? playing
            let fraction = music.duration > 0 ? min(max(current / music.duration, 0), 1) : 0

            HStack(spacing: 10) {
                Text(formatCountdown(current))
                    .frame(width: 36, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        // The gradient (or cover) runs along the whole bar and is revealed as the song plays.
                        Tint(style: tint)
                            .mask(alignment: .leading) {
                                Capsule().frame(width: geo.size.width * CGFloat(fraction))
                            }
                    }
                    // The bar grows a little while you drag it.
                    .frame(height: dragging ? 8 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                music.scrubFraction = Double(min(max(value.location.x / geo.size.width, 0), 1))
                            }
                            .onEnded { value in
                                let target = Double(min(max(value.location.x / geo.size.width, 0), 1))
                                music.seek(to: target * music.duration)
                                music.scrubFraction = nil
                            }
                    )
                    .animation(.easeOut(duration: 0.15), value: dragging)
                }
                .frame(height: 16) // a bigger area to grab than the thin bar itself
                Text(formatCountdown(music.duration))
                    .frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(formatCountdown(current)) of \(formatCountdown(music.duration))")
            // VoiceOver: swipe up/down to skip 10 seconds.
            .accessibilityAdjustableAction { direction in
                if direction == .increment {
                    music.seek(to: playing + 10)
                } else if direction == .decrement {
                    music.seek(to: playing - 10)
                }
            }
        }
    }
}

// MARK: - Open island: home page (clock, calendar, timer)

struct ExpandedHome: View {
    let model: LedgeModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Beside the camera: a way back to the music player, if there is one.
            HStack {
                if model.showsMusic {
                    Button {
                        withAnimation(model.settings.animation) { model.showHome = false }
                    } label: {
                        Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.barColour)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show music player")
                    .help("Music player")
                }
                Spacer()
                OutputButton(model: model)
            }
            .frame(height: notchHeight)

            if model.showOutputs {
                OutputPicker(model: model)
                    .frame(height: 61)
            } else {
            HStack(alignment: .center) {
                // TimelineView redraws its contents on a schedule - here, every second.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        HStack(spacing: 8) {
                            Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            if let temperature = model.weather.temperature {
                                HStack(spacing: 3) {
                                    Image(systemName: model.weather.symbol)
                                        .symbolRenderingMode(.multicolor)
                                    Text("\(temperature)°")
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(temperature) degrees in \(model.weather.place ?? "your city")")
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                    }
                    .accessibilityElement(children: .combine)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    if model.battery.hasBattery {
                        BatteryView(level: model.battery.level, charging: model.battery.isCharging)
                    }
                    if model.settings.showHeadphones, let headphones = model.headphones.connected, headphones.main != nil {
                        HeadphonesView(battery: headphones)
                    }
                }
            }
            }

            if model.settings.showClaudeCode && model.claude.isActive {
                ClaudeRow(claude: model.claude)
            }

            if let denied = model.music.deniedPlayer {
                PermissionRow(playerName: denied.rawValue)
            }

            if model.showsCalendar {
                EventLine(calendar: model.calendar)
            }

            if model.settings.showTimer {
                TimerRow(timer: model.timer)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
    }
}

/// "● Standup · in 25 min"
struct EventLine: View {
    let calendar: CalendarMonitor

    var body: some View {
        if let title = calendar.nextTitle, let start = calendar.nextStart {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                HStack(spacing: 6) {
                    Circle()
                        .fill(calendar.nextColour.map { Color(nsColor: $0) } ?? Color.blue)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .lineLimit(1)
                    Text("·")
                        .foregroundStyle(.white.opacity(0.4))
                    Text(Self.when(start: start, now: context.date))
                        .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: .medium))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Next event: \(title), \(Self.when(start: start, now: context.date))")
            }
        }
    }

    static func when(start: Date, now: Date) -> String {
        if start <= now { return "now" }
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "in \(hours)h" : "in \(hours)h \(rest)m"
    }
}

/// Preset buttons when the timer is off; countdown and controls when it's on.
struct TimerRow: View {
    let timer: CountdownTimer
    private let presets = [1, 5, 15, 25]

    var body: some View {
        if timer.isActive {
            HStack(spacing: 10) {
                Image(systemName: "timer")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    Text(formatCountdown(timer.remaining(at: context.date)))
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Timer: \(formatCountdown(timer.remaining(at: context.date))) left")
                }
                Spacer()
                PillButton(title: "+1 min", accessibilityText: "Add one minute") { timer.addMinute() }
                ControlButton(
                    symbol: timer.isRunning ? "pause.fill" : "play.fill",
                    size: 14,
                    label: timer.isRunning ? "Pause timer" : "Resume timer"
                ) {
                    if timer.isRunning {
                        timer.pause()
                    } else {
                        timer.resume()
                    }
                }
                ControlButton(symbol: "xmark", size: 13, label: "Cancel timer") { timer.cancel() }
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                    .accessibilityHidden(true)
                ForEach(presets, id: \.self) { minutes in
                    PillButton(
                        title: "\(minutes)m",
                        accessibilityText: "Start \(minutes) minute timer"
                    ) { timer.start(minutes: Double(minutes)) }
                }
                Spacer()
            }
        }
    }
}

struct BatteryView: View {
    let level: Int
    let charging: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("\(level)%")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Image(systemName: charging ? "battery.100percent.bolt" : symbolName)
                .font(.system(size: 24))
                .foregroundStyle(colour)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(level) percent\(charging ? ", charging" : "")")
    }

    private var colour: Color {
        if charging { return .green }
        return level <= 20 ? .red : .white
    }

    private var symbolName: String {
        switch level {
        case 76...: return "battery.100percent"
        case 51...75: return "battery.75percent"
        case 26...50: return "battery.50percent"
        case 11...25: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

// MARK: - Headphones

/// "🎧 L 80%  R 78%  Case 50%" or "🎧 29%"
struct HeadphonesView: View {
    let battery: HeadphoneBattery

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: battery.symbol)
                .font(.system(size: 13))
            if battery.hasEarbuds {
                if let left = battery.left { Text("L \(left)%") }
                if let right = battery.right { Text("R \(right)%") }
                if let caseLevel = battery.caseLevel {
                    Text("Case \(caseLevel)%")
                        .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                }
            } else if let level = battery.main {
                Text("\(level)%")
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
    }

    private var description: String {
        var parts = [battery.name]
        if let left = battery.left { parts.append("left \(left) percent") }
        if let right = battery.right { parts.append("right \(right) percent") }
        if let caseLevel = battery.caseLevel { parts.append("case \(caseLevel) percent") }
        if !battery.hasEarbuds, let level = battery.main { parts.append("\(level) percent") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Lyrics

/// Synced lyrics: the line being sung, with the one before and after faded.
struct LyricsView: View {
    let model: LedgeModel

    private var lyrics: LyricsService { model.lyrics }
    private var music: MusicController { model.music }

    var body: some View {
        Group {
            switch lyrics.state {
            case .idle, .loading:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Finding lyrics")
            case .notFound:
                Text("No lyrics found for this song")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
            case .plain:
                // Not synced: just let you scroll through them.
                ScrollView {
                    Text(lyrics.plainText)
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .synced:
                // 30 times a second while playing, so the fill moves smoothly; paused = no redraws.
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !music.isPlaying)) { context in
                    // A tiny head start so each line lights up as it's sung, not just after.
                    let position = music.currentPosition(at: context.date) + 0.3
                    let index = lyrics.lineIndex(at: position)
                    LyricsScroller(
                        lines: lyrics.lines,
                        current: index,
                        progress: lyrics.progress(of: index, at: position),
                        tint: model.tintStyle,
                        animate: !model.settings.effectiveReduceMotion
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line(index))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Look the lyrics up when this view appears, and again whenever the song changes.
        .task(id: "\(music.title)|\(music.artist)") {
            lyrics.load(title: music.title, artist: music.artist, duration: music.duration)
        }
    }

    private func line(_ index: Int?) -> String {
        guard let index, lyrics.lines.indices.contains(index) else { return " " }
        return lyrics.lines[index].text
    }
}

// MARK: - Sound output

extension Color {
    /// Claude's warm orange.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
}

/// The small speaker icon that opens the output picker.
struct OutputButton: View {
    let model: LedgeModel

    var body: some View {
        Button {
            model.toggleOutputs()
        } label: {
            Image(systemName: model.showOutputs ? "xmark.circle.fill" : model.currentOutputSymbol)
                .font(.system(size: 12))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.showOutputs ? "Close sound output" : "Choose sound output")
        .help("Sound output")
    }
}

/// A row of round buttons, one per speaker / headphones, like Control Centre.
struct OutputPicker: View {
    let model: LedgeModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(model.outputDevices) { device in
                    let selected = device.id == model.currentOutput
                    Button {
                        model.selectOutput(device)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: device.symbol)
                                .font(.system(size: 16, weight: .medium))
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(selected ? Color.white : Color.white.opacity(AppSettings.shared.pillOpacity)))
                                .foregroundStyle(selected ? Color.black : Color.white)
                            Text(device.shortName)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .frame(width: 72)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(device.name)
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, 4)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Claude Code

/// "✳ Claude Code · Ledge — Editing files · 1:23" on the home page.
struct ClaudeRow: View {
    let claude: ClaudeCodeMonitor

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 6) {
                switch claude.state {
                case .working(let project, let tool, let since):
                    Image(systemName: "sparkle").foregroundStyle(Color.claude)
                    Text(project).lineLimit(1)
                    Text("·").foregroundStyle(.white.opacity(0.4))
                    Text(ClaudeCodeMonitor.describe(tool: tool))
                        .foregroundStyle(.white.opacity(AppSettings.shared.secondaryOpacity))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(formatCountdown(context.date.timeIntervalSince(since)))
                        .monospacedDigit()
                        .foregroundStyle(Color.claude)
                case .needsYou(let project):
                    Image(systemName: "hand.raised.fill").foregroundStyle(.yellow)
                    Text(project).lineLimit(1)
                    Text("·").foregroundStyle(.white.opacity(0.4))
                    Text("Claude needs your input").foregroundStyle(.yellow)
                    Spacer(minLength: 0)
                case .idle:
                    EmptyView()
                }
            }
            .font(.system(size: 12, weight: .medium))
            .accessibilityElement(children: .combine)
        }
    }
}

/// Shown when you've said no to Ledge controlling Spotify/Music, with a shortcut to fix it.
struct PermissionRow: View {
    let playerName: String

    var body: some View {
        Button {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text("Allow Ledge to control \(playerName) in System Settings")
                    .lineLimit(1)
                Image(systemName: "arrow.up.right")
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.yellow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ledge can't see \(playerName). Open System Settings to allow it.")
    }
}

/// All the lyrics in a column that glides up so the line being sung stays in the middle,
/// fading out at the top and bottom edges.
struct LyricsScroller: View {
    let lines: [LyricLine]
    let current: Int?
    let progress: Double
    let tint: TintStyle
    let animate: Bool

    private let lineHeight: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let focus = current ?? -1 // -1 = before the first line
            // Only the lines that can be seen (plus one spare each side), not the whole song:
            // this redraws 30 times a second.
            let reach = Int((geo.size.height / 2) / lineHeight) + 2
            let first = max(0, focus - reach)
            let last = min(lines.count - 1, focus + reach)
            ZStack {
                if first <= last {
                    ForEach(first...last, id: \.self) { i in
                        KaraokeLine(
                            text: lines[i].text,
                            fill: i == focus ? progress : 0,
                            isCurrent: i == focus,
                            tint: tint
                        )
                        .frame(width: geo.size.width, height: lineHeight)
                        // The current line sits in the middle; the rest stack above and below it.
                        .offset(y: CGFloat(i - focus) * lineHeight)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(animate ? .spring(response: 0.5, dampingFraction: 0.85) : nil, value: focus)
        }
        .clipped()
        // Soft fade at the top and bottom instead of a hard cut.
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.3),
                    .init(color: .black, location: 0.7),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// One lyric line. The current line fills with the album cover (or colour) from left to
/// right as it's sung, like karaoke: a filled copy of the text on top, masked to `fill` of its width.
struct KaraokeLine: View {
    let text: String
    let fill: Double
    let isCurrent: Bool
    let tint: TintStyle

    private var font: Font { .system(size: 15, weight: .bold) }

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.white.opacity(isCurrent ? 0.4 : 0.3))
            .overlay(alignment: .leading) {
                // Only the line being sung gets the fill (drawing the cover behind every
                // line, 30 times a second, would be wasted work).
                if fill > 0 {
                    // The gradient (or cover / colour), cut into the shape of the words...
                    Tint(style: tint)
                        .mask {
                            Text(text)
                                .font(font)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        // ...then only the part that's been sung so far.
                        .mask(alignment: .leading) {
                            GeometryReader { geo in
                                Rectangle().frame(width: geo.size.width * CGFloat(fill))
                            }
                        }
                }
            }
            // The current line is full size; the others are a bit smaller, like Apple Music.
            .scaleEffect(isCurrent ? 1 : 0.86)
            .animation(.easeOut(duration: 0.3), value: isCurrent)
    }
}

/// What the bars, progress bar and lyrics are painted with.
enum TintStyle {
    /// One plain colour.
    case solid(Color)
    /// A blend of the cover's main colours.
    case gradient([Color])
    /// The album cover itself.
    case artwork(NSImage)
}

/// Paints a `TintStyle` into whatever space it's given. It's used behind a mask
/// (the bars, the progress bar, the words), so the shape comes from the mask.
///
/// For artwork: `Color.clear` takes exactly the space it's given; the cover is drawn
/// over it at "fill" size and the overflow clipped, so the picture never pushes the layout around.
struct Tint: View {
    let style: TintStyle
    /// Bottom-to-top instead of left-to-right (for the equaliser bars).
    var vertical = false

    var body: some View {
        switch style {
        case .solid(let colour):
            colour
        case .gradient(let colours):
            LinearGradient(
                colors: colours,
                startPoint: vertical ? .bottom : .leading,
                endPoint: vertical ? .top : .trailing
            )
        case .artwork(let artwork):
            Color.clear
                .overlay {
                    // Already small and brightened (MusicController.tintArtwork), so this is cheap
                    // to draw every frame.
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        }
    }
}
