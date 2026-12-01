import Blocking
import SwiftUI

enum WebsitePreset: String, CaseIterable {
    case news = "News", social = "Social", custom = "Custom"

    var sites: [String] {
        switch self {
        case .news: Sites.news
        case .social: Sites.social
        case .custom: []
        }
    }
}

struct QuickBlock: View {
    @EnvironmentObject private var model: AppModel
    @Binding var preset: WebsitePreset
    @Binding var customSites: String
    @Binding var stop: Double
    let didStart: () -> Void
    @FocusState private var editingSites: Bool

    private var minutes: Int { max(1, Int(stop.rounded()) * 15) }
    private var domains: [String]? {
        preset == .custom ? try? Sites.parse(customSites) : preset.sites
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            ScreenTitle("Block now")
            Spacer()
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Websites").font(.headline)
            HStack(spacing: 6) {
                ForEach(WebsitePreset.allCases, id: \.self) { choice in
                    Button {
                        if choice == .custom, customSites.isEmpty {
                            customSites = preset.sites.joined(separator: ", ")
                        }
                        preset = choice
                        editingSites = choice == .custom
                    } label: {
                        HStack(spacing: 4) {
                            if choice == preset { Image(systemName: "checkmark").font(.caption.bold()) }
                            Text(choice.rawValue)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .foregroundStyle(choice == preset ? Palette.accent : Palette.ink)
                        .background(choice == preset ? Palette.wash : Palette.paper, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(choice == preset ? Palette.accent : .secondary.opacity(0.28)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice == preset ? .isSelected : [])
                }
            }
            if preset == .custom {
                Text("Domains, separated by commas, spaces or new lines").font(.caption).foregroundStyle(.secondary)
                WebsiteEditor(text: $customSites).focused($editingSites)
                if !customSites.isEmpty, domains == nil {
                    Text("Enter valid domain names, such as dr.dk.").font(.callout).foregroundStyle(.red)
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(preset.sites, id: \.self) { site in
                        Text(site).font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Duration").font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                digits(String(minutes / 60))
                Text("h").padding(.trailing, 5)
                digits(String(format: "%02d", minutes % 60))
                Text("min")
            }
            .font(.title3.weight(.medium)).foregroundStyle(.secondary)
            .accessibilityHidden(true)
            Slider(value: $stop, in: 0...96, step: 1) { Text("Duration") }
                .labelsHidden()
                .accessibilityValue(Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))))
            HStack {
                Text("1 min")
                Spacer()
                Text("12 h")
                Spacer()
                Text("24 h")
            }.font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(22).background(Palette.wash, in: RoundedRectangle(cornerRadius: 16))

        HStack {
            TimelineView(.everyMinute) { context in
                let expiry = context.date.addingTimeInterval(Double(minutes) * 60)
                let time = expiry.formatted(date: .omitted, time: .shortened)
                let sameDay = localCalendar().isDate(context.date, inSameDayAs: expiry)
                Label(sameDay ? "Ends at \(time)" : "Ends \(relativeTime(expiry, from: context.date).lowercased())", systemImage: "clock")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                guard let domains else { return }
                let command = Command.start(id: UUID(), sites: domains, minutes: minutes)
                Task { if await model.send(command) { didStart() } }
            } label: { Label("Start block", systemImage: "play") }
            .buttonStyle(PrimaryAction())
            .disabled(model.state == nil || model.working || domains == nil)
        }
    }

    private func digits(_ value: String) -> some View {
        // Reserve two digits for each number so the unit labels stay still at whole hours.
        Text(verbatim: "88").hidden()
            .overlay(alignment: .trailing) { Text(verbatim: value) }
            .font(.system(size: 36, weight: .medium)).monospacedDigit()
            .foregroundStyle(Palette.ink)
            .transaction { $0.animation = nil }
    }
}
