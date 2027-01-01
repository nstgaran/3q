import Foundation

public struct OwnedItem: Identifiable, Equatable {
    public struct Refinement: Equatable { public let level: Int; public let exp: Int }
    public var id: UInt64; public var config: Int; public var owner: UInt64
    public var level: Int; public var count: Int; public var position: Int; public var exp: Int; public var star: Int
    public var treasureBuff: Int = 0
    public var refinements: [Refinement] = []
    public static func read(_ r: inout WireReader) throws -> Self {
        // 108-byte baseline, plus 8 bytes per TreasureClientData refinement pair.
        // The vector can be nonempty; consuming a fixed 108 bytes corrupts the next item.
        var v = WireReader(try r.take(40))
        let id = try v.long(), config = try v.int(), owner = try v.long(), level = try v.byte(), count = try v.int(), position = try v.byte(), exp = try v.int()
        _ = try v.byte(); _ = try v.int(); _ = try v.byte(); let star = try v.int()
        _ = try r.take(4)
        let treasureBuff = try r.int(), refinementCount = try r.count(max: 64)
        var refinements: [Refinement] = []
        for _ in 0..<refinementCount { refinements.append(Refinement(level: try r.int(), exp: try r.int())) }
        _ = try r.take(56)
        return Self(id: id, config: config, owner: owner, level: level, count: count, position: position, exp: exp, star: star, treasureBuff: treasureBuff, refinements: refinements)
    }
}
public struct MailAttachment { public let type: Int; public let count: Int; public let item: Int }
public struct GameMail: Identifiable {
    public let id: UInt64; public let title: String; public let body: String; public let sender: String; public let attachments: [MailAttachment]
    public static func read(_ r: inout WireReader) throws -> Self {
        let id = try r.long(); _ = try r.int(); _ = try r.int(); _ = try r.int()
        let title = try r.string(), body = try r.string(), sender = try r.string(); let n = try r.count(max: 100)
        var attachments: [MailAttachment] = []
        for _ in 0..<n { attachments.append(MailAttachment(type: try r.int(), count: try r.int(), item: try r.int())) }
        return Self(id: id, title: title, body: body, sender: sender, attachments: attachments)
    }
}
public struct CampaignProgress {
    public let id: Int; public let stars: [Int: Int]; public let eliteStars: [Int: Int]
    public static func read(id: Int, _ r: inout WireReader) throws -> Self {
        var stars: [Int: Int] = [:], elite: [Int: Int] = [:]
        let count = try r.count(max: 256); for _ in 0..<count { let gate = try r.byte(); stars[gate] = try r.byte() }
        let team = try r.count(max: 8); for _ in 0..<team { _ = try r.take(10) }
        let eliteCount = try r.count(max: 256); for _ in 0..<eliteCount { let gate = try r.byte(); elite[gate] = try r.byte() }
        let attempts = try r.count(max: 256); for _ in 0..<attempts { _ = try r.take(5) }
        let bonuses = try r.count(max: 256); for _ in 0..<bonuses { _ = try r.int(); _ = try r.bool() }
        for _ in 0..<2 { let entries = try r.count(max: 1000); for _ in 0..<entries { _ = try r.take(8) } }
        return Self(id: id, stars: stars, eliteStars: elite)
    }
}
public struct BaseField: Codable { public let offset: Int; public let bytes: Int; public let wire: Int }
public struct BaseSchema: Codable { public let bytes: Int; public let fields: [BaseField] }
public struct RecruitState { public let purpleCount: Int; public let lastPurple: Int; public let lastBlue: Int }
public struct Achievement: Identifiable { public let id: Int; public let count: Int; public let taken: Bool }
public struct GameWorld {
    public var level: Int; public var exp: Int; public var silver: Int; public var gems: Int; public var stamina: Int; public var guide: Int
    public var items: [OwnedItem]; public var mail: [GameMail]; public var campaigns: [Int: CampaignProgress]
    public var recruit: RecruitState; public var achievements: [Achievement]
    public static func read(_ payload: Data, schema: BaseSchema) throws -> Self {
        guard schema.bytes == 278, schema.fields.allSatisfy({ [1, 2, 4].contains($0.bytes) }) else { throw WireError.invalid("Sai cấu trúc dữ liệu 1.1.10.") }
        var r = WireReader(payload); let base = try r.take(schema.bytes)
        func value(_ offset: Int) throws -> Int {
            guard let f = schema.fields.first(where: { $0.offset == offset }), f.wire >= 0, f.wire + f.bytes <= base.count else { throw WireError.invalid("Thiếu trường thông tin nhân vật.") }
            var v = WireReader(Data(base[f.wire..<f.wire + f.bytes])); return Int(try v.unsigned(f.bytes))
        }
        var items: [OwnedItem] = [], mail: [GameMail] = [], campaigns: [Int: CampaignProgress] = [:]
        let ni = try r.count(max: 10000); for _ in 0..<ni { items.append(try OwnedItem.read(&r)) }
        let nm = try r.count(max: 1000); for _ in 0..<nm { mail.append(try GameMail.read(&r)) }
        let nc = try r.count(max: 1000); for _ in 0..<nc { let id = try r.short(); campaigns[id] = try CampaignProgress.read(id: id, &r) }
        // The current server derives chapter-star caches from the campaign map and emits an empty cache.
        guard try r.count(max: 0) == 0 else { throw WireError.invalid("Chưa hỗ trợ bộ đệm chương của phiên bản này.") }
        let na = try r.count(max: 10000); var achievements: [Achievement] = []
        for _ in 0..<na { let id = try r.short(); _ = try r.short(); achievements.append(Achievement(id: id, count: try r.int(), taken: try r.bool())) }
        _ = try r.take(8)
        let recruit = RecruitState(purpleCount: try r.int(), lastPurple: try r.int(), lastBlue: try r.int())
        // Remaining feature sections are retained by the server; this client does not rewrite them.
        return Self(level: try value(0), exp: try value(4), silver: try value(8), gems: try value(12), stamina: try value(20), guide: try value(68), items: items, mail: mail, campaigns: campaigns, recruit: recruit, achievements: achievements)
    }
    public mutating func applyValue(id: Int, value: Int) {
        switch id { case 0: level = value; case 1: exp = value; case 2: silver = value; case 3: gems = value; case 5: stamina = value; case 25: guide = value; default: break }
    }
}
