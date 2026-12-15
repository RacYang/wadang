import Foundation
import Observation

/// The live clock: the chosen zone (saved) and the current minute. It ticks on each whole minute;
/// the owner calls `refresh()` when the system clock, time zone or sleep state changes.
@MainActor
@Observable
final class ClockModel {
    private(set) var now = Date()
    var zone: ClockZone {
        didSet { zone.save(to: defaults) }
    }

    /// The zone list, built in the background when the panel opens so the list opens at once.
    @ObservationIgnored private(set) var catalog: ClockZoneCatalog?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var catalogTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        zone = ClockZone.load(from: defaults)
    }

    func start() {
        refresh()
        prepareCatalog()
    }

    /// Builds the zone list off the main thread unless the current one still holds: names and
    /// offsets are taken at build time, so it is rebuilt after the next daylight saving switch.
    /// The first build also reads the zones' coordinates, so the panel's first draw does not.
    func prepareCatalog() {
        if let catalog, catalog.isValid(at: Date()) { return }
        guard catalogTask == nil else { return }
        catalogTask = Task {
            let built = await Task.detached(priority: .userInitiated) {
                _ = ZoneLocations.system
                return ClockZoneCatalog()
            }.value
            catalog = built
            catalogTask = nil
        }
    }

    /// The zone list for the picker: the prepared one while it holds, otherwise built now.
    func currentCatalog() -> ClockZoneCatalog {
        if let catalog, catalog.isValid(at: Date()) { return catalog }
        let built = ClockZoneCatalog()
        catalog = built
        return built
    }

    /// Reads the time now and schedules the next tick for the next whole minute.
    func refresh() {
        now = Date()
        timer?.invalidate()
        let timer = Timer(fire: ClockSchedule.nextMinute(after: now), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
