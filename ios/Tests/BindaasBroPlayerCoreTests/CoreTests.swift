import XCTest
@testable import BindaasBroPlayerCore

final class BindaasBroPlayerCoreTests: XCTestCase {

    func testDeterministicIdentityMatchesFormat() {
        let fp = CryptoUtils.sha256Hex("test-ios-seed")
        let mac = CryptoUtils.deriveDeterministicMac(fingerprintHex: fp)
        let key = CryptoUtils.deriveDeterministic6DigitKey(mac: mac, fingerprintHex: fp)

        XCTAssertEqual(mac.split(separator: ":").count, 6)
        XCTAssertEqual(mac, CryptoUtils.deriveDeterministicMac(fingerprintHex: fp))
        let firstByte = UInt8(mac.split(separator: ":")[0], radix: 16)!
        XCTAssertEqual(firstByte & 0x03, 0x02, "MAC must be locally administered unicast")
        XCTAssertEqual(key.count, 6)
        XCTAssertTrue(key.allSatisfy(\.isNumber))
        XCTAssertEqual(key, CryptoUtils.deriveDeterministic6DigitKey(mac: mac, fingerprintHex: fp))
    }

    func testBase64DecodingForEpg() {
        let encoded = Data("Cricket Live Final".utf8).base64EncodedString()
        XCTAssertEqual(CryptoUtils.decodeMaybeBase64(encoded), "Cricket Live Final")
        XCTAssertEqual(CryptoUtils.decodeMaybeBase64("Regular Title"), "Regular Title")
    }

    func testExtractXtreamFromGetPhpAndStreamPaths() {
        let xt1 = M3uParser.extractXtreamFromUrl("http://panel.example.com:8080/get.php?username=alice%40mail&password=p%20w&type=m3u_plus&output=ts")
        XCTAssertEqual(xt1?.serverUrl, "http://panel.example.com:8080")
        XCTAssertEqual(xt1?.username, "alice@mail")
        XCTAssertEqual(xt1?.password, "p w")

        let xt2 = M3uParser.extractXtreamFromUrl("https://host.tv/live/bob/secret/12345.m3u8")
        XCTAssertEqual(xt2?.serverUrl, "https://host.tv")
        XCTAssertEqual(xt2?.username, "bob")
        XCTAssertEqual(xt2?.password, "secret")

        XCTAssertNil(M3uParser.extractXtreamFromUrl("https://example.com/playlist.m3u"))
    }

    func testExtractUrlsFromMessyText() {
        let messy = """
        # comment line
        \u{200B}Check out http://demo.tv:8080/get.php?username=u1&amp;password=p1&type=m3u_plus",
        bare.server.net/live/foo/bar/99.m3u8
        https://ignored.com/image.png
        """
        let urls = M3uParser.extractUrlsFromMessyText(messy)
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(urls[0], "http://demo.tv:8080/get.php?username=u1&password=p1&type=m3u_plus")
        XCTAssertEqual(urls[1], "http://bare.server.net/live/foo/bar/99.m3u8")
    }

    func testParseM3uDemoContent() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BindaasBroPlayerCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // BindaasBroPlayer
        let demoUrl = repoRoot.appendingPathComponent("app/src/main/assets/demo_playlist.m3u")
        let content = try String(contentsOf: demoUrl, encoding: .utf8)
        let parsed = M3uParser.parseM3uContent(content)

        XCTAssertEqual(parsed.liveChannels.count, 21)
        XCTAssertEqual(parsed.vodMovies.count, 5)
        XCTAssertEqual(parsed.seriesItems.count, 4)
        XCTAssertEqual(parsed.liveCategories.count, 7)
        XCTAssertFalse(parsed.isXtreamBacked)
    }

    func testParentalLockRulesAndAdultSwimExemption() {
        let settings = AppSettings(parentalEnabled: true, parentalLockAdultAuto: true, parentalLockedCategoryIds: ["custom_lock"])
        XCTAssertTrue(ParentalHelper.isAdultText("18+ Premium"))
        XCTAssertTrue(ParentalHelper.isAdultText("XXX Channels"))
        XCTAssertTrue(ParentalHelper.isAdultText("Adults Only"))
        XCTAssertFalse(ParentalHelper.isAdultText("Adult Swim HD"))
        XCTAssertFalse(ParentalHelper.isAdultText("Kids & Family"))

        XCTAssertTrue(ParentalHelper.isCategoryLocked(categoryId: "custom_lock", categoryName: "Sports", settings: settings, parentalUnlocked: false))
        XCTAssertFalse(ParentalHelper.isCategoryLocked(categoryId: "custom_lock", categoryName: "Sports", settings: settings, parentalUnlocked: true))
    }

    func testIstTimeHelperFormattingAndProgress() {
        let nowSec: Int64 = 1_766_822_400 // fixed epoch
        let live = EpgProgram(title: "Live Show", startEpoch: nowSec - 600, stopEpoch: nowSec + 600)
        let past = EpgProgram(title: "Old Show", startEpoch: nowSec - 3600, stopEpoch: nowSec - 1800)

        XCTAssertTrue(IstTimeHelper.isNowPlaying(live, nowSec: nowSec))
        XCTAssertEqual(IstTimeHelper.programProgress(live, nowSec: nowSec), 0.5, accuracy: 0.01)
        XCTAssertTrue(IstTimeHelper.isPastCatchup(past, nowSec: nowSec))
        XCTAssertFalse(IstTimeHelper.isUpcomingOrLive(past, nowSec: nowSec))
        XCTAssertEqual(IstTimeHelper.last7IstDays().count, 7)
        XCTAssertEqual(IstTimeHelper.formatDurationMins(startEpoch: live.startEpoch, stopEpoch: live.stopEpoch), "20m")
        XCTAssertTrue(IstTimeHelper.formatCurrentIstClock(use24Hour: false).hasSuffix("IST"))
    }

    func testStorageUpsertPreservesVerifiedXtreamExpiry() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("bindaas_test_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = StorageManager(baseDirectory: tempDir)
        let initial = SavedPlaylist(
            id: "local_1",
            name: "My Xtream",
            type: .xtream,
            m3uUrl: "http://host:8080/get.php?username=u&password=p&type=m3u_plus&output=m3u8",
            serverUrl: "http://host:8080",
            username: "u",
            password: "p",
            status: "Active",
            expiryDate: "2027-06-01",
            expTimestamp: 1_811_808_000,
            channelsCount: 500,
            moviesCount: 200,
            seriesCount: 40,
            cloudId: 42
        )
        storage.upsertPlaylists([initial])

        // Simulate cloud stub returning without expiry or counts
        let cloudStub = SavedPlaylist(
            id: "cloud_42",
            name: "My Xtream Renamed",
            type: .xtream,
            m3uUrl: "http://host:8080/get.php?username=u&password=p&type=m3u_plus&output=m3u8",
            serverUrl: "http://host:8080",
            username: "u",
            password: "p",
            status: "Cloud Synced",
            expiryDate: "Unlimited",
            cloudId: 42
        )
        let merged = storage.upsertPlaylists([cloudStub])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].id, "local_1")
        XCTAssertEqual(merged[0].name, "My Xtream Renamed")
        XCTAssertEqual(merged[0].status, "Active")
        XCTAssertEqual(merged[0].expTimestamp, 1_811_808_000)
        XCTAssertEqual(merged[0].channelsCount, 500)
        XCTAssertEqual(merged[0].moviesCount, 200)
        XCTAssertEqual(merged[0].seriesCount, 40)
    }

    func testCustomOrdersAndHelpers() {
        let cats = [MediaCategory(id: "a", name: "A"), MediaCategory(id: "b", name: "B"), MediaCategory(id: "c", name: "C")]
        let reordered = OrderHelpers.applyCustomCategoryOrder(cats, orderedIds: ["c", "a"])
        XCTAssertEqual(reordered.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(OrderHelpers.toggleLiveExtension("http://h/live/u/p/1.ts"), "http://h/live/u/p/1.m3u8")
        XCTAssertEqual(OrderHelpers.toggleLiveExtension("http://h/live/u/p/1.m3u8"), "http://h/live/u/p/1.ts")
        XCTAssertEqual(OrderHelpers.toggleLiveExtension("http://h/live/u/p/1.ts?token=abc"), "http://h/live/u/p/1.m3u8?token=abc")
        XCTAssertEqual(OrderHelpers.toggleLiveExtension("http://h/live/u/p/12345"), "http://h/live/u/p/12345.m3u8")
        let resolvedTs = OrderHelpers.resolveLiveUrls(streamUrl: "http://h/live/u/p/1.m3u8", preferredFormat: "ts")
        XCTAssertEqual(resolvedTs.primary, "http://h/live/u/p/1.ts")
        XCTAssertEqual(resolvedTs.fallback, "http://h/live/u/p/1.m3u8")
        let resolvedBareM3u8 = OrderHelpers.resolveLiveUrls(streamUrl: "http://h/live/u/p/12345", preferredFormat: "m3u8")
        XCTAssertEqual(resolvedBareM3u8.primary, "http://h/live/u/p/12345.m3u8")
        XCTAssertEqual(resolvedBareM3u8.fallback, "http://h/live/u/p/12345")
        XCTAssertTrue(OrderHelpers.shouldPreferVlcEngine(for: "http://h/live/u/p/1.ts"))
        XCTAssertTrue(OrderHelpers.shouldPreferVlcEngine(for: "http://h/movie/u/p/1.mkv"))
        XCTAssertFalse(OrderHelpers.shouldPreferVlcEngine(for: "http://h/live/u/p/1.m3u8"))
        XCTAssertFalse(OrderHelpers.shouldPreferVlcEngine(for: "http://h/movie/u/p/1.mp4"))
        XCTAssertEqual(OrderHelpers.extractDisplayYear(releaseDate: "2024-05-12", title: "Movie"), "2024")
        XCTAssertEqual(OrderHelpers.extractDisplayYear(releaseDate: "", title: "Classic Film (1998) HD"), "1998")
        XCTAssertFalse(OrderHelpers.isLikelyNativeAvPlayerFormat("http://server/stream.ts"))
        XCTAssertFalse(OrderHelpers.isLikelyNativeAvPlayerFormat("http://server/movie.mkv"))
        XCTAssertTrue(OrderHelpers.isLikelyNativeAvPlayerFormat("http://server/stream.m3u8"))
        XCTAssertTrue(OrderHelpers.isLikelyNativeAvPlayerFormat("http://server/movie.mp4"))
        let ep = SeriesEpisode(id: "1", seasonNum: 2, episodeNum: 5, title: "The Return", streamUrl: "http://x/1.mp4")
        XCTAssertTrue(OrderHelpers.matchesEpisodeQuery(ep, query: "s02e05"))
        XCTAssertTrue(OrderHelpers.matchesEpisodeQuery(ep, query: "return"))
        XCTAssertEqual(OrderHelpers.formatClock(ms: 3_723_000), "1:02:03")
        XCTAssertEqual(OrderHelpers.formatClock(ms: 125_000), "02:05")
    }

    func testCatchupUrlBuilder() {
        let repo = IptvRepository()
        let pl = SavedPlaylist(
            name: "XC",
            type: .xtream,
            serverUrl: "http://panel.tv:8080",
            username: "user1",
            password: "pw1",
            serverTimezone: "UTC"
        )
        let ch = LiveChannel(id: "55", num: 1, name: "News", streamUrl: "http://panel.tv:8080/live/user1/pw1/55.m3u8", tvArchive: true)
        let prog = EpgProgram(title: "Prime Time", startEpoch: 1_700_000_000, stopEpoch: 1_700_003_600)
        let urls = repo.buildCatchupUrls(playlist: pl, channel: ch, program: prog, settings: AppSettings(xtreamLiveFormat: "m3u8"))
        XCTAssertTrue(urls.primary.contains("/timeshift/user1/pw1/60/"))
        XCTAssertTrue(urls.primary.hasSuffix("/55.m3u8"))
        XCTAssertTrue(urls.fallback.contains("/streaming/timeshift.php?"))
    }
}
