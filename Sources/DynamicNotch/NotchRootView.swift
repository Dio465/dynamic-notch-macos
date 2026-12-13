// Copyright (c) 2026 Dio465. MIT License.

import AppKit
import SwiftUI

struct NotchRootView: View {
    @ObservedObject var panel: PanelModel
    @ObservedObject var media = MediaController.shared
    @ObservedObject var lyrics = LyricsController.shared
    @ObservedObject var settings = SettingsStore.shared

    private var metrics: NotchMetrics? { NotchMetrics.resolve(mode: settings.displayMode) }
    private var lyricsShown: Bool { lyrics.isOn && media.hasMedia }

    var body: some View {
        GeometryReader { geo in
            let chrome = metrics
            ZStack(alignment: .top) {
                background(in: geo.size, metrics: chrome)
                if let chrome {
                    content(chrome)
                        .opacity(panel.expanded ? 1 : 0)
                        .allowsHitTesting(panel.expanded)
                }
            }
        }
        .ignoresSafeArea()
        .onChange(of: media.title) { _ in lyrics.noteTrackChanged() }
        .onChange(of: media.artist) { _ in lyrics.noteTrackChanged() }
        .contextMenu {
            Button("Settings…") { AppActions.openSettings() }
            Divider()
            Button("Quit Dynamic Notch") { AppActions.quit() }
        }
    }

    @ViewBuilder
    private func background(in size: CGSize, metrics: NotchMetrics?) -> some View {
        let hardware = metrics?.usesHardwareNotch ?? false
        let radius: CGFloat = hardware
            ? min(panel.expanded ? 24 : 12, size.height / 2)
            : (panel.expanded ? min(25, size.height / 2) : size.height / 2)
        if hardware {
            HardwareNotchShape(bottomRadius: radius, ear: metrics?.ear ?? 8)
                .fill(Color.black)
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(red: 0.02, green: 0.02, blue: 0.027))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        }
    }

    private func content(_ metrics: NotchMetrics) -> some View {
        let fade = metrics.usesHardwareNotch ? Color.black : Color(red: 0.02, green: 0.02, blue: 0.027)
        return VStack(spacing: 6) {
            header
                .frame(height: 16)
            ZStack {
                VStack(spacing: 6) {
                    nowPlayingRow
                    if media.hasMedia {
                        SeekBar(
                            duration: media.duration,
                            position: { media.interpolatedPosition(at: $0) },
                            playing: media.isPlaying,
                            scrubbing: $panel.scrubbing,
                            onSeek: { media.seek(to: $0) }
                        )
                    }
                }
                .opacity(lyricsShown ? 0 : 1)
                .allowsHitTesting(!lyricsShown)
                if lyricsShown {
                    LyricsPane(lyrics: lyrics, media: media, fade: fade)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, metrics.contentTop)
        .padding(.horizontal, 14 + metrics.ear)
        .padding(.bottom, 12)
        .animation(.easeOut(duration: 0.15), value: panel.expanded)
        .animation(.easeOut(duration: 0.22), value: lyricsShown)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                AppActions.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(white: 0.72))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(HoverScaleStyle())
            .help("Settings")

            Text(headerTitle)
                .font(.system(size: 10, weight: .semibold))
                .tracking(lyricsShown ? 0.2 : 0.8)
                .foregroundStyle(lyricsShown ? Color(white: 0.78) : Color(white: 0.56))
                .lineLimit(1)
            Spacer(minLength: 4)
            if media.hasMedia {
                Button {
                    lyrics.toggle()
                } label: {
                    SpeechBubbleIcon(active: lyrics.isOn)
                        .frame(width: 26, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(lyrics.isOn ? 0.18 : 0))
                        )
                }
                .buttonStyle(HoverScaleStyle())
                .help(lyrics.isOn ? "Hide lyrics" : "Show lyrics")
            }
            if media.hasMedia {
                Equalizer(playing: media.isPlaying && panel.expanded)
            }
        }
    }

    private var headerTitle: String {
        if lyricsShown {
            return media.artist.isEmpty ? media.title : "\(media.title)  ·  \(media.artist)"
        }
        return media.hasMedia ? "NOW PLAYING" : "DYNAMIC NOTCH"
    }

    private var nowPlayingRow: some View {
        HStack(spacing: 11) {
            artwork
            VStack(alignment: .leading, spacing: 3) {
                Text(media.hasMedia ? media.title : "Nothing playing")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(media.hasMedia ? media.artist : "Play something in any app")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.56))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if media.hasMedia {
                HStack(spacing: 4) {
                    transport("backward.fill", help: "Previous", size: 13, button: 36) { media.previous() }
                    transport(media.isPlaying ? "pause.fill" : "play.fill", help: media.isPlaying ? "Pause" : "Play", size: 16, button: 44) {
                        media.togglePlay()
                    }
                    transport("forward.fill", help: "Next", size: 13, button: 36) { media.next() }
                }
            }
        }
        .frame(height: 56)
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.11))
            if let image = media.artwork {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Text("♫")
                    .font(.system(size: 22))
                    .foregroundStyle(Color(white: 0.56))
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func transport(_ symbol: String, help: String, size: CGFloat, button: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: button, height: button)
        }
        .buttonStyle(HoverScaleStyle())
        .help(help)
    }
}

struct SeekBar: View {
    var duration: Double
    var position: (Date) -> Double
    var playing: Bool
    @Binding var scrubbing: Bool
    var onSeek: (Double) -> Void

    @State private var scrub: Double?
    @State private var hover = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing && scrub == nil)) { context in
            let shown = scrub ?? position(context.date)
            HStack(spacing: 8) {
                Text(Self.format(shown))
                    .frame(width: 36, alignment: .leading)
                GeometryReader { geo in
                    let fraction = duration > 0 ? min(1, max(0, shown / duration)) : 0
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color(white: 0.16))
                            .frame(height: hover || scrub != nil ? 6 : 4)
                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(4, geo.size.width * fraction), height: hover || scrub != nil ? 6 : 4)
                        if duration > 0, hover || scrub != nil {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 10, height: 10)
                                .offset(x: min(max(0, geo.size.width * fraction - 5), geo.size.width - 10))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard duration > 0 else { return }
                                scrubbing = true
                                let fraction = min(1, max(0, value.location.x / geo.size.width))
                                scrub = fraction * duration
                            }
                            .onEnded { value in
                                guard duration > 0 else { return }
                                let fraction = min(1, max(0, value.location.x / geo.size.width))
                                onSeek(fraction * duration)
                                scrub = nil
                                scrubbing = false
                            }
                    )
                    .onHover { inside in
                        hover = inside
                        if duration > 0 {
                            if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
                        }
                    }
                }
                .frame(height: 14)
                Text("-" + Self.format(max(0, duration - shown)))
                    .frame(width: 40, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle((scrub != nil) ? Color.white : Color(white: 0.56))
        }
        .frame(height: 14)
        .opacity(duration > 0 ? 1 : 0.45)
    }

    private static func format(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

struct Equalizer: View {
    var playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { context in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = context.date.timeIntervalSinceReferenceDate * (2.4 + Double(index) * 0.37) + Double(index)
                    let level = playing ? (3 + (9 - Double(index) * 1.4) * (0.5 + 0.5 * sin(phase))) : 3
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 2.5, height: level)
                }
            }
            .frame(width: 16, height: 12, alignment: .bottom)
        }
    }
}

struct SpeechBubbleIcon: View {
    var active: Bool

    var body: some View {
        SpeechBubble()
            .stroke(active ? Color.white : Color(white: 0.82), lineWidth: 1.3)
            .background(SpeechBubble().fill(active ? Color.white : Color.clear))
            .overlay(
                VStack(spacing: 1.6) {
                    Capsule().frame(width: 8, height: 1.1)
                    Capsule().frame(width: 5.5, height: 1.1)
                }
                .foregroundStyle(active ? Color.black.opacity(0.85) : Color(white: 0.82))
                .offset(y: -1)
            )
            .frame(width: 16, height: 13)
    }
}

struct SpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let tail: CGFloat = 2.4
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - tail)
        let radius: CGFloat = 3.2
        path.addRoundedRect(in: body, cornerSize: CGSize(width: radius, height: radius))
        path.move(to: CGPoint(x: body.minX + 3, y: body.maxY))
        path.addLine(to: CGPoint(x: body.minX + 2.4, y: rect.maxY))
        path.addLine(to: CGPoint(x: body.minX + 7, y: body.maxY))
        return path
    }
}

struct HardwareNotchShape: Shape {
    var bottomRadius: CGFloat
    var ear: CGFloat

    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: ear, dy: 0)
        let radius = min(bottomRadius, body.width / 2, max(0, body.height / 2))
        var path = Path()
        path.move(to: CGPoint(x: body.minX, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radius))
        path.addArc(
            center: CGPoint(x: body.maxX - radius, y: body.maxY - radius),
            radius: radius,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: body.minX + radius, y: body.maxY))
        path.addArc(
            center: CGPoint(x: body.minX + radius, y: body.maxY - radius),
            radius: radius,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.closeSubpath()
        guard ear > 0 else { return path }
        path.move(to: CGPoint(x: body.minX, y: body.minY))
        path.addLine(to: CGPoint(x: body.minX, y: body.minY + ear))
        path.addQuadCurve(
            to: CGPoint(x: body.minX - ear, y: body.minY),
            control: CGPoint(x: body.minX, y: body.minY)
        )
        path.closeSubpath()
        path.move(to: CGPoint(x: body.maxX, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX + ear, y: body.minY))
        path.addQuadCurve(
            to: CGPoint(x: body.maxX, y: body.minY + ear),
            control: CGPoint(x: body.maxX, y: body.minY)
        )
        path.closeSubpath()
        return path
    }
}

struct HoverScaleStyle: ButtonStyle {
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle().fill(Color.white.opacity(hover && !configuration.isPressed ? 0.12 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.9 : (hover ? 1.06 : 1))
            .opacity(configuration.isPressed ? 0.55 : 1)
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.14), value: hover)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
