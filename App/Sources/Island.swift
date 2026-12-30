import CoreMotion
import DriftKit
import SwiftUI

/// The island and its tide: one photograph for each light and weather, whose own water moves. The water is the timer: out after
/// an answer, up to the palms when the apps lock.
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
            let still = frozen || reduceMotion
            // The photograph is a little too tall, so it can turn without showing its corners.
            let size = Plate.size(filling: proxy.size, over: frozen ? 1 : 1.07)
            let surface = size.height * (0.6 - 0.056 * tide)
            ZStack {
                ZStack {
                    Plate(sky: sky)
                    ForEach(Spot.all) { spot in if things.contains(spot.thing) { stand(spot, size) } }
                }
                .drawingGroup()
                .modifier(Water(size: size, surface: surface, swell: sky.swell, still: still, plain: frozen))
                if sky.isLit {
                    ForEach(Spot.all) { spot in
                        if things.contains(spot.thing) {
                            Lamp(thing: spot.thing, size: size.width * spot.size, still: still)
                                .frame(width: size.width * spot.size, height: size.width * spot.size).position(spot.middle(size)).transition(.opacity)
                                // The tide puts the fire out, then the lamp in the hut.
                                .opacity(spot.thing == .campfire ? max(0, 1 - tide * 2.5) : spot.thing == .hut ? max(0, 1 - tide * 1.4) : 1)
                        }
                    }
                }
                if things.contains(.boat) {
                    Afloat(phase: 0.4, still: still) { picture("boat", size.width * 0.14) }
                        .position(x: size.width * 0.29, y: surface + size.height * 0.026 - size.width * 0.07).transition(.move(edge: .leading))
                }
                ForEach(0..<bottles, id: \.self) { i in
                    Afloat(phase: Double(i) * 1.7, still: still) { picture("bottle", size.width * 0.05) }
                        .position(x: size.width * [0.76, 0.45, 0.63, 0.23, 0.54, 0.29][i % 6], y: surface + size.height * [0.022, 0.034, 0.018, 0.042, 0.046, 0.05][i % 6])
                        .transition(.opacity)
                }
                if sky.fall > 0, !still {
                    // Thinner behind the words at the top, so no drop reads as part of a letter.
                    Falling(sky: sky, surface: surface).mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.11), .init(color: .black.opacity(0.15), location: 0.14),
                                               .init(color: .black.opacity(0.15), location: 0.26), .init(color: .black, location: 0.31)], startPoint: .top, endPoint: .bottom)
                    }
                }
                if sky.weather == .storm, !still { Flash() }
            }
            .frame(width: size.width, height: size.height)
            // More sky, for when it turns.
            .background { Plate(sky: sky).scaleEffect(y: -1).offset(y: 1 - size.height) }
            .modifier(Level(still: still))
            .position(x: proxy.size.width / 2, y: proxy.size.height * (frozen ? 0.5 : 0.535))
            .overlay {
                LinearGradient(stops: [.init(color: sky.shade, location: 0), .init(color: sky.shade.opacity(0.8), location: 0.18), .init(color: .clear, location: 0.38),
                                       .init(color: .clear, location: 0.62), .init(color: Color(hex: 0x03202B).opacity(0.4), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 1.4), value: sky)
            .animation(.spring(duration: 0.9, bounce: 0.35), value: things)
            .animation(.easeInOut(duration: 1.2), value: bottles)
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true).ignoresSafeArea()
    }

    private func picture(_ name: String, _ size: Double) -> some View {
        Image(name).resizable().scaledToFit().frame(width: size, height: size).colorMultiply(sky.tint)
    }

    private func stand(_ spot: Spot, _ size: CGSize) -> some View {
        let side = size.width * spot.size
        return picture(spot.thing.rawValue, side)
            .background(alignment: .bottom) {
                Ellipse().fill(.black.opacity(0.4)).frame(width: side * 0.7, height: side * 0.07).blur(radius: side * 0.025).offset(x: side * 0.06, y: side * 0.025)
            }
            .transition(.scale(scale: 0, anchor: .bottom).combined(with: .opacity))
            .position(spot.middle(size))
    }
}

/// The photograph for a sky. Every one was taken from the same place, so they fade into each other.
struct Plate: View {
    let sky: Sky

    var body: some View {
        ZStack {
            // The old one stays until the new one covers it, so nothing dips to black between them.
            Image(sky.plate).resizable().id(sky.plate)
                .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.linear(duration: 0.05).delay(1.5))))
        }
    }

    static func size(filling space: CGSize, over: Double) -> CGSize {
        let width = max(space.width, space.height * 2 / 3) * over
        return CGSize(width: width, height: width * 1.5)
    }
}

/// Moves the water in a photograph. See Water.metal.
struct Water: ViewModifier, Animatable {
    let size: CGSize
    var surface: Double
    var swell: Double
    var still = false
    /// The photograph as it was taken.
    var plain = false
    /// Only the water, with nothing above it.
    var alone = false

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(surface, swell) }
        set { surface = newValue.first; swell = newValue.second }
    }

    func body(content: Content) -> some View {
        if plain {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
                let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                content.layerEffect(ShaderLibrary.water(.float2(size), .float(time), .float(surface), .float(swell), .float(alone ? 1 : 0)),
                                    maxSampleOffset: CGSize(width: 24, height: size.height * 0.09))
            }
        }
    }
}

/// Where each thing stands: its middle and its foot, as shares of the photograph. Its size is a share of the width.
private struct Spot: Identifiable {
    let thing: Thing, x: Double, foot: Double, size: Double
    var id: Thing { thing }

    func middle(_ plate: CGSize) -> CGPoint { CGPoint(x: plate.width * x, y: plate.height * foot - plate.width * size / 2) }

    static let all = [Spot(thing: .lighthouse, x: 0.715, foot: 0.59, size: 0.23), Spot(thing: .hut, x: 0.315, foot: 0.59, size: 0.125), Spot(thing: .flag, x: 0.405, foot: 0.588, size: 0.12),
                      Spot(thing: .chair, x: 0.64, foot: 0.594, size: 0.105), Spot(thing: .campfire, x: 0.46, foot: 0.597, size: 0.065)]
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
                    .frame(width: size * 2.2, height: size * 0.5).blur(radius: 3)
                    .scaleEffect(x: turn, anchor: .trailing).opacity(min(1, abs(turn) * 1.8))
                    .position(x: size * 0.5 - size * 1.1, y: size * 0.16)
                    .blendMode(.plusLighter)
                    .overlay { glow(size * 0.45, 0.9).position(x: size * 0.5, y: size * 0.16) }
            case .campfire: glow(size * 3.4, 0.55 + (still ? 0 : 0.12 * sin(time * 7) + 0.08 * sin(time * 17)))
            case .hut: glow(size * 0.7, 0.5).offset(x: size * 0.02, y: size * 0.18)
            default: EmptyView()
            }
        }
    }

    private func glow(_ width: Double, _ strength: Double) -> some View {
        let ember = Color(hex: 0xFFB25E)
        return RadialGradient(stops: [.init(color: ember.opacity(strength), location: 0), .init(color: ember.opacity(strength * 0.42), location: 0.25), .init(color: ember.opacity(strength * 0.13), location: 0.55),
                                      .init(color: ember.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: width / 2)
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
    let phase: Double, still: Bool
    @ViewBuilder let content: Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let time = still ? phase : timeline.date.timeIntervalSinceReferenceDate
            content
                .background(alignment: .bottom) {
                    content.scaleEffect(x: 1, y: -0.45, anchor: .bottom).brightness(-0.25).blur(radius: 2.5).opacity(0.4)
                }
                .rotationEffect(.degrees(2 * sin(time * 0.8 + phase)), anchor: .bottom)
                .offset(y: 2 * sin(time * 1.1 + phase))
        }
    }
}

/// Turns the whole picture against the phone, so its horizon stays level with the real one.
private struct Level: ViewModifier {
    let still: Bool

    func body(content: Content) -> some View {
        content.rotationEffect(.radians(still ? 0 : -Motion.shared.tilt))
            .onAppear { if !still { Motion.shared.start() } }
            .onDisappear { if !still { Motion.shared.stop() } }
    }
}

/// Which way is down.
@MainActor @Observable final class Motion {
    static let shared = Motion()
    static let most = 0.12
    /// Radians the phone leans, as far as the picture can follow.
    var tilt = 0.0
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var scenes = 0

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
                let lean = max(-Motion.most, min(Motion.most, asin(max(-1, min(1, across))) * 0.7))
                let step = (lean - Motion.shared.tilt) * 0.12
                if abs(step) > 0.0002 { Motion.shared.tilt += step }
            }
        }
    }

    func stop() {
        scenes = max(0, scenes - 1)
        if scenes == 0 { manager.stopDeviceMotionUpdates() }
    }
}
