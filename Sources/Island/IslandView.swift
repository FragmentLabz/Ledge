import SwiftUI

struct IslandView: View {
    /// Size of the real notch, so the closed island matches it exactly.
    let notch: CGSize
    let model: IslandModel

    private var expanded: Bool { model.expanded }
    private var music: MusicController { model.music }

    /// Open island: the music player if a track is loaded, unless you tapped over to home.
    private var showsMusicPage: Bool { music.hasTrack && !model.showHome }

    // The "feel" of the island. Lower damping = more bounce.
    private let spring = Animation.spring(response: 0.42, dampingFraction: 0.72)

    /// How wide each "wing" either side of the notch is for each activity.
    private func wingWidth(_ kind: ActivityKind) -> CGFloat {
        switch kind {
        case .idle: return 0
        case .music: return 42
        case .timer, .timerDone: return 64
        case .volume, .brightness: return 70
        case .charging: return 58
        }
    }

    private var size: CGSize {
        if expanded {
            if showsMusicPage { return CGSize(width: 460, height: 180) }
            return CGSize(width: 460, height: model.calendar.nextTitle == nil ? 166 : 192)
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
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .top)))
            } else {
                collapsedContent
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(alignment: .top) {
            // Square top edge flush with the screen, ears at the top, rounded bottom corners.
            // Negative padding lets the ears poke out past the island's sides.
            IslandShape(bottomRadius: expanded ? 32 : 10, earRadius: earRadius)
                .fill(.black)
                .padding(.horizontal, -earRadius)
                .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 14, y: 6)
                // Green glow when you plug in the charger.
                .shadow(color: model.activityKind == .charging && !expanded ? Color.green.opacity(0.8) : .clear, radius: 12)
        }
        .contentShape(Rectangle())
        // Animate size changes that aren't caused by hovering (a song starting, volume keys...).
        .animation(spring, value: model.activityKind)
        .animation(spring, value: showsMusicPage)
        .onHover { hovering in
            model.hoverChanged(hovering, animation: spring)
        }
        .contextMenu {
            if model.canLaunchAtLogin {
                Toggle("Open at Login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Divider()
            }
            Button("Quit Island") { NSApp.terminate(nil) }
        }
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
                Equaliser(playing: music.isPlaying, visualiser: model.visualiser, colour: music.accentColour)
            }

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

        case .volume, .brightness:
            Wings(notchWidth: notch.width, wingWidth: wing, height: notch.height) {
                Image(systemName: hudSymbol(kind))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22)
            } right: {
                LevelBar(level: model.hudMuted ? 0 : model.hudLevel, colour: .white)
            }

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
        }
    }

    private func hudSymbol(_ kind: ActivityKind) -> String {
        if kind == .brightness { return "sun.max.fill" }
        if model.hudMuted || model.hudLevel == 0 { return "speaker.slash.fill" }
        if model.hudLevel < 0.34 { return "speaker.wave.1.fill" }
        if model.hudLevel < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - The island's outline

/// Like a rounded rectangle, but with concave "ears" at the top corners so the
/// island flows out of the screen edge, the way the iPhone's Dynamic Island does
/// out of the display. `rect` includes the ears.
///
///   ___                       ___
///      \_____________________/      <- ears curve into the top edge
///      |                     |
///       \___________________/       <- rounded bottom corners
struct IslandShape: Shape {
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

extension MusicController {
    /// The album art's colour as a SwiftUI colour, or white if there's no art yet.
    var accentColour: Color {
        accent.map { Color(nsColor: $0) } ?? .white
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

/// Four little bars in the album art's colour.
/// With real audio coming in, each bar is one slice of the sound (bass on the left,
/// treble on the right). If there's no audio access, they fake it with sine waves.
struct Equaliser: View {
    let playing: Bool
    let visualiser: AudioVisualiser
    let colour: Color

    private let maxHeight: CGFloat = 14
    private let minHeight: CGFloat = 3

    var body: some View {
        if visualiser.hasSignal {
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    bar(level: CGFloat(visualiser.levels[i]))
                }
            }
            .frame(height: maxHeight)
            // No .animation here on purpose: animating between updates made SwiftUI
            // redraw at the screen's full 120 Hz. ~23 plain updates a second looks the same.
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !playing)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { i in
                        let phase = t * (4.0 + Double(i) * 1.7) + Double(i) * 2.0
                        bar(level: playing ? CGFloat((sin(phase) + 1.0) / 2.0) : 0)
                    }
                }
                .frame(height: maxHeight)
            }
        }
    }

    private func bar(level: CGFloat) -> some View {
        Capsule()
            .fill(colour)
            .frame(width: 3, height: minHeight + level * (maxHeight - minHeight))
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A small rounded button like "5m".
struct PillButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
    }
}

// MARK: - Open island: music page

struct ExpandedMusic: View {
    let model: IslandModel
    let notchHeight: CGFloat

    private var music: MusicController { model.music }

    var body: some View {
        VStack(spacing: 12) {
            // This row sits either side of the camera.
            HeaderRow(model: model)
                .frame(height: notchHeight)

            HStack(spacing: 14) {
                ArtworkView(image: music.artwork, size: 64, corner: 12)

                VStack(alignment: .leading, spacing: 3) {
                    Text(music.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(music.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 16) {
                    ControlButton(symbol: "backward.fill", size: 16) { music.previous() }
                    ControlButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 22) { music.playPause() }
                    ControlButton(symbol: "forward.fill", size: 16) { music.next() }
                }
            }

            ProgressRow(music: music)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }
}

/// The row beside the camera on the music page: time (or timer) on the left,
/// a button to the home page and the battery on the right.
struct HeaderRow: View {
    let model: IslandModel

    var body: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                if model.timer.isActive {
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

            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { model.showHome = true }
            } label: {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 12))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if model.battery.hasBattery {
                HStack(spacing: 4) {
                    Text("\(model.battery.level)%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Image(systemName: model.battery.isCharging ? "battery.100percent.bolt" : "battery.75percent")
                        .font(.system(size: 14))
                        .foregroundStyle(model.battery.isCharging ? Color.green : Color.white)
                }
            }
        }
        .foregroundStyle(.white.opacity(0.8))
        .padding(.horizontal, 6)
    }
}

struct ProgressRow: View {
    let music: MusicController

    var body: some View {
        // Redraw twice a second so the bar creeps along smoothly.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let current = music.currentPosition(at: context.date)
            let fraction = music.duration > 0 ? min(max(current / music.duration, 0), 1) : 0

            HStack(spacing: 10) {
                Text(formatCountdown(current))
                    .frame(width: 36, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        Capsule().fill(music.accentColour)
                            .frame(width: geo.size.width * CGFloat(fraction))
                    }
                }
                .frame(height: 4)
                Text(formatCountdown(music.duration))
                    .frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

// MARK: - Open island: home page (clock, calendar, timer)

struct ExpandedHome: View {
    let model: IslandModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Beside the camera: a way back to the music player, if there is one.
            HStack {
                if model.music.hasTrack {
                    Button {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { model.showHome = false }
                    } label: {
                        Image(systemName: "music.note")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.music.accentColour)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .frame(height: notchHeight)

            HStack(alignment: .center) {
                // TimelineView redraws its contents on a schedule - here, every second.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                Spacer()

                if model.battery.hasBattery {
                    BatteryView(level: model.battery.level, charging: model.battery.isCharging)
                }
            }

            EventLine(calendar: model.calendar)

            TimerRow(timer: model.timer)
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
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: .medium))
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
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    Text(formatCountdown(timer.remaining(at: context.date)))
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                }
                Spacer()
                PillButton(title: "+1 min") { timer.addMinute() }
                ControlButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", size: 14) {
                    if timer.isRunning {
                        timer.pause()
                    } else {
                        timer.resume()
                    }
                }
                ControlButton(symbol: "xmark", size: 13) { timer.cancel() }
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .foregroundStyle(.white.opacity(0.6))
                ForEach(presets, id: \.self) { minutes in
                    PillButton(title: "\(minutes)m") { timer.start(minutes: Double(minutes)) }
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
