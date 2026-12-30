import CoreMotion
import DriftKit
import SwiftUI

/// The light for each part of the day, in good weather.
extension Mood {
    var sky: [Color] {
        switch self {
        case .dawn: [Color(hex: 0xA9C9EC), Color(hex: 0xF3D5E0), Color(hex: 0xFFE7CF)]
        case .day: [Color(hex: 0x86D8E2), Color(hex: 0xCDF0EC), Color(hex: 0xFFF1DC)]
        case .dusk: [Color(hex: 0x5C5AA6), Color(hex: 0xD9789A), Color(hex: 0xFFC08A)]
        case .night: [Color(hex: 0x061327), Color(hex: 0x0E2B4A), Color(hex: 0x2B5570)]
        }
    }

    /// Near water to deep water.
    var sea: [Color] {
        switch self {
        case .dawn: [Color(hex: 0x86CFD2), Color(hex: 0x2F9AA6), Color(hex: 0x135F78)]
        case .day: [Color(hex: 0x57CFC6), Color(hex: 0x179AA0), Color(hex: 0x0A5E72)]
        case .dusk: [Color(hex: 0xB98AA8), Color(hex: 0x4B6FA0), Color(hex: 0x1C3E6A)]
        case .night: [Color(hex: 0x2C7287), Color(hex: 0x11485F), Color(hex: 0x062536)]
        }
    }

    var sun: Color { self == .night ? Color(hex: 0xEAF3FF) : self == .dusk ? Color(hex: 0xFFE3B0) : Color(hex: 0xFFF8E8) }
    /// Multiplied over the island, which is painted in daylight.
    var tint: Color {
        switch self {
        case .dawn: Color(hex: 0xFFF0EA)
        case .day: .white
        case .dusk: Color(hex: 0xF0BCAE)
        case .night: Color(hex: 0x6E8FB4)
        }
    }
}

/// The island and its tide. The water is the timer: out after an answer, up to the palms when the apps lock.
struct IslandScene: View {
    /// 0 is out, 1 is in.
    var tide: Double
    var sky: Sky
    var things: Set<Thing> = []
    var bottles = 0
    /// For a picture of it.
    var frozen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            let side = min(width * 0.98, height * 0.5)
            let top = height * 0.255, left = (width - side) / 2
            let surface = surface(top, side, tide)
            let still = frozen || reduceMotion, mood = sky.mood
            ZStack(alignment: .top) {
                LinearGradient(stops: [.init(color: sky.air[0], location: 0), .init(color: sky.air[1], location: 0.36), .init(color: sky.air[2], location: 0.58)],
                               startPoint: .top, endPoint: .bottom)
                if mood == .night, sky.weather == .clear || sky.weather == .partly { Stars().opacity(sky.weather == .clear ? 1 : 0.5) }
                sun(side).position(x: width * (0.2 + 0.64 * sky.path), y: top + side * (0.6 - 0.24 * sin(.pi * sky.path)))
                if sky.weather == .storm, !still { Lightning() }
                if sky.clouds > 0 { Clouds(sky: sky, still: still) }
                if !still, sky.weather == .clear || sky.weather == .partly { Aloft(mood: mood) }
                ForEach(Spot.behind) { spot in stand(spot, side, left, top, still) }
                Image("Island").resizable().frame(width: side, height: side)
                    .colorMultiply(sky.tint)
                    .position(x: width / 2, y: top + side / 2)
                ForEach(Spot.ashore) { spot in stand(spot, side, left, top, still) }
                Sea(level: surface / height, colors: sky.sea, swell: sky.swell, speed: still ? 0 : 1, layers: 0..<1)
                if things.contains(.boat) {
                    Afloat(x: left + side * 0.17, surface: surface + side * 0.045, phase: 0.4, still: still) { picture("boat", side * 0.23) }
                        .transition(.move(edge: .leading))
                }
                ForEach(0..<bottles, id: \.self) { i in
                    Afloat(x: width * [0.9, 0.42, 0.7, 0.08, 0.56, 0.28][i % 6], surface: surface + [30, 40, 22, 52, 58, 24][i % 6], phase: Double(i) * 1.7, still: still) {
                        picture("bottle", side * 0.085)
                    }
                    .transition(.opacity)
                }
                Sea(level: surface / height, colors: sky.sea, swell: sky.swell, speed: still ? 0 : 1, layers: 1..<3)
                if sky.fall > 0, !still {
                    // Thinner behind the words at the top, so no drop reads as part of a letter.
                    Falling(sky: sky, surface: surface).mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.13), .init(color: .black.opacity(0.22), location: 0.16),
                                               .init(color: .black.opacity(0.22), location: 0.265), .init(color: .black, location: 0.3)], startPoint: .top, endPoint: .bottom)
                    }
                }
            }
            .animation(.easeInOut(duration: 1.4), value: sky)
            .animation(.spring(duration: 0.9, bounce: 0.35), value: things)
            .animation(.easeInOut(duration: 1.2), value: bottles)
        }
        .allowsHitTesting(false).accessibilityHidden(true).ignoresSafeArea()
        .onAppear { if !frozen { Motion.shared.start() } }
        .onDisappear { if !frozen { Motion.shared.stop() } }
    }

    /// From a wide beach to only palms above water.
    private func surface(_ top: Double, _ side: Double, _ tide: Double) -> Double { top + side * (0.775 - 0.285 * tide) }

    private func sun(_ side: Double) -> some View {
        ZStack {
            Circle().fill(sky.mood.sun.opacity(0.28)).frame(width: side * 0.66)
            Circle().fill(sky.mood.sun).frame(width: side * (sky.mood == .night ? 0.4 : 0.5))
        }
        .opacity(sky.sunlight * (sky.mood == .night ? 0.9 : 1))
    }

    private func picture(_ name: String, _ size: Double) -> some View {
        Image(name).resizable().scaledToFit().frame(width: size, height: size).colorMultiply(sky.tint)
    }

    @ViewBuilder private func stand(_ spot: Spot, _ side: Double, _ left: Double, _ top: Double, _ still: Bool) -> some View {
        if things.contains(spot.thing) {
            let size = side * spot.size
            picture(spot.thing.rawValue, size)
                .overlay { if sky.isDark { Lamp(thing: spot.thing, size: size, still: still) } }
                .transition(.scale(scale: 0, anchor: .bottom).combined(with: .opacity))
                .position(x: left + side * spot.x, y: top + side * spot.y - size / 2)
        }
    }
}

/// Where each thing stands: its middle and its foot, as shares of the island's square.
private struct Spot: Identifiable {
    let thing: Thing, x: Double, y: Double, size: Double
    var id: Thing { thing }

    static let behind = [Spot(thing: .lighthouse, x: 0.87, y: 0.785, size: 0.33)]
    static let ashore = [Spot(thing: .hut, x: 0.215, y: 0.71, size: 0.185), Spot(thing: .flag, x: 0.475, y: 0.632, size: 0.17),
                         Spot(thing: .chair, x: 0.73, y: 0.7, size: 0.17), Spot(thing: .campfire, x: 0.6, y: 0.705, size: 0.085)]
}

/// Light after sunset: the lighthouse sweeps, the fire flickers.
private struct Lamp: View {
    let thing: Thing
    let size: Double
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            switch thing {
            case .lighthouse:
                let turn = still ? 0.9 : sin(time * 0.5)
                Beam().fill(LinearGradient(colors: [Color(hex: 0xFFE9A8).opacity(0.5), Color(hex: 0xFFE9A8).opacity(0)], startPoint: .trailing, endPoint: .leading))
                    .frame(width: size * 2.2, height: size * 0.6)
                    .scaleEffect(x: turn, anchor: .trailing)
                    .position(x: size * 0.5 - size * 1.1, y: size * 0.16)
                    .blendMode(.plusLighter)
            case .campfire: glow(size * 3.4, 0.55 + (still ? 0 : 0.12 * sin(time * 7) + 0.08 * sin(time * 17)))
            case .hut: glow(size * 1.3, 0.3)
            default: EmptyView()
            }
        }
    }

    private func glow(_ width: Double, _ strength: Double) -> some View {
        RadialGradient(colors: [Color(hex: 0xFFB25E).opacity(strength), .clear], center: .center, startRadius: 0, endRadius: width / 2)
            .frame(width: width, height: width).blendMode(.plusLighter)
    }

    private struct Beam: Shape {
        func path(in r: CGRect) -> Path {
            Path { $0.addLines([CGPoint(x: r.maxX, y: r.midY - 2), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.midY + 2)]) }
        }
    }
}

/// Rides the water.
private struct Afloat<Content: View>: View {
    let x: Double, surface: Double, phase: Double, still: Bool
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
                let time = still ? phase : timeline.date.timeIntervalSinceReferenceDate
                let tilt = still ? 0 : Motion.shared.tilt
                content
                    .rotationEffect(.degrees(3.5 * sin(time * 0.8 + phase)) - .radians(tilt))
                    .offset(y: 3 * sin(time * 1.1 + phase) - (x - proxy.size.width / 2) * tan(tilt))
            }
            .position(x: x, y: surface)
        }
    }
}

/// Gulls by day, a shooting star now and then at night.
private struct Aloft: View {
    let mood: Mood

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                if mood == .night {
                    let part = time.truncatingRemainder(dividingBy: 14) / 0.9
                    guard part < 1 else { return }
                    let from = CGPoint(x: size.width * (0.95 - 0.5 * part), y: size.height * (0.1 + 0.11 * part))
                    var tail = Path()
                    tail.move(to: from)
                    tail.addLine(to: CGPoint(x: from.x + 70, y: from.y - 34))
                    context.stroke(tail, with: .linearGradient(Gradient(colors: [.white.opacity(0.9 * sin(part * .pi)), .clear]), startPoint: from, endPoint: CGPoint(x: from.x + 70, y: from.y - 34)), style: .init(lineWidth: 1.6, lineCap: .round))
                } else {
                    for i in 0..<3 {
                        let gull = Double(i)
                        let x = (time * (9 + gull * 2) + gull * 47).truncatingRemainder(dividingBy: size.width * 1.7) - 30
                        let y = size.height * (0.285 + 0.02 * gull) + 5 * sin(time * 0.7 + gull * 2)
                        let span = 8 - gull, flap = 2.5 + 2 * sin(time * 4.5 + gull * 1.9)
                        var wings = Path()
                        wings.move(to: CGPoint(x: x - span, y: y - flap))
                        wings.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - span * 0.4, y: y - flap - 2))
                        wings.addQuadCurve(to: CGPoint(x: x + span, y: y - flap), control: CGPoint(x: x + span * 0.4, y: y - flap - 2))
                        context.stroke(wings, with: .color((mood == .dusk ? Color.white : Color(hex: 0x0A2A33)).opacity(0.5)), style: .init(lineWidth: 1.6, lineCap: .round))
                    }
                }
            }
        }
    }
}

/// Which way is down, so the sea can stay level when the phone tips.
@MainActor final class Motion {
    static let shared = Motion()
    /// Radians the water leans across the screen. Read once a frame, so nothing observes it.
    var tilt = 0.0
    private let manager = CMMotionManager()
    private var scenes = 0

    private init() {
        #if DEBUG
        tilt = ProcessInfo.processInfo.environment["DRIFT_TILT"].flatMap(Double.init) ?? 0
        #endif
    }

    func start() {
        scenes += 1
        guard scenes == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let across = motion?.gravity.x else { return }
            MainActor.assumeIsolated {
                let lean = max(-0.2, min(0.2, asin(max(-1, min(1, across))) * 0.7))
                Motion.shared.tilt += (lean - Motion.shared.tilt) * 0.12
            }
        }
    }

    func stop() {
        scenes = max(0, scenes - 1)
        if scenes == 0 { manager.stopDeviceMotionUpdates() }
    }
}

/// Three slow swells. `level` is how far down the surface is, as a share of the height; `swell` makes them bigger.
struct Sea: View, Animatable {
    var level: Double
    var colors: [Color]
    var swell = 1.0
    var speed = 1.0
    var layers = 0..<3

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(level, swell) }
        set { level = newValue.first; swell = newValue.second }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: speed == 0)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate * speed
                let surface = size.height * level
                let slope = speed == 0 ? 0 : tan(Motion.shared.tilt)
                for layer in layers {
                    let depth = Double(layer)
                    let base = surface + depth * min(46, (size.height - surface) * 0.17)
                    let reach = (4.5 + depth * 1.6) * swell
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height + 1))
                    for x in stride(from: 0.0, through: size.width + 6, by: 6) {
                        let turn = x / size.width * .pi * 2
                        let y = base + reach * (sin(turn * 1.25 + time * (0.5 - depth * 0.09) + depth * 2.1) + 0.35 * sin(turn * 2.7 - time * 0.62 + depth))
                            - (x - size.width / 2) * slope
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width + 6, y: size.height + 1))
                    path.closeSubpath()
                    let shades: [Color] = switch layer {
                    case 0: [colors[0].opacity(0.74), colors[1]]
                    case 1: [colors[1].opacity(0.9), colors[2]]
                    default: [colors[1].mix(with: colors[2], by: 0.65), colors[2]]
                    }
                    context.fill(path, with: .linearGradient(Gradient(colors: shades), startPoint: CGPoint(x: 0, y: base - 8),
                                                             endPoint: CGPoint(x: 0, y: layer == 0 ? base + 150 : size.height)))
                }
            }
        }
    }
}

private struct Stars: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<46 {
                let a = noise(i, 1), b = noise(i, 2), c = noise(i, 3)
                let side = 1 + c * 1.6
                context.fill(Path(ellipseIn: CGRect(x: a * size.width, y: b * size.height * 0.42, width: side, height: side)), with: .color(.white.opacity(0.25 + c * 0.6)))
            }
        }
    }
}
