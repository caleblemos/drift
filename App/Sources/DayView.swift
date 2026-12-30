import DriftKit
import SwiftUI

struct DayView: View {
    @Bindable var model: AppModel
    @State private var editing: Edit?

    struct Edit: Identifiable {
        let entry: Entry
        let segment: Segment
        var id: UUID { segment.id }
    }

    private enum Row: Identifiable {
        case segment(Entry, Segment), loose(Entry), gap(Window)
        var id: String {
            switch self {
            case let .segment(_, segment): segment.id.uuidString
            case let .loose(entry): entry.id.uuidString
            case let .gap(window): "gap\(window.start.timeIntervalSince1970)"
            }
        }
        var start: Date {
            switch self {
            case let .segment(_, segment): segment.start
            case let .loose(entry): entry.start
            case let .gap(window): window.start
            }
        }
    }

    var body: some View {
        let today = Day(containing: .now)
        let day = model.day
        let entries = model.entries(in: day)
        let report = model.report([day])
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(title(day, today)).font(.big(32, .bold))
                    Spacer()
                    RoundAction("Day before", "chevron.left") { model.day = day.adding(-1) }
                    RoundAction("Day after", "chevron.right") { model.day = day.adding(1) }.disabled(day >= today).opacity(day >= today ? 0.4 : 1)
                }
                .padding(.top, 8)
                summary(day, report, entries)
                if entries.isEmpty {
                    Text(day == today ? "Nothing yet. Answer the next check-in, or tap the mic on Now." : "Nothing was logged this day.")
                        .font(.drift(17)).foregroundStyle(Color.soft).card()
                } else {
                    LazyVStack(spacing: 0) {
                        let rows = rows(day, entries)
                        ForEach(rows) { row in
                            view(row)
                            if row.id != rows.last?.id { Divider().overlay(Color.ink.opacity(0.06)).padding(.leading, 78) }
                        }
                    }
                    .padding(.vertical, 6)
                    .background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .refreshable { await model.syncAndWait() }
        .background { Color.ground.ignoresSafeArea() }
        .task(id: "\(day.key)\(entries.count { $0.state == .sorted })\(model.tab == .day)") {
            guard model.tab == .day, report.accounted >= 60 else { return }
            await model.fetchReview(ReviewScope(day: day.key, count: 1))
        }
        .sheet(item: $editing) { SegmentEditor(model: model, entry: $0.entry, segment: $0.segment) }
    }

    private func title(_ day: Day, _ today: Day) -> String {
        if day == today { return "Today" }
        if day == today.adding(-1) { return "Yesterday" }
        return day.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func summary(_ day: Day, _ report: Report, _ entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.total(.work).asDuration).font(.big(44)).monospacedDigit()
                    Text("real work, \(model.profile.claim.asHours) claimed").font(.drift(15)).foregroundStyle(Color.soft)
                }
                Spacer()
                if let pulse = report.pulse {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(pulse)").font(.big(30)).monospacedDigit()
                        Text("pulse").font(.drift(15)).foregroundStyle(Color.soft)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Ribbon(day: day, segments: entries.flatMap(\.segments), profile: model.profile)
            KindLegend(minutes: Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, report.total($0)) }))
            if let review = model.reviews[ReviewScope(day: day.key, count: 1).name] {
                Divider().overlay(Color.ink.opacity(0.06))
                Text(review.text).font(.drift(17)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private func rows(_ day: Day, _ entries: [Entry]) -> [Row] {
        var rows = [Row]()
        for entry in entries {
            if entry.segments.isEmpty { rows.append(.loose(entry)) }
            else { rows += entry.segments.filter { $0.end > day.start && $0.start < day.end }.map { .segment(entry, $0) } }
        }
        let filled = entries.flatMap { e in e.segments.isEmpty ? [(e.start, e.end)] : e.segments.map { ($0.start, $0.end) } }.sorted { $0.0 < $1.0 }
        var reached = filled.first?.1
        for (start, end) in filled.dropFirst() {
            if let from = reached, start.timeIntervalSince(from) >= 300 { rows.append(.gap(Window(start: from, end: start))) }
            reached = max(reached ?? end, end)
        }
        return rows.sorted { $0.start > $1.start }
    }

    @ViewBuilder private func view(_ row: Row) -> some View {
        switch row {
        case let .segment(entry, segment):
            Button { editing = Edit(entry: entry, segment: segment) } label: {
                line(segment.start, tone: segment.category.kind.color, title: segment.title,
                     detail: [segment.category.label, segment.project].compactMap { $0 }.joined(separator: " · "), trailing: segment.minutes.asDuration, caught: caught(segment))
            }
            .buttonStyle(.plain)
        case let .loose(entry):
            Menu {
                if entry.state == .failed { Button("Try sorting again", systemImage: "arrow.clockwise") { model.retry(entry) } }
                Button("Sort it by hand", systemImage: "hand.tap") {
                    editing = Edit(entry: entry, segment: Segment(start: entry.start, end: entry.end, title: "", category: .deep))
                }
                Button("Delete", systemImage: "trash", role: .destructive) { model.remove(entry) }
            } label: {
                line(entry.start, tone: Color.ink.opacity(0.2), title: "“\(entry.said)”",
                     detail: entry.state == .waiting ? "Waiting to be sorted" : entry.state == .failed ? "Couldn’t sort this" : entry.reply ?? "Nothing to log",
                     trailing: "")
            }
            .buttonStyle(.plain)
        case let .gap(window):
            Button { model.listen(window) } label: {
                line(window.start, tone: .clear, title: "Unaccounted", detail: "Tap to say what happened", trailing: window.minutes.asDuration).opacity(0.72)
            }
            .buttonStyle(.plain)
        }
    }

    /// Scrolling the phone recorded inside something else.
    private func caught(_ segment: Segment) -> String? {
        guard segment.category.kind == .work || segment.category.kind == .life else { return nil }
        let seen = ScreenReport.scrolls(model.uses, from: segment.start, to: segment.end).prefix(2)
        return seen.isEmpty ? nil : seen.map { "\($0.name) \($0.minutes.asDuration)" }.joined(separator: ", ")
    }

    private func line(_ time: Date, tone: Color, title: String, detail: String, trailing: String, caught: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(time.clock).font(.drift(13, relativeTo: .footnote)).foregroundStyle(Color.soft).monospacedDigit()
                .frame(width: 62, alignment: .trailing).padding(.top, 3)
            RoundedRectangle(cornerRadius: 1.5).fill(tone).frame(width: 4)
                .overlay { if tone == .clear { RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.drift(17, .medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text(detail).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft).multilineTextAlignment(.leading)
                if let caught {
                    (Text(Image(systemName: "iphone")).foregroundStyle(Kind.drift.color) + Text(" \(caught)")).font(.drift(14, .medium, relativeTo: .footnote)).multilineTextAlignment(.leading)
                        .accessibilityLabel("Your phone saw \(caught)")
                }
            }
            Spacer(minLength: 4)
            Text(trailing).font(.drift(15)).foregroundStyle(Color.soft).monospacedDigit().padding(.top, 1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12).padding(.trailing, 16).padding(.leading, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct KindLegend: View {
    var minutes: [Kind: Double]?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Kind.allCases) { kind in
                    item(kind)
                    if kind != .drift { Spacer(minLength: 8) }
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(Kind.allCases) { item($0) }
            }
        }
    }

    private func item(_ kind: Kind) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(kind.color).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.label).font(.drift(13, relativeTo: .footnote)).foregroundStyle(Color.soft)
                if let minutes { Text((minutes[kind] ?? 0).asDuration).font(.drift(15, .medium)).monospacedDigit() }
            }
        }
        .fixedSize().accessibilityElement(children: .combine)
    }
}

struct SegmentEditor: View {
    let model: AppModel
    let entry: Entry
    @State var segment: Segment
    @State private var project: String
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, entry: Entry, segment: Segment) {
        self.model = model
        self.entry = entry
        _segment = State(initialValue: segment)
        _project = State(initialValue: segment.project ?? "")
    }

    /// Free time on either side, so one activity can't be stretched over another.
    private var room: ClosedRange<Date> {
        let others = model.entries(in: Day(containing: segment.start.addingTimeInterval(1))).flatMap(\.segments).filter { $0.id != segment.id }
        let middle = segment.start.addingTimeInterval(segment.minutes * 30)
        let day = Day(containing: middle)
        let from = others.map(\.end).filter { $0 <= middle }.max() ?? day.start
        let until = others.map(\.start).filter { $0 >= middle }.min() ?? min(day.end, max(.now, segment.end))
        return min(from, segment.start)...max(until, segment.end)
    }

    var body: some View {
        let room = room
        NavigationStack {
            Form {
                Section {
                    TextField("What it was", text: $segment.title)
                    TextField("Project (optional)", text: $project)
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                        ForEach(DriftKit.Category.allCases) { category in
                            let active = segment.category == category
                            Button { segment.category = category } label: {
                                HStack(spacing: 7) {
                                    Circle().fill(category.kind.color).frame(width: 8, height: 8)
                                    Text(category.label).font(.drift(15, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(active ? AnyShapeStyle(Color.key.opacity(0.16)) : AnyShapeStyle(Color.ink.opacity(0.06)), in: .rect(cornerRadius: 12))
                                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(active ? Color.key : .clear, lineWidth: 1.5) }
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                }
                Section {
                    DatePicker("From", selection: $segment.start, in: room.lowerBound...segment.end.addingTimeInterval(-60), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: $segment.end, in: segment.start.addingTimeInterval(60)...room.upperBound, displayedComponents: .hourAndMinute)
                }
                Section("What you said") { Text(entry.said).foregroundStyle(Color.soft) }
                Section {
                    Button("Delete this activity", role: .destructive) { model.remove(segment, from: entry); dismiss() }
                } footer: { Text("Your Mac learns from what you change here.") }
            }
            .navigationTitle("Fix it").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        segment.title = segment.title.trimmingCharacters(in: .whitespaces)
                        let name = project.trimmingCharacters(in: .whitespaces)
                        segment.project = name.isEmpty ? nil : name
                        model.replace(segment, in: entry)
                        dismiss()
                    }
                    .disabled(segment.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.large])
    }
}
