import Foundation
import Observation

@MainActor
@Observable
public final class ListeningStatsStore {
    public var selectedPeriod: ListeningStatsPeriod = .month
    public private(set) var stats: ListeningStatsResponse?
    public private(set) var recentScrobbles: [RecentScrobbleItem] = []
    public private(set) var currentTrackStat: TrackListeningStat?
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?

    private let scrobbleService: any ScrobbleServicing
    private let isBackendSignedIn: @MainActor () -> Bool
    private var lastLoadedTrackURI: String?

    public init(
        scrobbleService: any ScrobbleServicing,
        isBackendSignedIn: @escaping @MainActor () -> Bool
    ) {
        self.scrobbleService = scrobbleService
        self.isBackendSignedIn = isBackendSignedIn
    }

    public func loadArchive(period: ListeningStatsPeriod? = nil) async {
        if let period {
            selectedPeriod = period
        }
        guard isBackendSignedIn() else {
            clearState()
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let tzOffsetMinutes = TimeZone.current.secondsFromGMT() / 60
            async let statsTask = scrobbleService.fetchStats(
                period: selectedPeriod,
                tzOffsetMinutes: tzOffsetMinutes,
                limit: 15
            )
            async let recentTask = scrobbleService.fetchRecent(limit: 30)

            let (fetchedStats, fetchedRecent) = try await (statsTask, recentTask)
            stats = fetchedStats
            recentScrobbles = fetchedRecent
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshIfLoaded() async {
        guard stats != nil, !isLoading, isBackendSignedIn() else { return }
        do {
            let tzOffsetMinutes = TimeZone.current.secondsFromGMT() / 60
            async let statsTask = scrobbleService.fetchStats(
                period: selectedPeriod,
                tzOffsetMinutes: tzOffsetMinutes,
                limit: 15
            )
            async let recentTask = scrobbleService.fetchRecent(limit: 30)

            let (fetchedStats, fetchedRecent) = try await (statsTask, recentTask)
            stats = fetchedStats
            recentScrobbles = fetchedRecent
        } catch {
            // Silent background refresh; keep existing archive UI intact.
        }
    }

    public func loadTrackStat(for trackURI: String?, force: Bool = false) async {
        guard let trackURI, !trackURI.isEmpty, isBackendSignedIn() else {
            currentTrackStat = nil
            lastLoadedTrackURI = nil
            return
        }
        if !force && lastLoadedTrackURI == trackURI && currentTrackStat?.trackUri == trackURI {
            return
        }
        lastLoadedTrackURI = trackURI
        do {
            let stat = try await scrobbleService.fetchTrackStats(trackURI: trackURI)
            if lastLoadedTrackURI == trackURI {
                currentTrackStat = stat
            }
        } catch {
            // Non-fatal metadata query; keep playback UI unaffected.
        }
    }

    public func clearState() {
        stats = nil
        recentScrobbles = []
        currentTrackStat = nil
        lastLoadedTrackURI = nil
        errorMessage = nil
    }
}
