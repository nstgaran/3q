import Foundation

public struct Reward: Equatable {
    public let type: Int; public let item: Int; public let count: Int; public let level: Int; public let star: Int; public let uid: UInt64
    public static func read(_ r: inout WireReader) throws -> Self {
        Self(type: try r.byte(), item: try r.int(), count: try r.int(), level: try r.int(), star: try r.int(), uid: try r.long())
    }
    public static func list(_ r: inout WireReader) throws -> [Self] {
        let count = try r.count(max: 1000); return try (0..<count).map { _ in try Self.read(&r) }
    }
}
public struct LoginMilestone: Identifiable {
    public let id: Int; public let day: Int; public let rewards: [Reward]
}
public struct LoginEvent {
    public let milestones: [LoginMilestone]; public let claimedToday: Bool; public let claims: Set<Int>
    public var nextID: Int? { milestones.first { !claims.contains($0.id) }?.id }
    public static func read(_ payload: Data) throws -> Self {
        var r = WireReader(payload); _ = try r.int(); _ = try r.int(); let count = try r.count(max: 366)
        var milestones: [LoginMilestone] = []
        for _ in 0..<count { milestones.append(LoginMilestone(id: try r.int(), day: try r.int(), rewards: try Reward.list(&r))) }
        let today = try r.bool(); _ = try r.int(); let n = try r.count(max: 366); var claims: Set<Int> = []
        for _ in 0..<n { let id = try r.int(), status = try r.int(); if status != 0 { claims.insert(id) } }; try r.end()
        return Self(milestones: milestones, claimedToday: today, claims: claims)
    }
    public static func readClaim(_ payload: Data) throws -> (status: Int, rewards: [Reward]) {
        var r = WireReader(payload); let status = try r.int(), rewards = try Reward.list(&r); _ = try r.bool()
        let n = try r.count(max: 366); for _ in 0..<n { _ = try r.int(); _ = try r.int() }; try r.end(); return (status, rewards)
    }
}
public struct SignDay: Identifiable { public let id: Int; public let day: Int; public let month: Int; public let rewards: [Reward] }
public struct SignCalendar {
    public let day: Int; public let month: Int; public let signedCount: Int; public let signedToday: Bool; public let days: [Int]; public let boxes: [Int]
    public static func read(_ r: inout WireReader) throws -> Self {
        let day = try r.int(), month = try r.int(), count = try r.int(); for _ in 0..<3 { _ = try r.int() }
        let today = try r.bool(), n = try r.count(max: 31); var days: [Int] = []
        for _ in 0..<n { days.append(try r.int()) }
        let boxesCount = try r.count(max: 4); var boxes: [Int] = []; for _ in 0..<boxesCount { boxes.append(try r.int()) }
        guard (1...12).contains(month), (1...31).contains(day), day <= days.count, count >= 0, count <= days.count, boxes.count == 4 else { throw WireError.invalid("Lịch điểm danh không hợp lệ.") }
        return Self(day: day, month: month, signedCount: count, signedToday: today, days: days, boxes: boxes)
    }
}
public struct MonthlyEvent {
    public let rewards: [SignDay]; public var calendar: SignCalendar
    public static func read(_ payload: Data) throws -> Self {
        var r = WireReader(payload); let count = try r.count(max: 31); var rewards: [SignDay] = []
        for _ in 0..<count { let id = try r.int(), day = try r.int(), month = try r.int(), list = try Reward.list(&r); _ = try r.int(); rewards.append(SignDay(id: id, day: day, month: month, rewards: list)) }
        let boxes = try r.count(max: 4); for _ in 0..<boxes { _ = try r.int() }
        let calendar = try SignCalendar.read(&r); _ = try r.int(); try r.end(); return Self(rewards: rewards, calendar: calendar)
    }
    public static func readClaim(_ payload: Data, daily: Bool) throws -> (status: Int, id: Int, rewards: [Reward]) {
        var r = WireReader(payload); let status = try r.int(), id = try r.int(), rewards = try Reward.list(&r)
        if daily { for _ in 0..<4 { _ = try r.int() } }; try r.end(); return (status, id, rewards)
    }
}
public struct GuildSummary: Identifiable {
    public let id: UInt64; public let name: String; public let flag: String; public let exp: Int; public let members: Int
    public let minimumLevel: Int; public let approval: Bool; public let leaderID: Int; public let leader: String
    public static func read(_ r: inout WireReader) throws -> Self {
        let id = try r.long(), name = try r.string(), flag = try r.string(), exp = try r.int(); _ = try r.int(); _ = try r.int()
        let members = try r.int(), minimum = try r.int(), approval = try r.int(), leaderID = try r.int(), leader = try r.string(); _ = try r.string()
        return Self(id: id, name: name, flag: flag, exp: exp, members: members, minimumLevel: minimum, approval: approval != 0, leaderID: leaderID, leader: leader)
    }
}
public struct GuildState {
    public let guild: GuildSummary; public let notice: String; public let job: Int; public let contribution: Int
    public static func read(_ payload: Data) throws -> Self {
        var r = WireReader(payload); let guild = try GuildSummary.read(&r), notice = try r.string(), job = try r.int(), contribution = try r.int(); _ = try r.int()
        for _ in 0..<7 { _ = try r.bool() }; let n = try r.count(max: 1000); for _ in 0..<n { _ = try r.int() }; _ = try r.bool(); try r.end()
        return Self(guild: guild, notice: notice, job: job, contribution: contribution)
    }
    public static func readList(_ payload: Data) throws -> (guilds: [GuildSummary], applications: Set<UInt64>) {
        var r = WireReader(payload); let count = try r.count(max: 100); var guilds: [GuildSummary] = []
        for _ in 0..<count { guilds.append(try GuildSummary.read(&r)) }; let n = try r.count(max: 100); var applications: Set<UInt64> = []
        for _ in 0..<n { applications.insert(try r.long()) }; _ = try r.int(); try r.end(); return (guilds, applications)
    }
}
public struct GuildMember: Identifiable {
    public let id: Int; public let job: Int; public let contribution: Int; public let name: String; public let level: Int
    public static func list(_ payload: Data) throws -> [Self] {
        var r = WireReader(payload); let n = try r.count(max: 1000); var members: [Self] = []
        for _ in 0..<n {
            let id = try r.int(), job = try r.int(), contribution = try r.int(), name = try r.string(), level = try r.int()
            for _ in 0..<5 { _ = try r.int() }; let count = try r.count(max: 100); for _ in 0..<count { _ = try r.int() }; _ = try r.int()
            members.append(Self(id: id, job: job, contribution: contribution, name: name, level: level))
        }; try r.end(); return members
    }
}
public struct ShopOffer: Identifiable { public let id: Int; public let discount: Int; public let bought: Bool }
public struct GuildShop {
    public let coins: Int; public let refreshCount: Int; public let luck: Int; public let offers: [ShopOffer]
    public static func read(_ payload: Data) throws -> Self {
        var r = WireReader(payload); let coins = try r.int(), refresh = try r.int(), luck = try r.int(), n = try r.count(max: 6); var offers: [ShopOffer] = []
        for _ in 0..<n { let id = try r.int(), discount = try r.int(), bought = try r.int(); guard [10, 50, 80, 100].contains(discount) else { throw WireError.invalid("Giá cửa hàng không hợp lệ.") }; offers.append(ShopOffer(id: id, discount: discount, bought: bought != 0)) }
        try r.end(); return Self(coins: coins, refreshCount: refresh, luck: luck, offers: offers)
    }
}
