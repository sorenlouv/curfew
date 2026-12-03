import Blocking
import SwiftUI

enum AppSection: String, CaseIterable {
    case active = "Active"
    case schedules = "Schedules"
    case groups = "Groups"
}

struct Dashboard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var groups: GroupStore
    @State private var section: AppSection

    /// What schedules made from groups depend on.
    private struct Following: Equatable {
        let groups: [SiteGroup]
        let schedules: [Schedule]?
    }

    init(section: AppSection = .active) {
        _section = State(initialValue: section)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.state != nil {
                SectionSwitcher(selection: $section).padding(.top, 4).padding(.bottom, 20)
            }
            if model.state == nil {
                if let warning = model.warning {
                    HelperUnavailable(detail: warning)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let warning = model.warning { Notice(text: warning) }
                        ZStack(alignment: .top) {
                            switch section {
                            case .active:
                                ActiveView { section = .schedules }.transition(.opacity)
                            case .schedules:
                                SchedulesView().transition(.opacity)
                            case .groups:
                                GroupsView().transition(.opacity)
                            }
                        }
                        .animation(.smooth(duration: 0.25), value: section)
                    }
                    .padding(.horizontal, 24).padding(.bottom, 24)
                    .frame(maxWidth: 480).frame(maxWidth: .infinity)
                    .animation(.smooth(duration: 0.25), value: model.warning)
                }
            }
        }
        .frame(minWidth: 440, minHeight: 560)
        .showsShortcutHintsWhileCommandIsHeld()
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        // A schedule made from a group follows it: after a group changes, and at launch for a change made
        // while the helper couldn't be reached.
        .task(id: Following(groups: groups.groups, schedules: model.state?.schedules)) { await model.follow(groups.groups) }
    }
}

/// The top-level pages. The selection slides between them. ⌘1, ⌘2 and ⌘3 switch pages from the keyboard,
/// and holding ⌘ shows them in place of the names.
struct SectionSwitcher: View {
    @Binding var selection: AppSection
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                Button { selection = section } label: {
                    Text(section.rawValue).shortcutHint()
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(section == selection ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(.secondary))
                        .frame(width: 104, height: 26)
                        .background {
                            if section == selection {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.raised)
                                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .shortcut(KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command))
                .help("\(section.rawValue) (⌘\(index + 1))")
                .accessibilityAddTraits(section == selection ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.snappy(duration: 0.25), value: selection)
    }
}

/// A problem that leaves the app usable, such as a degraded blocking layer.
struct Notice: View {
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Shown in place of the pages when the helper has never answered.
struct HelperUnavailable: View {
    @EnvironmentObject private var model: AppModel
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
            Text("Curfew can't reach its helper").pageTitle().multilineTextAlignment(.center)
            Text("Blocking runs in a background helper. Install Curfew with its installer package, then try again.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Try again") { Task { await model.refresh() } }.buttonStyle(PrimaryAction())
                .shortcut(.defaultAction).padding(.top, 8)
            Text(detail).font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 8)
        }
        .frame(maxWidth: 340).padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
