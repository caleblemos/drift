import DriftKit
import SwiftUI

/// Day 8: what was claimed against what the seven days were, from dawn to night, ending on something to share.
struct RevealView: View {
    let model: AppModel
    let report: Report
    @State private var page = 0
    @State private var counted = false
    @State private var poster: Image?
    @Environment(\.dismiss) private var dismiss

    private static let last = 4
    private var sky: Sky { .fair([.dawn, .day, .dusk, .night, .day][page]) }
    private var tide: Double { [0.1, 0.25, 0.8, 0.35, 0][page] }

    var body: some View {
        ZStack {
            IslandScene(tide: tide, sky: sky, things: page == Self.last ? model.isle.things : [], bottles: page == 2 ? Isle.bottleLimit : 0)
                .animation(.easeInOut(duration: 2), value: page)
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    ForEach(0...Self.last, id: \.self) { Capsule().fill(sky.words.opacity($0 <= page ? 0.9 : 0.25)).frame(height: 3) }
                }
                .accessibilityHidden(true)
                HStack {
                    Spacer()
                    Button("Close", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
                }
                words.id(page).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 18)), removal: .opacity))
                Spacer(minLength: 0)
                Text(under).font(.drift(20, .medium)).foregroundStyle(.white).multilineTextAlignment(.center).frame(maxWidth: 320)
                    .id("under\(page)").transition(.opacity).padding(.bottom, 28)
                if page == Self.last {
                    VStack(spacing: 4) {
                        if let poster {
                            ShareLink(item: poster, preview: SharePreview("My seven days", image: poster)) { Label("Share it", systemImage: "square.and.arrow.up") }.buttonStyle(MainKey(onWater: true))
                        }
                        Button("Done") { dismiss() }.font(.drift(16, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else {
                    Button("Next", action: next).buttonStyle(MainKey(onWater: true)).padding(.bottom, 44)
                }
            }
            .foregroundStyle(sky.words).padding(.horizontal, 24).padding(.top, 8)
        }
        .contentShape(.rect).onTapGesture { if page < Self.last { next() } }
        .sensoryFeedback(.impact(weight: .medium), trigger: page)
        .task(id: page) {
            counted = false
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeOut(duration: 1.4)) { counted = true }
        }
        .onAppear {
            #if DEBUG
            if Demo.stage.hasPrefix("reveal") { page = min(Self.last, Int(Demo.stage.dropFirst(6)) ?? 0) }
            #endif
            let renderer = ImageRenderer(content: Poster(report: report, things: model.isle.things))
            renderer.scale = 3
            #if DEBUG
            if model.isDemo { try? renderer.uiImage?.pngData()?.write(to: .documentsDirectory.appending(path: "poster.png")) }
            #endif
            poster = renderer.uiImage.map(Image.init(uiImage:))
        }
    }

    private func next() { withAnimation(.easeInOut(duration: 0.5)) { page += 1 } }

    @ViewBuilder private var words: some View {
        switch page {
        case 0: line("Seven days ago you said you work", report.profile.claim.asHours)
        case 1: line("It was really", (counted ? report.averageWork : 0).asDuration)
        case 2: line("The tide took", (counted ? report.total(.drift) : 0).asDuration)
        case 3: line("But you had it in you", (counted ? report.longestBlock?.minutes ?? 0 : 0).asDuration)
        default: line("This is what you built", "\(model.isle.things.count) of \(Thing.allCases.count)")
        }
    }

    private var under: String {
        switch page {
        case 0: "a day"
        case 1: verdict
        case 2: (report.sinks.first.map { "Mostly \($0.name). " } ?? "") + "At this rate that’s \(Int(report.driftDaysPerYear.rounded())) full days a year."
        case 3: "in one stretch" + (report.longestBlock.map { " on \($0.title), \($0.start.formatted(.dateTime.weekday(.wide)))" } ?? "") + (report.bestHour.map { ". \(hourName($0)) is your hour." } ?? ".")
        default: "The island keeps going. So do the check-ins."
        }
    }

    private var verdict: String {
        report.gap > 15 ? "a day. \(report.gap.asDuration) of it didn’t happen." : report.gap < -15 ? "a day. \((-report.gap).asDuration) more than you gave yourself." : "a day. You called it."
    }

    private func line(_ over: String, _ number: String) -> some View {
        VStack(spacing: 6) {
            Text(over).font(.drift(19, .medium))
            Text(number).font(.big(76, .bold)).monospacedDigit().contentTransition(.numericText(countsDown: false)).lineLimit(1).minimumScaleFactor(0.5)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// Totals only. No project, app or anything that was said.
struct Poster: View {
    let report: Report
    let things: Set<Thing>

    var body: some View {
        let most = max(report.profile.claim * 60, report.days.map(\.work).max() ?? 1)
        VStack(spacing: 0) {
            Text("I said I work \(report.profile.claim.asHours) a day.").font(.system(size: 19, weight: .medium)).padding(.top, 34)
            Text("It was \(report.averageWork.asDuration).").font(.system(size: 45, weight: .bold, design: .rounded)).padding(.top, 2)
            Spacer()
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    fact(report.averageDrift.asDuration, "drifted a day")
                    fact(report.longestBlock?.minutes.asDuration ?? "–", "best stretch")
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(report.days) { day in
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 15, height: max(2, 62 * day.work / most))
                                Text(day.day.start.formatted(.dateTime.weekday(.narrow))).font(.system(size: 10, weight: .medium))
                            }
                        }
                    }
                    Text("real work, 7 days").font(.system(size: 12)).opacity(0.8)
                }
            }
            .foregroundStyle(.white).padding(.horizontal, 26).padding(.bottom, 16)
            Text("drift").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.75)).padding(.bottom, 14)
        }
        .foregroundStyle(Color(hex: 0x0A2A33))
        .frame(width: 360, height: 540)
        .background { IslandScene(tide: 0, sky: .fair(.day), things: things, frozen: true) }
        .clipped()
        .environment(\.colorScheme, .light)
    }

    private func fact(_ number: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(number).font(.system(size: 24, weight: .semibold, design: .rounded))
            Text(words).font(.system(size: 12)).opacity(0.8)
        }
    }
}
