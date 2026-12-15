import AppKit
import SwiftUI

/// The zone list over the whole panel, bound to the live clock. Picking a zone, the back chevron or
/// Escape returns to the circles.
struct ZonePicker: View {
    let clock: ClockModel
    let width: CGFloat
    let onDone: () -> Void

    @State private var query = ""
    @State private var catalog: ClockZoneCatalog?
    @FocusState private var searchFocused: Bool

    var body: some View {
        let catalog = catalog ?? clock.currentCatalog()
        ZonePickerContent(
            now: clock.now, zone: clock.zone, width: width, results: catalog.search(query),
            showsFollowSystem: query.trimmingCharacters(in: .whitespaces).isEmpty,
            field: TextField("搜索城市", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 10.5))
                .focused($searchFocused)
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

/// The list: a search field, "跟随系统" first, then every zone west to east with its time, a dot by
/// the current choice.
struct ZonePickerContent<Field: View>: View {
    let now: Date
    let zone: ClockZone
    var system: TimeZone = .autoupdatingCurrent
    let width: CGFloat
    let results: [ClockZoneCatalog.Entry]
    let showsFollowSystem: Bool
    /// The search field; the live panel passes a text field, renders pass static text.
    let field: Field
    var scrolls = true
    var onBack: () -> Void = {}
    var onPick: (ClockZone) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color(nsColor: palette.ink))
                        .padding(.leading, 5)
                        .frame(width: 34, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color(nsColor: palette.gray))
                    field.foregroundStyle(Color(nsColor: palette.ink))
                }
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Color(nsColor: palette.face), in: Capsule())
            }
            .padding(.trailing, 16)
            .padding(.top, 13)
            .padding(.bottom, 8)
            rows(palette)
        }
        .frame(width: width, height: Arrangement.height, alignment: .top)
        .background(Color(nsColor: palette.card))
    }

    @ViewBuilder
    private func rows(_ palette: Palette) -> some View {
        if scrolls {
            // Lazy: only the rows on screen are built. All 400-odd at once made opening the list slow.
            ZoneScroll(selectedID: selectedID) {
                LazyVStack(spacing: 0) { rowContent(palette) }.scrollTargetLayout().padding(.bottom, 8)
            }
        } else {
            VStack(spacing: 0) { rowContent(palette) }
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
    private func rowContent(_ palette: Palette) -> some View {
        if showsFollowSystem {
            ZoneRow(selected: zone == .system, title: "跟随系统", detail: ClockText.city(system, at: now),
                    time: ClockText.time(now, in: system), palette: palette) { onPick(.system) }
        }
        ForEach(results) { entry in
            ZoneRow(selected: zone == .fixed(entry.zone), title: entry.city, detail: entry.offset,
                    time: ClockText.time(now, in: entry.zone), palette: palette) { onPick(.fixed(entry.zone)) }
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
    let detail: String
    let time: String
    let palette: Palette
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 11)).foregroundStyle(Color(nsColor: palette.ink))
                Text(detail).font(.system(size: 9.5)).foregroundStyle(Color(nsColor: palette.gray))
                Spacer(minLength: 8)
                Text(time).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color(nsColor: palette.ink))
            }
            .lineLimit(1)
            .frame(height: 26.5)
            .overlay(alignment: .leading) {
                if selected { Circle().fill(Color(nsColor: palette.accent)).frame(width: 6, height: 6).offset(x: -18) }
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(nsColor: palette.ink).opacity(0.12)).frame(height: 0.5).offset(y: 0.5)
            }
            .padding(.bottom, 0.5)
            .padding(.leading, 40)
            .padding(.trailing, 16)
            .background(Color(nsColor: palette.ink).opacity(hovering ? 0.06 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(detail)，\(time)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}
