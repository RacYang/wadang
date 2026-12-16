import AppKit
import SwiftUI

/// The zone list in the right half of the panel, bound to the live clock. Picking a zone, the back
/// arrow or Escape returns to the panel.
struct ZonePicker: View {
    let clock: ClockModel
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var catalog: ClockZoneCatalog?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let catalog = catalog ?? clock.currentCatalog()
        ZonePickerContent(
            now: clock.now, zone: clock.zone, theme: .of(dark: colorScheme == .dark), results: catalog.search(query),
            showsFollowSystem: query.trimmingCharacters(in: .whitespaces).isEmpty,
            field: TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .focused($searchFocused)
                .accessibilityLabel("搜索城市")
                .onSubmit { if let choice = catalog.submitted(query) { pick(choice) } },
            onBack: onDone, onPick: pick)
            .onAppear {
                // Kept for as long as the list is open, so it never reorders under the pointer.
                self.catalog = catalog
                searchFocused = true
            }
            .onKeyPress(.escape) {
                onDone()
                return .handled
            }
    }

    private func pick(_ zone: ClockZone) {
        clock.zone = zone
        onDone()
    }
}

/// The list: a search field, "跟随系统" first, then every zone west to east with a sun or a moon and
/// its time; the one in use lies on a strip of paper.
struct ZonePickerContent<Field: View>: View {
    /// How far its rows reach past the list's own place on either side.
    static var overhang: CGFloat { 6 }

    let now: Date
    let zone: ClockZone
    var system: TimeZone = .autoupdatingCurrent
    let theme: PaperTheme
    let results: [ClockZoneCatalog.Entry]
    let showsFollowSystem: Bool
    /// The search field; the live panel passes a text field, pictures pass nothing.
    let field: Field
    var scrolls = true
    var onBack: () -> Void = {}
    var onPick: (ClockZone) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onBack) {
                    Cutout(Signs.back(Self.overhang + 1, 14.5), theme.ink).frame(width: Self.overhang + 14, height: 29).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                HStack(spacing: 0) {
                    Cutout(Signs.glass.moved(14, 11.5), theme.dim).frame(width: 26, height: 25)
                    field.foregroundStyle(Color(theme.ink))
                }
                .padding(.trailing, 10)
                .frame(height: 25)
                .background { PaperStrip(radius: 12.5, color: theme.track, theme: theme, isLying: false) }
                .padding(.trailing, Self.overhang)
                .padding(.top, 2)
            }
            .padding(.bottom, 7)
            rows
        }
    }

    @ViewBuilder
    private var rows: some View {
        if scrolls {
            // Lazy: only the rows on screen are built. All 400-odd at once made opening the list slow.
            ZoneScroll(selectedID: selectedID) {
                LazyVStack(spacing: 0) { rowContent }.scrollTargetLayout()
            }
        } else {
            VStack(spacing: 0) { rowContent }
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
        }
    }

    /// The chosen zone's row, when it is in the list, so the list opens on it.
    private var selectedID: String? {
        guard case .fixed(let fixed) = zone, results.contains(where: { $0.id == fixed.identifier }) else { return nil }
        return fixed.identifier
    }

    @ViewBuilder
    private var rowContent: some View {
        if showsFollowSystem {
            ZoneRow(selected: zone == .system, title: "跟随系统", offset: "", spoken: ClockText.city(system, at: now), time: ClockText.time(now, in: system),
                    isDay: Sun.isUp(at: now, in: system), theme: theme) { onPick(.system) }
        }
        ForEach(results) { entry in
            ZoneRow(selected: zone == .fixed(entry.zone), title: entry.city, offset: entry.offset, spoken: entry.offset, time: ClockText.time(now, in: entry.zone),
                    isDay: Sun.isUp(at: now, in: entry.zone), theme: theme) { onPick(.fixed(entry.zone)) }
        }
    }
}

/// A scroll view that opens centred on `selectedID`. The position is set before the first layout
/// (a `scrollTo` from `onAppear` runs before the lazy rows exist and can miss).
private struct ZoneScroll<Content: View>: View {
    @State private var position: String?
    let content: Content

    init(selectedID: String?, @ViewBuilder content: () -> Content) {
        _position = State(initialValue: selectedID)
        self.content = content()
    }

    var body: some View {
        ScrollView { content }
            .scrollIndicators(.never)
            .scrollPosition(id: $position, anchor: .center)
    }
}

private struct ZoneRow: View {
    let selected: Bool
    let title: String
    let offset: String
    let spoken: String
    let time: String
    let isDay: Bool
    let theme: PaperTheme
    let action: () -> Void
    @State private var hovering = false

    private static let pitch: CGFloat = 33

    var body: some View {
        let ink = selected ? theme.on : theme.ink, dim = selected ? theme.on : theme.dim
        Button(action: action) {
            GeometryReader { space in
                let right = space.size.width - 10, figure = Lettering.figure(time, height: 11.5)
                let detail = Lettering.name(offset, size: 11, weight: 600)
                let name = Lettering.name(title, size: 14, within: right - 30 - figure.box.width - detail.advance - 15)
                ZStack {
                    Cutout((isDay ? Signs.sun : Signs.moon).moved(isDay ? 17 : 16, 14), selected ? ink : isDay ? theme.strip(theme.battery) : theme.dim)
                    Cutout(name.path.moved(30, 19), ink)
                    Cutout(detail.path.moved(30 + name.advance + 5, 18.5), dim)
                    Cutout(figure.to(right, 19.5), ink)
                }
            }
            .frame(height: Self.pitch)
            .background(alignment: .top) {
                if selected {
                    PaperStrip(radius: 9, color: theme.load.eave, theme: theme, isLying: true).frame(height: 28).padding(.horizontal, 3)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 9).fill(Color(theme.ink).opacity(0.07)).frame(height: 28).padding(.horizontal, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel("\(title)，\(spoken)，\(time)，\(isDay ? "白天" : "晚上")")
        .accessibilityAction(.default, action)
        .onHover { hovering = $0 }
    }
}

/// A path filled with one colour, at its own coordinates.
private struct Cutout: View {
    let path: CGPath
    let color: PaperColor

    init(_ path: CGPath, _ color: PaperColor) { (self.path, self.color) = (path, color) }

    var body: some View { Path(path).fill(Color(color)) }
}

/// A strip of paper with its grain.
private struct PaperStrip: View {
    let radius: CGFloat
    let color: PaperColor
    let theme: PaperTheme
    let isLying: Bool

    var body: some View {
        GeometryReader { space in
            let path = Path(PaperPath.hand(PaperPath.rect(0, 0, space.size.width, space.size.height, r: radius), 0.12, seed: 3))
            path.fill(Color(color))
                .overlay {
                    if let grain = PaperGrain.image(theme) {
                        Image(decorative: grain, scale: 2).frame(width: space.size.width, height: space.size.height, alignment: .topLeading).clipShape(path)
                    }
                }
                .shadow(color: isLying ? Color(theme.shade).opacity(theme.isDark ? 0.5 : 0.3) : .clear, radius: 1, x: 0.4, y: 1)
        }
    }
}

extension Color {
    init(_ color: PaperColor) { self.init(cgColor: color.cg) }
}
