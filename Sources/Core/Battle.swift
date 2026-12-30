import Foundation

struct ArenaHero { let config: Int; let level: Int; let star: Int }
struct ArenaEnemy: Identifiable {
    let id: Int; let name: String; let avatar: Int; let level: Int; let rank: Int; let power: Int; let heroes: [ArenaHero]
    static func read(_ r: inout WireReader) throws -> Self {
        let id = try r.int(), name = try r.string(), avatar = try r.int(), level = try r.byte(), rank = try r.int(), power = try r.int()
        var heroes: [ArenaHero] = []
        for _ in 0..<(try r.count(max: 8)) { let config = try r.int(), level = try r.byte(), star = try r.int(); _ = try r.int(); heroes.append(ArenaHero(config: config, level: level, star: star)) }
        _ = try r.int(); _ = try r.int()
        guard id > 0, rank > 0 else { throw WireError.invalid("Đối thủ không hợp lệ.") }
        return Self(id: id, name: name, avatar: avatar, level: level, rank: rank, power: power, heroes: heroes)
    }
}
struct ArenaState {
    let rank: Int; let remaining: Int; let enemies: [ArenaEnemy]
    static func read(_ data: Data) throws -> Self {
        var r = WireReader(data); let rank = try r.int(); for _ in 0..<4 { _ = try r.int() }; let remaining = try r.int()
        guard (0...5).contains(remaining) else { throw WireError.invalid("Lượt đấu trường không hợp lệ.") }
        var enemies: [ArenaEnemy] = []; for _ in 0..<(try r.count(max: 100)) { enemies.append(try ArenaEnemy.read(&r)) }; try r.end()
        return Self(rank: rank, remaining: remaining, enemies: enemies)
    }
}
struct BattleHero {
    let config: Int; let level: Int; let hp: Int; let maxHP: Int; let star: Int
    static func read(_ r: inout WireReader) throws -> Self {
        let config = try r.int(), level = try r.byte(), hp = Int(try r.unsigned(4)), maxHP = Int(try r.unsigned(4)), pet = try r.int()
        if pet > 0 { for _ in 0..<(try r.count(max: 100)) { for _ in 0..<3 { _ = try r.int() }; _ = try r.bool() } }
        let star = try r.int()
        guard config > 0, maxHP > 0, hp <= maxHP else { throw WireError.invalid("Máu tướng trong trận không hợp lệ.") }
        return Self(config: config, level: level, hp: hp, maxHP: maxHP, star: star)
    }
}
struct PetBattleEffect { let id: Int; let kind: Int; let value: Int }
struct BattleTurn {
    let flags: Int; let valueMask: Int; let attackerValue: Int; let defenderValue: Int; let damage: Int; let effect: Int
    let attackerPet: [PetBattleEffect]; let defenderPet: [PetBattleEffect]
    // Original PVPFightScene tests bit 0 for the left attacker, bit 7 for defender death.
    var leftAttacks: Bool { flags & 1 != 0 }
    var defenderDies: Bool { flags & 128 != 0 }
    // Original virtual calls: skill 0x254, critical 0x24c, combo 0x248.
    var animationName: String {
        if flags & 2 != 0 { return "attack1" }
        if flags & 4 != 0 { return "skill" }
        if flags & 8 != 0 { return "baoji" }
        if flags & 16 != 0 { return "attack2" }
        return "attack1"
    }
    static func read(_ r: inout WireReader) throws -> Self {
        let flags = try r.byte(), mask = try r.byte()
        guard mask <= 3 else { throw WireError.invalid("Mốc chiến đấu khác phiên bản.") }
        let attacker = mask == 1 || mask == 3 ? Int(try r.unsigned(4)) : 0
        let defender = mask == 2 || mask == 3 ? Int(try r.unsigned(4)) : 0
        let damage = Int(try r.unsigned(4)), effect = try r.byte(), petMode = try r.byte()
        guard petMode <= 1 else { throw WireError.invalid("Hiệu ứng chiến đấu khác phiên bản.") }
        var left: [PetBattleEffect] = [], right: [PetBattleEffect] = []
        if petMode == 1 {
            _ = try r.short(); _ = try r.short()
            func effects(_ r: inout WireReader) throws -> [PetBattleEffect] {
                var result: [PetBattleEffect] = []
                for _ in 0..<(try r.count(max: 100)) { let id = try r.short(), kind = try r.byte(); let value = kind != 0 ? Int(try r.unsigned(4)) : 0; result.append(PetBattleEffect(id: id, kind: kind, value: value)) }
                return result
            }
            left = try effects(&r); right = try effects(&r)
        }
        return Self(flags: flags, valueMask: mask, attackerValue: attacker, defenderValue: defender, damage: damage, effect: effect, attackerPet: left, defenderPet: right)
    }
}
struct BattleReplay: Identifiable {
    let id = UUID(); let target: Int; let enemies: [BattleHero]; let turns: [BattleTurn]; let rewards: [Reward]; let won: Bool
    // Supports the ordinary arena variant emitted by native-pvp-worker.c. Other modes fail closed.
    static func read(_ data: Data) throws -> Self {
        var r = WireReader(data); let target = try r.int()
        var heroes: [BattleHero] = []; for _ in 0..<(try r.count(max: 8)) { heroes.append(try BattleHero.read(&r)) }
        for _ in 0..<(try r.count(max: 100)) { _ = try r.int() }
        var turns: [BattleTurn] = []; for _ in 0..<(try r.count(max: 5000)) { turns.append(try BattleTurn.read(&r)) }
        let rewards = try Reward.list(&r); _ = try Reward.list(&r)
        _ = try r.int(); let won = try r.bool(); let mode = try r.int()
        guard mode == 0 else { throw WireError.invalid("Kiểu trận này chưa hỗ trợ trên iOS.") }
        for _ in 0..<6 { _ = try r.int() }
        for _ in 0..<(try r.count(max: 1000)) { _ = try r.int(); _ = try r.int() }
        try r.end()
        guard target > 0, !heroes.isEmpty else { throw WireError.invalid("Trận không có đối thủ.") }
        return Self(target: target, enemies: heroes, turns: turns, rewards: rewards, won: won)
    }
}
