import Foundation
import XCTest
@testable import TQCore

final class WireTests: XCTestCase {
    func testHeroEquipmentPreviewUsesSerializerFixture() throws {
        let schema = try JSONDecoder().decode(BaseSchema.self, from: fixture("base-schema.json"))
        let world = try GameWorld.read(fixture("hero-progression.bin"), schema: schema)
        XCTAssertEqual(world.items.count, 4)
        XCTAssertEqual(world.items[0].id, 9007199254740993)
        XCTAssertEqual(world.items[1].owner, world.items[0].id)
        XCTAssertEqual(world.items[1].config, 111000)
        XCTAssertEqual(world.items[2].config, 800)
        XCTAssertEqual(world.items[2].count, 8)
        XCTAssertEqual(world.items[3].config, world.items[0].config)
        XCTAssertNotEqual(world.items[3].id, world.items[0].id)
        XCTAssertEqual(world.mail.first?.title, "Thư Việt")
    }
    func testRefinedTreasureDoesNotShiftFollowingItemOrMail() throws {
        let original = try fixture("world110.bin")
        let itemStart = 278 + 4
        let plain = Data(original[itemStart..<itemStart + 108])
        var vector = WireWriter(); vector.int(4)
        for level in 1...4 { vector.int(level); vector.int(level * 7) }
        let refined = Data(plain.prefix(48)) + vector.data + Data(plain.suffix(56))
        var stream = WireReader(refined + plain)
        let first = try OwnedItem.read(&stream), second = try OwnedItem.read(&stream)
        try stream.end()
        XCTAssertEqual(first.refinements.map(\.level), [1,2,3,4])
        XCTAssertEqual(first.refinements.map(\.exp), [7,14,21,28])
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(second.refinements.count, 0)
        let schema = try JSONDecoder().decode(BaseSchema.self, from: fixture("base-schema.json"))
        let changed = Data(original.prefix(itemStart)) + refined + Data(original.dropFirst(itemStart + 108))
        let world = try GameWorld.read(changed, schema: schema)
        XCTAssertEqual(world.items.first?.refinements.count, 4)
        XCTAssertEqual(world.mail.first?.title, "Thư Việt")
        var truncated = WireReader(Data(refined.dropLast()))
        XCTAssertThrowsError(try OwnedItem.read(&truncated))
        var invalid = WireWriter(); invalid.int(-1)
        var malformed = WireReader(Data(plain.prefix(48)) + invalid.data + Data(plain.suffix(56)))
        XCTAssertThrowsError(try OwnedItem.read(&malformed))
    }
    func testOriginalNativeBattleTimeline() throws {
        let data = try fixture("battle-native.bin"), replay = try BattleReplay.read(data)
        XCTAssertEqual(replay.target, 7); XCTAssertTrue(replay.won)
        XCTAssertEqual(replay.enemies.count, 1); XCTAssertEqual(replay.enemies[0].config, 41004)
        XCTAssertEqual(replay.enemies[0].maxHP, 436); XCTAssertEqual(replay.turns.count, 1)
        XCTAssertTrue(replay.turns[0].leftAttacks); XCTAssertTrue(replay.turns[0].defenderDies)
        XCTAssertEqual(replay.turns[0].damage, 734); XCTAssertEqual(replay.turns[0].effect, 20)
        XCTAssertThrowsError(try BattleReplay.read(Data(data.dropLast())))
        var wrongMode = data; wrongMode[58] = 4
        XCTAssertThrowsError(try BattleReplay.read(wrongMode))
    }
    func testArenaUsesRealServerRosterLayout() throws {
        let data = try fixture("arena-list.bin"), arena = try ArenaState.read(data)
        XCTAssertEqual(arena.rank, 1); XCTAssertEqual(arena.remaining, 5); XCTAssertEqual(arena.enemies.count, 1)
        let peer = try XCTUnwrap(arena.enemies.first); XCTAssertEqual(peer.name, "DoiThuViet")
        XCTAssertEqual(peer.heroes.first?.config, 18005); XCTAssertEqual(peer.heroes.first?.level, 3)
        XCTAssertThrowsError(try ArenaState.read(Data(data.dropLast())))
    }
    private func fixture(_ file: String) throws -> Data { try Data(contentsOf: Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent(file)) }
    func testPacketMatchesActualBackendWriter() throws {
        var w = WireWriter(); w.string("Tướng Việt"); w.long(UInt64.max); w.int(-7); w.bool(true)
        XCTAssertEqual(w.data, try fixture("request-payload.bin"))
        XCTAssertEqual(try Wire.clientPacket(opcode: 2000006, payload: w.data, sequence: 0x0102030405060708), try fixture("request-frame.bin"))
    }
    func testFragmentedAndCoalescedTCPFrames() throws {
        let bytes = try fixture("server-frames.bin"); var decoder = FrameDecoder(); var frames: [WireFrame] = []
        for byte in bytes { frames += try decoder.push(Data([byte])) }
        XCTAssertEqual(frames.map(\.opcode), [1001, 5000001, 5000021]); XCTAssertEqual(frames[1].payload, try fixture("world110.bin"))
        var coalesced = FrameDecoder(); XCTAssertEqual(try coalesced.push(bytes).map(\.opcode), [1001, 5000001, 5000021])
    }
    func testBoundsAndMalformedValuesAreRejected() throws {
        var short = WireReader(Data([1])); XCTAssertThrowsError(try short.int())
        var boolean = WireReader(Data([2])); XCTAssertThrowsError(try boolean.bool())
        var count = WireReader(Data([255,255,255,255])); XCTAssertThrowsError(try count.count())
        var oversized = WireReader(Data(repeating: 0, count: 9)); XCTAssertThrowsError(try oversized.unsigned(9))
        var decoder = FrameDecoder(); XCTAssertThrowsError(try decoder.push(Data([255,255,255,127])))
        XCTAssertThrowsError(try Wire.clientPacket(opcode: 1, payload: Data(), sequence: 0))
    }
    func testWorldUsesNewSchemaMailAndSevenCampaignMaps() throws {
        let schema = try JSONDecoder().decode(BaseSchema.self, from: fixture("base-schema.json"))
        let world = try GameWorld.read(fixture("world110.bin"), schema: schema)
        XCTAssertEqual(world.level, 70); XCTAssertEqual(world.exp, 123); XCTAssertEqual(world.silver, 12345)
        XCTAssertEqual(world.gems, 91); XCTAssertEqual(world.stamina, 119); XCTAssertEqual(world.guide, 32)
        XCTAssertEqual(world.items.count, 1); XCTAssertEqual(world.items[0].id, 9007199254740993)
        XCTAssertEqual(world.items[0].config, 18005); XCTAssertEqual(world.items[0].exp, 170); XCTAssertEqual(world.items[0].star, 2)
        XCTAssertEqual(world.mail[0].title, "Thư Việt"); XCTAssertEqual(world.mail[0].attachments[1].type, 2)
        XCTAssertEqual(world.campaigns[1]?.stars[2], 2); XCTAssertEqual(world.campaigns[1]?.eliteStars[1], 1)
        XCTAssertEqual(world.recruit.purpleCount, 2); XCTAssertEqual(world.recruit.lastPurple, 1797251000)
        XCTAssertEqual(world.achievements.first?.id, 1000); XCTAssertEqual(world.achievements.first?.taken, false)
        let payload = try fixture("world110.bin")
        XCTAssertThrowsError(try GameWorld.read(Data(payload.prefix(290)), schema: schema))
    }
    func testLoginMilestoneAndDailyClaimUseOriginalServerWire() throws {
        let before = try LoginEvent.read(fixture("login-event-before.bin"))
        XCTAssertEqual(before.milestones.count, 15); XCTAssertEqual(before.nextID, 1); XCTAssertFalse(before.claimedToday)
        let reply = try LoginEvent.readClaim(fixture("login-event-claim.bin")); XCTAssertEqual(reply.status, 0)
        XCTAssertTrue(reply.rewards.contains { $0.type == 2 && $0.count == 610000 })
        let after = try LoginEvent.read(fixture("login-event-after.bin")); XCTAssertTrue(after.claimedToday); XCTAssertEqual(after.claims, [1]); XCTAssertEqual(after.nextID, 2)
    }
    func testMonthlyCalendarIncludesEveryDayAndFourBoxes() throws {
        let before = try MonthlyEvent.read(fixture("monthly-before.bin")); XCTAssertEqual(before.calendar.month, 12); XCTAssertEqual(before.calendar.day, 14)
        XCTAssertEqual(before.calendar.days.count, 31); XCTAssertEqual(before.calendar.boxes, [0,0,0,0]); XCTAssertFalse(before.calendar.signedToday)
        let claim = try MonthlyEvent.readClaim(fixture("monthly-claim.bin"), daily: true); XCTAssertEqual(claim.status, 0); XCTAssertEqual(claim.id, 14)
        let after = try MonthlyEvent.read(fixture("monthly-after.bin")); XCTAssertEqual(after.calendar.days[13], 1); XCTAssertEqual(after.calendar.signedCount, 1); XCTAssertTrue(after.calendar.signedToday)
        let truncated = try fixture("monthly-after.bin"); XCTAssertThrowsError(try MonthlyEvent.read(Data(truncated.dropLast())))
    }
    func testGuildIdentityMembershipAndShopPurchaseRemainAligned() throws {
        XCTAssertEqual(try GuildState.read(fixture("guild-none.bin")).guild.id, 0)
        let current = try GuildState.read(fixture("guild-current.bin")); XCTAssertEqual(current.guild.name, "BangViet"); XCTAssertEqual(current.guild.flag, "V"); XCTAssertEqual(current.job, 0)
        let list = try GuildState.readList(fixture("guild-list.bin")); XCTAssertEqual(list.guilds.count, 1); XCTAssertEqual(list.guilds[0].id, current.guild.id); XCTAssertTrue(list.applications.isEmpty)
        let members = try GuildMember.list(fixture("guild-members.bin")); XCTAssertEqual(members.count, 1); XCTAssertEqual(members[0].name, "NguoiViet")
        let before = try GuildShop.read(fixture("guild-shop-before.bin")), after = try GuildShop.read(fixture("guild-shop-after.bin"))
        XCTAssertEqual(before.offers.count, 6); XCTAssertFalse(before.offers[0].bought); XCTAssertTrue(after.offers[0].bought); XCTAssertLessThan(after.coins, before.coins)
        var corrupt = try fixture("guild-shop-before.bin"); corrupt[20] = 37
        XCTAssertThrowsError(try GuildShop.read(corrupt))
    }
}
