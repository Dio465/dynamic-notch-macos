// Copyright (c) 2026 Dio465. MIT License.

import DynamicNotchCore
import SwiftUI

struct LyricsPane: View {
    @ObservedObject var lyrics: LyricsController
    @ObservedObject var media: MediaController
    var fade: Color

    @State private var mids: [Int: CGFloat] = [:]
    @State private var offset: CGFloat = 0
    @State private var ready = false

    var body: some View {
        GeometryReader { viewport in
            ZStack {
                if lyrics.phase == .loading || lyrics.phase == .none || lyrics.phase == .idle {
                    Text(lyrics.phase == .none ? "Lyrics unavailable" : "Loading…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(white: 0.56))
                }
                if lyrics.phase == .synced {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !media.isPlaying)) { context in
                        let time = lyrics.lyricsTime(at: context.date)
                        let index = LyricsParser.currentLineIndex(in: lyrics.lines, at: time)
                        syncedList(index: index, time: time, viewportHeight: viewport.size.height)
                            .onChange(of: index) { newIndex in
                                scroll(to: newIndex, animated: ready)
                            }
                    }
                }
                if lyrics.phase == .plain {
                    ScrollView {
                        Text(lyrics.plain)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(white: 0.78))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineSpacing(4)
                    }
                }
                VStack {
                    LinearGradient(colors: [fade, fade.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10)
                    Spacer()
                    LinearGradient(colors: [fade.opacity(0), fade], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16)
                }
                .allowsHitTesting(false)
            }
        }
        .onAppear {
            ready = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ready = true }
        }
        .onChange(of: lyrics.lines.count) { _ in
            ready = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { ready = true }
        }
    }

    private func syncedList(index: Int, time: Double, viewportHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(lyrics.lines, id: \.index) { line in
                lineView(line, index: index, time: time)
            }
        }
        .coordinateSpace(name: "lyrics-column")
        .frame(maxWidth: .infinity, alignment: .leading)
        .offset(y: viewportHeight * 0.42 - offset)
        .onPreferenceChange(LineMidKey.self) { values in
            mids = values
            let target = max(0, index)
            guard let mid = values[target], !ready else { return }
            offset = mid
        }
    }

    private func lineView(_ line: LyricLine, index: Int, time: Double) -> some View {
        let distance = line.index - index
        let current = distance == 0
        let opacity = current ? 1.0 : (abs(distance) == 1 ? 0.45 : (abs(distance) == 2 ? 0.2 : 0))
        return Button {
            lyrics.seek(toLine: line.time)
        } label: {
            FlowLayout(spacing: 4) {
                ForEach(Array(line.words.enumerated()), id: \.offset) { _, word in
                    HStack(spacing: 0) {
                        ForEach(Array(word.syllables.enumerated()), id: \.offset) { _, syllable in
                            WipeText(
                                text: syllable.text,
                                fraction: fraction(syllable, line: line.index, index: index, time: time),
                                base: current ? Color.white.opacity(0.36) : Color.white,
                                lift: current ? -1.5 * fraction(syllable, line: line.index, index: index, time: time) : 0
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(current ? 1.2 : 1, anchor: .leading)
            .opacity(opacity)
            .animation(.easeOut(duration: 0.42), value: current)
            .animation(.easeOut(duration: 0.42), value: opacity)
        }
        .buttonStyle(.plain)
        .disabled(abs(distance) > 2)
        .background(GeometryReader { geo in
            Color.clear.preference(
                key: LineMidKey.self,
                value: [line.index: geo.frame(in: .named("lyrics-column")).midY]
            )
        })
        .onHover { inside in
            if abs(distance) <= 2 {
                if inside { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
            }
        }
    }

    private func fraction(_ syllable: LyricSyllable, line: Int, index: Int, time: Double) -> CGFloat {
        let distance = line - index
        if distance < 0 { return 1 }
        if distance > 0 { return 0 }
        guard syllable.duration > 0.001 else { return time >= syllable.time ? 1 : 0 }
        return CGFloat(min(1, max(0, (time - syllable.time) / syllable.duration)))
    }

    private func scroll(to index: Int, animated: Bool) {
        guard let mid = mids[max(0, index)] else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.42)) { offset = mid }
        } else {
            offset = mid
        }
    }
}

private struct WipeText: View {
    var text: String
    var fraction: CGFloat
    var base: Color
    var lift: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(base)
            .overlay(alignment: .leading) {
                Text(text)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.white)
                    .mask(alignment: .leading) {
                        GeometryReader { proxy in
                            Rectangle()
                                .frame(width: max(0, proxy.size.width * fraction))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                    }
            }
            .fixedSize()
            .offset(y: lift)
    }
}

private struct LineMidKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + (x > 0 ? spacing : 0)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX + 0.5 {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
