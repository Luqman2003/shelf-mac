import Foundation
import Testing
import UIKit
@testable import Shelf

/// An iPhone and a Mac kept matched through one iCloud copy. Each pretend
/// device runs the app's own stores and `ProfileBackup`, on settings and a
/// library file of its own; only iCloud and the clock are stood in for.
@MainActor
struct SyncTests {
    private let cloud = MemoryCloud()
    private let phone: Device
    private let mac: Device

    init() {
        phone = Device(cloud)
        mac = Device(cloud)
    }

    /// Everything each device has to say, said twice over.
    private func settle(_ devices: Device...) async {
        for _ in 1 ... 2 { for device in devices { await device.sync() } }
    }

    // MARK: One change

    @Test func aNewNamePhotoAndRatingReplaceTheOldOnes() async throws {
        let dracula = work("Dracula")
        phone.library.add(dracula)
        mac.library.add(work("Dracula"))
        phone.name = "Ada"
        phone.photo.set(square(.red))
        phone.library.setReview("Fine.", rating: 3, for: dracula.id)
        await settle(phone, mac)
        #expect(mac.name == "Ada")
        #expect(mac.library.works.first?.rating == 3)

        mac.name = "Ada L."
        mac.photo.set(square(.blue))
        mac.library.setReview("Better the second time.", rating: 5, for: mac.library.works[0].id)
        await settle(mac, phone)
        #expect(phone.name == "Ada L.")
        #expect(phone.library.works.first?.rating == 5)
        #expect(phone.library.works.first?.review == "Better the second time.")
        #expect(try #require(phone.photo.backupData) == mac.photo.backupData)
    }

    @Test func colorFavoriteAndSharingFollowTheNewest() async {
        phone.set(4, Profile.colorKey)
        phone.set("Dune", Profile.favouriteKey)
        phone.set(true, Profile.shareRatingsKey)
        await settle(phone, mac)
        mac.set(7, Profile.colorKey)
        mac.set("Emma", Profile.favouriteKey)
        mac.set(false, Profile.shareRatingsKey)
        await settle(mac, phone)
        #expect(phone.defaults.integer(forKey: Profile.colorKey) == 7)
        #expect(phone.defaults.string(forKey: Profile.favouriteKey) == "Emma")
        #expect(phone.defaults.object(forKey: Profile.shareRatingsKey) as? Bool == false)
    }

    @Test func theColorDealtToANewInstallIsNotAChange() async {
        phone.set(4, Profile.colorKey)
        await settle(phone)
        mac.set(9, Profile.colorKey)
        await settle(mac, phone)
        #expect(mac.defaults.integer(forKey: Profile.colorKey) == 4)
        #expect(phone.defaults.integer(forKey: Profile.colorKey) == 4)
    }

    @Test func whatIsRemovedOnOneIsRemovedOnTheOther() async {
        let dracula = work("Dracula")
        phone.library.add(dracula)
        mac.library.add(work("Dracula"))
        phone.library.setReview("Fine.", rating: 3, for: dracula.id)
        phone.library.setSeriesReview("Long.", rating: 4, forSeries: "saga")
        phone.library.addToBacklog(item("Emma"))
        phone.clubs.setBlocked(true, memberID: "m1", in: "g")
        phone.clubs.setBlocked(true, memberID: "m2", in: "g")
        phone.clubs.setOnly("m3", in: "g")
        phone.library.addSource(home, password: nil)
        let group = join(phone)
        await settle(phone, mac)
        #expect(mac.library.works[0].review == "Fine.")
        #expect(mac.library.seriesRatings == ["saga": 4])
        #expect(mac.library.backlog.map(\.title) == ["Emma"])
        #expect(mac.clubs.muted == ["g": ["m1", "m2"]])
        #expect(mac.clubs.only == ["g": "m3"])
        #expect(mac.library.sources == [home])
        #expect(mac.clubs.memberships.map(\.id) == [group])

        mac.library.setReview(nil, rating: nil, for: mac.library.works[0].id)
        mac.library.setSeriesReview("", rating: nil, forSeries: "saga")
        mac.library.removeFromBacklog(item("Emma").id)
        mac.clubs.setBlocked(false, memberID: "m1", in: "g")
        mac.clubs.setOnly(nil, in: "g")
        mac.library.removeSource(home)
        mac.clubs.leave(mac.clubs.memberships[0])
        await settle(mac, phone)
        for device in [phone, mac] {
            #expect(device.library.works.map(\.rating) == [nil])
            #expect(device.library.works.map(\.review) == [nil])
            #expect(device.library.seriesRatings.isEmpty && device.library.seriesReviews.isEmpty)
            #expect(device.library.backlog.isEmpty)
            #expect(device.clubs.muted == ["g": ["m2"]])
            #expect(device.clubs.only.isEmpty)
            #expect(device.library.sources.isEmpty)
            #expect(device.clubs.memberships.isEmpty)
        }
    }

    @Test func whatIsRemovedAndAddedAgainStays() async {
        let dracula = work("Dracula")
        phone.library.add(dracula)
        phone.library.setRating(4, for: dracula.id)
        phone.library.addToBacklog(item("Emma"))
        phone.library.addSource(home, password: nil)
        let group = join(phone)
        await settle(phone, mac)

        mac.library.removeFromBacklog(item("Emma").id)
        mac.library.removeSource(home)
        mac.clubs.leave(mac.clubs.memberships[0])
        phone.library.setRating(nil, for: dracula.id)
        await settle(mac, phone)

        let homeAgain = CatalogSource(name: "Home", rootURL: home.rootURL, username: home.username)
        phone.library.setRating(4, for: dracula.id)
        phone.library.addToBacklog(item("Emma"))
        phone.library.addSource(homeAgain, password: nil)
        join(phone)
        await settle(phone, mac)
        for device in [phone, mac] {
            #expect(device.library.backupRatings().values.sorted() == [4])
            #expect(device.library.backlog.count == 1)
            #expect(device.library.sources == [homeAgain])
            #expect(device.clubs.memberships.map(\.id) == [group])
        }
    }

    @Test func aRenamedMovedOrReloggedServerReplacesTheOldOne() async {
        phone.library.addSource(home, password: nil)
        await settle(phone, mac)

        var renamed = home
        renamed.name = "Attic"
        mac.library.updateSource(renamed, password: nil)
        await settle(mac, phone)
        #expect(phone.library.sources == [renamed])

        var moved = renamed
        moved.rootURL = URL(string: "https://attic.test/opds")!
        mac.library.updateSource(moved, password: nil)
        await settle(mac, phone)
        #expect(phone.library.sources == [moved])

        mac.library.signIn(moved, username: "someone else", password: nil)
        await settle(mac, phone)
        #expect(phone.library.sources == mac.library.sources)
        #expect(phone.library.sources.map(\.username) == ["someone else"])
    }

    @Test func aGroupJoinedAgainElsewhereTakesTheNewToken() async {
        let group = join(phone, token: "first")
        await settle(phone, mac)
        #expect(mac.clubs.memberships[0].token == "first")
        phone.clubs.leave(phone.clubs.memberships[0])
        join(phone, token: "second")
        await settle(phone, mac)
        #expect(mac.clubs.memberships.map(\.token) == ["second"])
        // Its old one never goes back to the Keychain the two share.
        mac.clubs.setUsesProfile(false, in: group)
        #expect(ClubTokens.token(for: group) == "second")
        await settle(mac, phone)
        #expect(phone.clubs.memberships[0].usesProfile == false)
        ClubTokens.delete(group)
    }

    // MARK: Both changed

    @Test func changesToDifferentThingsAreAllKept() async {
        phone.name = "Ada"
        await settle(phone, mac)
        phone.name = "Ada L."
        phone.library.addToBacklog(item("Emma"))
        mac.library.addToBacklog(item("Dune"))
        mac.library.setSeriesRating(5, forSeries: "saga")
        await settle(phone, mac)
        for device in [phone, mac] {
            #expect(device.name == "Ada L.")
            #expect(Set(device.library.backlog.map(\.title)) == ["Emma", "Dune"])
            #expect(device.library.seriesRatings == ["saga": 5])
        }
    }

    @Test(arguments: [true, false]) func theLaterOfTwoChangesWins(phoneSyncsFirst: Bool) async {
        phone.name = "Old"
        phone.library.setSeriesRating(1, forSeries: "saga")
        await settle(phone, mac)
        phone.name = "Earlier"
        mac.library.setSeriesRating(nil, forSeries: "saga")
        mac.name = "Later"
        phone.library.setSeriesRating(2, forSeries: "saga")
        await phoneSyncsFirst ? settle(phone, mac) : settle(mac, phone)
        for device in [phone, mac] {
            #expect(device.name == "Later")
            #expect(device.library.seriesRatings == ["saga": 2])
        }
    }

    /// Made at ten and sent at noon, it is still older than one from eleven.
    @Test func anOfflineChangeCountsFromWhenItWasMade() async {
        phone.name = "Old"
        await settle(phone, mac)
        cloud.reachable = false
        phone.name = "Offline, earlier"
        phone.library.setSeriesRating(3, forSeries: "saga")
        await phone.sync()
        cloud.reachable = true
        mac.name = "Later"
        await mac.sync()
        // The app was quit in between.
        phone.relaunch()
        await settle(phone, mac)
        for device in [phone, mac] {
            #expect(device.name == "Later")
            #expect(device.library.seriesRatings == ["saga": 3])
        }
    }

    @Test func threeDevicesSettleOnTheSame() async {
        let ipad = Device(cloud)
        phone.name = "One"
        mac.library.addToBacklog(item("Emma"))
        ipad.library.setSeriesRating(2, forSeries: "saga")
        await settle(phone, mac, ipad)
        ipad.name = "Three"
        mac.library.removeFromBacklog(item("Emma").id)
        await settle(ipad, phone, mac)
        for device in [phone, mac, ipad] {
            #expect(device.name == "Three")
            #expect(device.library.backlog.isEmpty)
            #expect(device.library.seriesRatings == ["saga": 2])
        }
    }

    /// A few hundred changes in no particular order on three devices that
    /// look when they like, with an old phone in between: what was changed
    /// last is what all three end up with.
    @Test(arguments: 1 ... 20) func anyOrderEndsWithTheLastChange(seed: UInt64) async {
        var random = Seeded(state: seed)
        let devices = [phone, mac, Device(cloud)], old = OldPhone(cloud)
        old.profile.name = "Old"
        await old.sync()
        for device in devices { await device.sync() }
        var name = "Old", ratings: [String: Double] = [:], backlog: Set<String> = [], muted: Set<String> = []
        for step in 1 ... 300 {
            let device = devices.randomElement(using: &random)!
            let pick = ["a", "b", "c"].randomElement(using: &random)!
            switch Int.random(in: 0 ..< 12, using: &random) {
            case 0:
                name = "Name \(step)"
                device.name = name
            case 1, 2:
                ratings[pick] = Double(step)
                device.library.setSeriesRating(Double(step), forSeries: pick)
            // Only what a device shows can be removed on it.
            case 3 where device.library.seriesRatings[pick] != nil:
                ratings[pick] = nil
                device.library.setSeriesRating(nil, forSeries: pick)
            case 4 where !device.library.backlog.contains { $0.title == pick }:
                backlog.insert(pick)
                device.library.addToBacklog(item(pick))
            case 5 where device.library.backlog.contains { $0.title == pick }:
                backlog.remove(pick)
                device.library.removeFromBacklog(item(pick).id)
            case 6 where !device.clubs.isBlocked(pick, in: "g"):
                muted.insert(pick)
                device.clubs.setBlocked(true, memberID: pick, in: "g")
            case 7 where device.clubs.isBlocked(pick, in: "g"):
                muted.remove(pick)
                device.clubs.setBlocked(false, memberID: pick, in: "g")
            case 8: await old.sync()
            case 9: device.relaunch()
            default: await device.sync()
            }
        }
        await settle(devices[0], devices[1], devices[2])
        let saves = cloud.saves
        await settle(devices[0], devices[1], devices[2])
        #expect(cloud.saves == saves)
        for device in devices {
            #expect(device.name == name)
            #expect(device.library.seriesRatings == ratings)
            #expect(Set(device.library.backlog.map(\.title)) == backlog)
            #expect(device.clubs.muted["g"] ?? [] == muted)
        }
    }

    // MARK: Clocks

    /// The Mac's clock is a day ahead or behind.
    @Test(arguments: [86_400, -86_400]) func aChangeMadeAfterSeeingAnotherIsNewer(ahead: Double) async {
        mac.clockAhead = ahead
        let group = join(mac)
        mac.library.addSource(home, password: nil)
        for name in ["One", "Two", "Three"] {
            mac.name = name
            await settle(mac, phone)
            #expect(phone.name == name)
            phone.name = name + "!"
            await settle(phone, mac)
            #expect(mac.name == name + "!")
        }
        phone.library.removeSource(phone.library.sources[0])
        phone.clubs.leave(phone.clubs.memberships[0])
        await settle(phone, mac)
        #expect(mac.library.sources.isEmpty && mac.clubs.memberships.isEmpty)
        mac.library.addSource(CatalogSource(name: "Home", rootURL: home.rootURL, username: home.username), password: nil)
        join(mac)
        await settle(mac, phone)
        #expect(phone.library.sources.count == 1)
        #expect(phone.clubs.memberships.map(\.id) == [group])
    }

    // MARK: Nothing for nothing

    @Test func matchedDevicesWriteNothing() async {
        phone.name = "Ada"
        phone.photo.set(square(.red))
        phone.library.addSource(home, password: nil)
        mac.library.addSource(CatalogSource(name: "Home", rootURL: home.rootURL, username: home.username), password: nil)
        join(phone)
        phone.library.addToBacklog(item("Emma"))
        mac.library.addToBacklog(item("Dune"))
        await settle(phone, mac)
        let saves = cloud.saves
        await settle(phone, mac)
        phone.relaunch()
        mac.relaunch()
        await settle(mac, phone)
        #expect(cloud.saves == saves)
    }

    @Test func anotherLookSoonAfterAsksNothing() async {
        phone.name = "Ada"
        await phone.sync()
        let looks = cloud.looks
        await phone.backup.lookAgain()
        #expect(cloud.looks == looks)
        cloud.reachable = false
        await phone.backup.syncCloud()
        cloud.reachable = true
        await phone.backup.lookAgain()
        #expect(cloud.looks == looks + 1)
    }

    /// Two devices saving at once: the second is told, looks again and
    /// adds its own.
    @Test func savesThatCrossAreBothKept() async {
        phone.name = "Ada"
        await settle(phone, mac)
        phone.library.addToBacklog(item("Emma"))
        mac.library.addToBacklog(item("Dune"))
        async let one: Void = phone.sync()
        async let two: Void = mac.sync()
        _ = await (one, two)
        await settle(phone, mac)
        for device in [phone, mac] { #expect(Set(device.library.backlog.map(\.title)) == ["Emma", "Dune"]) }
    }

    @Test func aChangeMadeWhileTheCopyGoesUpGoesUpToo() async {
        phone.name = "Ada"
        cloud.beforeSaving = {
            cloud.beforeSaving = nil
            phone.name = "Ada L."
        }
        await phone.sync()
        #expect(phone.name == "Ada L.")
        await phone.sync()
        await mac.sync()
        #expect(mac.name == "Ada L.")
    }

    // MARK: Losing things

    @Test func takingABookOffTheShelfIsNotClearingItsRating() async {
        let dracula = work("Dracula")
        phone.library.add(dracula)
        mac.library.add(work("Dracula"))
        phone.library.setReview("Fine.", rating: 4, for: dracula.id)
        await settle(phone, mac)
        mac.library.remove(mac.library.works[0])
        await settle(mac, phone)
        #expect(phone.library.works.map(\.rating) == [4])
        mac.library.add(work("Dracula"))
        #expect(mac.library.works.map(\.rating) == [4])
        #expect(mac.library.works.map(\.review) == ["Fine."])
    }

    @Test func aLostLibraryAndPhotoComeBackRatherThanGoEverywhere() async {
        phone.photo.set(square(.red))
        phone.library.setSeriesRating(4, forSeries: "saga")
        phone.library.addToBacklog(item("Emma"))
        phone.library.addSource(home, password: nil)
        await settle(phone, mac)
        mac.loseFiles()
        await settle(mac, phone)
        for device in [phone, mac] {
            #expect(device.library.seriesRatings == ["saga": 4])
            #expect(device.library.backlog.count == 1)
            #expect(device.library.sources == [home])
            #expect(device.photo.backupData != nil)
        }
    }

    /// Ended, or out of space, before a change reached the disk: the old
    /// value is back at the next launch, and is not a new change.
    @Test func aChangeThatWasNeverWrittenDoesNotUndoItElsewhere() async {
        phone.library.setSeriesRating(3, forSeries: "saga")
        phone.library.setSeriesRating(2, forSeries: "epic")
        await settle(phone, mac)
        await mac.losingWrites {
            mac.library.setSeriesRating(5, forSeries: "saga")
            mac.library.setSeriesRating(nil, forSeries: "epic")
            await settle(mac, phone)
        }
        #expect(mac.library.seriesRatings == ["saga": 3, "epic": 2])
        await settle(mac, phone)
        for device in [phone, mac] { #expect(device.library.seriesRatings == ["saga": 5]) }

        phone.library.setSeriesRating(1, forSeries: "saga")
        await phone.sync()
        await mac.losingWrites { await mac.sync() }
        await settle(mac, phone)
        for device in [phone, mac] { #expect(device.library.seriesRatings == ["saga": 1]) }
    }

    /// What was changed and removed under one Apple account says nothing
    /// about another's profile.
    @Test func anotherAppleAccountKeepsWhatItHas() async {
        let other = Device(cloud)
        other.name = "Grace"
        other.library.addSource(home, password: nil)
        phone.library.addSource(home, password: nil)
        phone.name = "Ada"
        phone.library.removeSource(home)
        await phone.sync()

        cloud.switchAccount(to: "another")
        await settle(other, phone)
        #expect(other.name == "Grace")
        #expect(other.library.sources == [home])
        #expect(phone.name == "Grace")
    }

    @Test func aCopyThatDoesNotReadIsLeftAlone() async {
        let strange = Data("{\"ratings\":[]}".utf8)
        cloud.put(strange)
        phone.name = "Ada"
        await phone.sync()
        #expect(cloud.copy?.data == strange)
        guard case .failed = phone.backup.cloud else { Issue.record("Nothing said about it"); return }
    }

    // MARK: One book, two keys

    /// A file from a catalog on one, and from a folder on the other.
    @Test func aBookKnownByAnotherKeyIsOneBook() async {
        var fromCatalog = work("Dracula")
        fromCatalog.entryID = "urn:dracula"
        let fromFolder = work("Dracula")
        phone.library.add(fromCatalog)
        mac.library.add(fromFolder)
        mac.library.setRating(2, for: fromFolder.id)
        await settle(mac, phone)
        #expect(phone.library.works.map(\.rating) == [2])
        phone.library.setRating(5, for: fromCatalog.id)
        await settle(phone, mac)
        #expect(mac.library.works.map(\.rating) == [5])
        mac.library.setRating(3, for: fromFolder.id)
        await settle(mac, phone)
        #expect(phone.library.works.map(\.rating) == [3])
        phone.library.setRating(nil, for: fromCatalog.id)
        await settle(phone, mac)
        #expect(mac.library.works.map(\.rating) == [nil])
        mac.library.setRating(1, for: fromFolder.id)
        await settle(mac, phone)
        #expect(phone.library.works.map(\.rating) == [1])
    }

    /// An edition stamp filled in later moves an old rating to a new key.
    @Test func aSteadierKeyDoesNotMakeARatingNew() async {
        let here = work("Dracula"), there = work("Dracula")
        phone.library.add(here)
        mac.library.add(there)
        phone.library.setRating(2, for: here.id)
        await settle(phone, mac)
        cloud.reachable = false
        mac.library.setRating(4, for: there.id)
        phone.library.setSourceRef("novels:/dracula", for: here.id)
        await phone.sync()
        cloud.reachable = true
        await settle(phone, mac)
        #expect(phone.library.works.map(\.rating) == [4])
        #expect(mac.library.works.map(\.rating) == [4])
    }

    // MARK: Privacy

    @Test func aBackupFileLeavesOutWhatOnlyICloudKeeps() async throws {
        phone.photo.set(square(.red))
        phone.library.addSource(home, password: "secret")
        let group = join(phone, token: "token")
        phone.clubs.leave(phone.clubs.memberships[0])
        join(phone, token: "token")
        await phone.sync()
        let file = try #require(try JSONSerialization.jsonObject(with: phone.backup.file().data) as? [String: Any])
        for part in ["photo", "sources", "groups", "forgotten", "changed"] { #expect(file[part] == nil) }

        let copy = String(decoding: try #require(cloud.copy?.data), as: UTF8.self)
        #expect(!copy.contains("\"token\"") && !copy.contains("secret"))
        Credentials.delete(home.credentialKey)
        ClubTokens.delete(group)
    }

    // MARK: Older versions

    /// The iPhone still on 2.1.1 writes its own old values back each time
    /// it looks, and drops every date.
    @Test func anOldPhoneNeverUndoesANewerChange() async {
        let old = OldPhone(cloud)
        old.profile.name = "Old"
        old.profile.ratings = ["series:saga": 1, "series:epic": 2]
        old.profile.backlog = [item("Emma")]
        await old.sync()
        await settle(mac, phone)
        #expect(mac.name == "Old")

        mac.name = "New"
        mac.library.setSeriesRating(5, forSeries: "saga")
        mac.library.setSeriesRating(nil, forSeries: "epic")
        mac.library.removeFromBacklog(item("Emma").id)
        for _ in 1 ... 3 {
            await mac.sync()
            await old.sync()
            await phone.sync()
            #expect(mac.name == "New")
        }
        await settle(mac, phone)
        for device in [phone, mac] {
            #expect(device.name == "New")
            #expect(device.library.seriesRatings == ["saga": 5])
            #expect(device.library.backlog.isEmpty)
        }
        // Another device starting now is given the new values too.
        let ipad = Device(cloud)
        await ipad.sync()
        #expect(ipad.name == "New")
        #expect(ipad.library.seriesRatings == ["saga": 5])

        // Once updated, that phone gives way rather than looking new.
        let updated = Device(cloud, startingWith: old.profile)
        await settle(updated, mac)
        for device in [updated, mac] {
            #expect(device.name == "New")
            #expect(device.library.seriesRatings == ["saga": 5])
            #expect(device.library.backlog.isEmpty)
        }
    }

    @Test func whatAnOldPhoneAddsAndRemovesArrives() async {
        let old = OldPhone(cloud)
        mac.library.addSource(home, password: nil)
        let group = join(mac)
        await mac.sync()
        await old.sync()
        #expect(old.profile.sources == [home])

        old.profile.ratings["series:saga"] = 4
        old.profile.backlog = [item("Emma")]
        old.profile.sources = []
        let later = cloud.now()
        old.profile.forgotten = [
            Forgotten.key(source: home.id): later, Forgotten.key(server: home): later, Forgotten.key(group: group): later,
        ]
        old.profile.groups = []
        await old.sync()
        await mac.sync()
        #expect(mac.library.seriesRatings == ["saga": 4])
        #expect(mac.library.backlog.count == 1)
        #expect(mac.library.sources.isEmpty)
        #expect(mac.clubs.memberships.isEmpty)
    }

    /// One save for each of the old phone's, and none in between.
    @Test func anOldPhoneStartsNoTugOfWar() async {
        let old = OldPhone(cloud)
        old.profile.name = "Old"
        await old.sync()
        mac.name = "New"
        await mac.sync()
        await old.sync()
        await mac.sync()
        let saves = cloud.saves
        for _ in 1 ... 5 { await settle(mac, phone) }
        #expect(cloud.saves == saves)
        await old.sync()
        for _ in 1 ... 5 { await settle(mac, phone) }
        #expect(cloud.saves == saves + 2)
    }

    @Test func updatingBothDevicesSettlesOnTheCopyInICloud() async {
        let old = OldPhone(cloud)
        old.profile.name = "In iCloud"
        old.profile.ratings = ["series:saga": 3]
        await old.sync()
        var other = OldPhone(cloud).profile
        other.name = "Stale"
        other.ratings = ["series:saga": 1, "series:epic": 2]
        let mac = Device(cloud, startingWith: other), phone = Device(cloud, startingWith: old.profile)
        await settle(mac, phone)
        for device in [phone, mac] {
            #expect(device.name == "In iCloud")
            #expect(device.library.seriesRatings == ["saga": 3, "epic": 2])
        }
    }

    /// Changed offline, then updated before it could go up.
    @Test func anUnsentChangeFromBeforeTheUpdateIsKept() async {
        let old = OldPhone(cloud)
        old.profile.name = "Sent"
        await old.sync()
        old.profile.name = "Not sent"
        let phone = Device(cloud, startingWith: old.profile, tag: cloud.copy?.tag)
        await settle(phone, mac)
        #expect(phone.name == "Not sent")
        #expect(mac.name == "Not sent")
    }

    // MARK: Pieces

    private let home = CatalogSource(name: "Home", rootURL: URL(string: "https://home.test/opds")!, username: "me")

    private func work(_ title: String) -> Work { Work(title: title, author: "Someone") }

    private func item(_ title: String) -> BacklogItem {
        let json = """
        {"id":"https://home.test/opds#\(title)","sourceID":"00000000-0000-0000-0000-000000000001","sourceName":"Home",
         "sourceURL":"https://home.test/opds","series":"\(title)","addedAt":1000,"entry":{"id":"\(title)","title":"\(title)","categories":[],"links":[]}}
        """
        return try! JSONDecoder().decode(BacklogItem.self, from: Data(json.utf8))
    }

    @discardableResult
    private func join(_ device: Device, token: String = "") -> Membership.ID {
        let json = #"{"id":"club-\#(ObjectIdentifier(cloud).hashValue)","name":"Club","sourceRef":"x:y"}"#
        let club = try! JSONDecoder().decode(Club.self, from: Data(json.utf8))
        return device.clubs.join(host: URL(string: "https://club.test/")!, club: club, displayName: "Me", token: token, usesProfile: true)
    }

    private func square(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        }
    }
}

// MARK: - Pretend devices

extension UserDefaults {
    /// Settings with nothing in them, of a test's own.
    static func empty() -> UserDefaults {
        let name = "dev.shelf.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

/// The same numbers each run, so that a failure comes back.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// iCloud's one record, with CloudKit's rule that a save must be over the
/// copy last read.
@MainActor
private final class MemoryCloud: ProfileCloud {
    private(set) var copy: CloudProfile.Copy?
    private(set) var saves = 0
    private(set) var looks = 0
    var reachable = true
    var beforeSaving: (() -> Void)?
    /// The time everywhere: a second later at each look.
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    func now() -> Date {
        time.addTimeInterval(1)
        return time
    }

    private var accountName = "mine"
    func account() async throws -> String? { accountName }
    func switchAccount(to name: String) {
        accountName = name
        copy = nil
    }

    func put(_ data: Data) {
        saves += 1
        copy = CloudProfile.Copy(data: data, savedAt: .now, tag: "\(saves)")
    }

    func fetch() async throws -> CloudProfile.Copy? {
        await Task.yield()
        guard reachable else { throw URLError(.notConnectedToInternet) }
        looks += 1
        return copy
    }

    func save(_ data: Data, over previous: CloudProfile.Copy?) async throws -> CloudProfile.Copy {
        beforeSaving?()
        await Task.yield()
        guard reachable else { throw URLError(.notConnectedToInternet) }
        guard previous?.tag == copy?.tag else { throw CloudProfile.Problem.changedMeanwhile }
        saves += 1
        let saved = CloudProfile.Copy(data: data, savedAt: .now, tag: "\(saves)")
        copy = saved
        return saved
    }

    func delete() async throws { copy = nil }
}

@MainActor
private final class Device {
    let defaults = UserDefaults.empty()
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let cloud: MemoryCloud
    var clockAhead: Double = 0

    private(set) var library: LibraryStore!
    private(set) var clubs: ClubStore!
    private(set) var photo: ProfilePhoto!
    private(set) var backup: ProfileBackup!

    /// `old` is what a version from before changes were dated left behind.
    init(_ cloud: MemoryCloud, startingWith old: OldPhone.Profile? = nil, tag: String? = nil) {
        self.cloud = cloud
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let old {
            defaults.set(old.name, forKey: Profile.nameKey)
            defaults.set(tag, forKey: "profile.cloudTag")
            let library = LibraryStore(file: file, history: history)
            library.restoreRatings(old.ratings)
            library.restoreBacklog(old.backlog ?? [])
            library.finishWriting()
        }
        launch()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private var file: URL { folder.appendingPathComponent("library.json") }
    private var history: ProfileHistory {
        ProfileHistory(defaults: defaults) { [weak self, cloud] in
            MainActor.assumeIsolated { cloud.now().addingTimeInterval(self?.clockAhead ?? 0) }
        }
    }

    /// Wired as `ShelfApp` does.
    private func launch() {
        library = LibraryStore(file: file, history: history)
        clubs = ClubStore(history: history)
        photo = ProfilePhoto(folder: folder)
        backup = ProfileBackup(store: library, clubs: clubs, photo: photo, cloud: cloud, history: history)
        let changed = { [weak backup] in MainActor.assumeIsolated { backup?.schedule() ?? () } }
        library.ratingsChanged = changed
        library.sourcesChanged = changed
        library.backlogChanged = changed
        clubs.membershipsChanged = changed
        clubs.mutesChanged = changed
        photo.changed = changed
    }

    func relaunch() {
        library.finishWriting()
        launch()
    }

    /// Launches again with the library file from before `change`.
    func losingWrites(_ change: () async -> Void) async {
        library.finishWriting()
        let kept = try! Data(contentsOf: file)
        await change()
        library.finishWriting()
        try! kept.write(to: file)
        launch()
    }

    func loseFiles() {
        library.finishWriting()
        try? FileManager.default.removeItem(at: folder)
        launch()
    }

    func sync() async { await backup.syncCloud() }

    var name: String? {
        get { defaults.string(forKey: Profile.nameKey) }
        set { set(newValue, Profile.nameKey) }
    }

    func set(_ value: Any?, _ key: String) {
        defaults.set(value, forKey: key)
        backup.schedule()
    }
}

/// An iPhone on 2.1.1, by its own rules: its values stay where both have
/// one, removals of servers and groups count, and fields it does not know
/// are dropped.
@MainActor
private final class OldPhone {
    struct Profile: Codable {
        var version = 1
        var app: String? = "Shelf"
        var name: String?
        var ratings: [String: Double] = [:]
        var reviews: [String: String]?
        var backlog: [BacklogItem]?
        var sources: [CatalogSource]?
        var groups: [Membership]?
        var forgotten: [String: Date]?
    }

    var profile = Profile()
    private let cloud: MemoryCloud
    private var tag: String?

    init(_ cloud: MemoryCloud) { self.cloud = cloud }

    func sync() async {
        let remote = try! await cloud.fetch()
        if let remote, remote.tag != tag { take(try! JSONDecoder().decode(Profile.self, from: remote.data)) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let mine = try! encoder.encode(profile)
        tag = remote?.data == mine ? remote?.tag : try! await cloud.save(mine, over: remote).tag
    }

    private func take(_ other: Profile) {
        profile.name = profile.name ?? other.name
        profile.ratings.merge(other.ratings) { mine, _ in mine }
        profile.reviews = (profile.reviews ?? [:]).merging(other.reviews ?? [:]) { mine, _ in mine }
        let listed = Set((profile.backlog ?? []).map(\.id))
        profile.backlog = (profile.backlog ?? []) + (other.backlog ?? []).filter { !listed.contains($0.id) }
        let gone = (profile.forgotten ?? [:]).merging(other.forgotten ?? [:]) { max($0, $1) }
        profile.forgotten = gone
        let sources = (profile.sources ?? []).filter { !Forgotten.covers($0, in: gone) }
        profile.sources = sources + (other.sources ?? []).filter { source in
            !Forgotten.covers(source, in: gone) && !sources.contains { $0.id == source.id || $0.isSameServer(as: source) }
        }
        let groups = profile.groups ?? []
        profile.groups = (groups + (other.groups ?? []).filter { group in !groups.contains { $0.id == group.id } })
            .filter { !Forgotten.covers($0, in: gone) }
    }
}
