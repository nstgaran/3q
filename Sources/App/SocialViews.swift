import SwiftUI

@MainActor struct RecruitView: View {
    @EnvironmentObject var store: GameStore
    @State private var confirmGold = false
    @State private var clock = Date()
    private func count(_ id: Int) -> Int { store.world?.items.filter { $0.config == id }.reduce(0) { $0 + $1.count } ?? 0 }
    private var freeAt: Date { Date(timeIntervalSince1970: TimeInterval((store.world?.recruit.lastPurple ?? 0) + 172800)) }
    var body: some View {
        List {
            Section("Lục · 1 bình rượu") {
                Text("Rượu hiện có: \(count(10))")
                Button("Chiêu mộ bằng rượu") { store.perform { try await store.recruit(type: 1, paid: false) } }.disabled(count(10) < 1)
            }
            Section("Lam · 50 điểm tình bạn") {
                Text("Điểm tình bạn: \(count(11))")
                Button("Chiêu mộ bằng điểm tình bạn") { store.perform { try await store.recruit(type: 2, paid: true) } }.disabled(count(11) < 50)
            }
            Section("Tím") {
                Button("Chiêu mộ miễn phí") { store.perform { try await store.recruit(type: 3, paid: false) } }.disabled(freeAt > clock)
                if freeAt > clock { Text("Hồi lượt miễn phí: \(freeAt.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundColor(.secondary) }
                Button("Chiêu mộ · 288 vàng") { confirmGold = true }.disabled((store.world?.gems ?? 0) < 288)
                Text("Lượt miễn phí hồi sau 48 giờ kể từ lần nhận trước.").font(.caption).foregroundColor(.secondary)
            }
        }.navigationTitle("Chiêu mộ").onAppear { clock = Date() }
        .confirmationDialog("Dùng 288 vàng để chiêu mộ?", isPresented: $confirmGold, titleVisibility: .visible) {
            Button("Chiêu mộ · 288 vàng") { store.perform { try await store.recruit(type: 3, paid: true) } }
        }
    }
}

@MainActor struct OwnedHeroView: View {
    @EnvironmentObject var store: GameStore
    let uid: UInt64
    private var hero: OwnedItem? { store.world?.items.first { $0.id == uid } }
    private var equipment: [OwnedItem] { store.world?.items.filter { $0.owner == uid && store.content?.item($0.config)?.type == 1 } ?? [] }
    var body: some View {
        List {
            if let hero {
                Section {
                    Text(store.content?.hero(hero.config)?.name ?? "Tướng").font(.title2.bold())
                    Text("Cấp \(hero.level) · \(hero.star) sao · Kinh nghiệm \(hero.exp)")
                }
                Section("Luyện tướng") {
                    ForEach([800, 801, 802], id: \.self) { tokenID in
                        let amount = store.world?.items.filter { $0.config == tokenID }.reduce(0) { $0 + $1.count } ?? 0
                        Button("Dùng 1 \(store.content?.itemName(tokenID) ?? "đạo cụ") · còn \(amount)") { store.perform { try await store.train(hero, tokenID: tokenID) } }.disabled(amount < 1)
                    }
                }
                Section("Trang bị đang mặc") {
                    ForEach(equipment) { item in NavigationLink(store.content?.itemName(item.config) ?? "Trang bị") { ItemDetailView(uid: item.id) } }
                    if equipment.isEmpty { Text("Chưa có trang bị.").foregroundColor(.secondary) }
                }
                Section("Trang bị có thể thay") {
                    ForEach((store.world?.items ?? []).filter { $0.owner != uid && store.content?.item($0.config)?.type == 1 }) { item in
                        Button("Mặc \(store.content?.itemName(item.config) ?? "trang bị") · cấp \(item.level)") { store.perform { try await store.equip(item, hero: hero) } }
                    }
                }
            } else { Text("Tướng không còn trong túi.") }
        }.navigationTitle("Luyện và trang bị")
    }
}

@MainActor struct ItemDetailView: View {
    @EnvironmentObject var store: GameStore
    let uid: UInt64
    @State private var confirmStrengthen = false
    private var item: OwnedItem? { store.world?.items.first { $0.id == uid } }
    var body: some View {
        List {
            if let item {
                let definition = store.content?.item(item.config)
                Section {
                    HStack { HeroArt(path: definition?.icon ?? "", size: 80); Text(definition?.name ?? "Vật phẩm").font(.title3.bold()) }
                    Text(definition?.info ?? "")
                    Text("Số lượng: \(item.count) · Cấp \(item.level)")
                }
                if definition?.type == 1 {
                    Section("Trang bị") {
                        if let owner = store.world?.items.first(where: { $0.id == item.owner }) { Text("Đang mặc: \(store.content?.hero(owner.config)?.name ?? "Tướng")"); Button("Tháo trang bị") { store.perform { try await store.unequip(item) } } }
                        else { Text("Chưa có tướng mặc.") }
                        if let cost = store.content?.upgradeCost(item) { Button("Cường hóa · \(cost) bạc") { confirmStrengthen = true }.disabled((store.world?.silver ?? 0) < cost) }
                    }
                }
            } else { Text("Vật phẩm không còn trong túi.") }
        }.navigationTitle("Vật phẩm")
        .confirmationDialog("Cường hóa có thể thất bại và vẫn tiêu hao bạc.", isPresented: $confirmStrengthen, titleVisibility: .visible) {
            if let item, let cost = store.content?.upgradeCost(item) { Button("Cường hóa · \(cost) bạc") { store.perform { try await store.strengthen(item) } } }
        }
    }
}

@MainActor struct AchievementView: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List {
            ForEach((store.world?.achievements ?? []).filter { !$0.taken }) { progress in
                if let definition = store.content?.catalog.achievements.first(where: { $0.id == progress.id }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(definition.title).font(.headline)
                        if definition.info != definition.title { Text(definition.info).font(.caption).foregroundColor(.secondary) }
                        Text("\(progress.count) / \(definition.required)").font(.caption)
                        Button("Nhận thưởng") { store.perform { try await store.claimAchievement(progress.id) } }.disabled(progress.count < definition.required)
                    }
                }
            }
            Button("Tải lại nhiệm vụ") { store.perform { try await store.refresh() } }
        }.navigationTitle("Nhiệm vụ")
    }
}

@MainActor struct RewardList: View {
    @EnvironmentObject var store: GameStore
    let rewards: [Reward]
    private func name(_ r: Reward) -> String {
        switch r.type { case 5: return store.content?.itemName(r.item) ?? "Vật phẩm"; case 2: return "Bạc"; case 6: return "Vàng"; case 1: return "Kinh nghiệm"; case 7: return "Thể lực"; case 8: return "Kinh nghiệm tướng"; default: return "Tài nguyên \(r.type)" }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rewards.enumerated()), id: \.offset) { _, reward in Text("\(name(reward)) × \(reward.count)").font(.caption).foregroundColor(.secondary) }
        }
    }
}

@MainActor struct EventView: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List {
            if let event = store.monthlyEvent {
                Section("Điểm danh tháng \(event.calendar.month)") {
                    Text("Đã điểm danh \(event.calendar.signedCount) ngày")
                    if let today = event.rewards.first(where: { $0.day == event.calendar.day }) { RewardList(rewards: today.rewards) }
                    Button(event.calendar.signedToday ? "Hôm nay đã nhận" : "Điểm danh ngày \(event.calendar.day)") { store.perform { try await store.signToday() } }.disabled(event.calendar.signedToday)
                    ForEach(1..<5) { box in
                        let claimed = event.calendar.boxes[box - 1] != 0
                        Button("Rương \(box * 7) ngày\(claimed ? " · Đã nhận" : "")") { store.perform { try await store.claimSignBox(box) } }.disabled(claimed || event.calendar.signedCount < box * 7)
                    }
                }
            }
            if let event = store.loginEvent {
                Section("Quà đăng nhập") {
                    ForEach(event.milestones) { milestone in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Mốc \(milestone.day)").font(.headline); RewardList(rewards: milestone.rewards)
                            if event.claims.contains(milestone.id) { Text("Đã nhận").font(.caption).foregroundColor(.secondary) }
                            else { Button("Nhận quà") { store.perform { try await store.claimLogin(milestone.id) } }.disabled(event.claimedToday || event.nextID != milestone.id) }
                        }
                    }
                }
            }
            Button("Tải lại sự kiện") { store.perform { try await store.loadEvents() } }
        }.navigationTitle("Điểm danh và quà")
        .task { if store.loginEvent == nil, !store.busy { store.perform { try await store.loadEvents() } } }
    }
}

@MainActor struct GuildView: View {
    @EnvironmentObject var store: GameStore
    @State private var name = ""
    @State private var flag = ""
    @State private var confirmCreate = false
    var body: some View {
        List {
            if let state = store.guild, state.guild.id > 0 {
                Section(state.guild.name) {
                    Text("Cờ \(state.guild.flag) · \(state.guild.members) thành viên")
                    Text("Trưởng bang: \(state.guild.leader)"); Text(state.notice)
                    Text("Cống hiến: \(state.contribution)")
                    NavigationLink("Cửa hàng bang") { GuildShopView() }
                }
                Section("Thành viên") {
                    ForEach(store.members) { member in HStack { Text(member.name); Spacer(); Text("Cấp \(member.level)").foregroundColor(.secondary) } }
                }
            } else if store.guild != nil {
                Section("Lập bang · 1.000 vàng") {
                    TextField("Tên bang (2–12 ký tự)", text: $name); TextField("Cờ (1 ký tự)", text: $flag)
                    Button("Lập bang") { confirmCreate = true }.disabled(name.count < 2 || name.count > 12 || flag.count != 1 || (store.world?.gems ?? 0) < 1000)
                }
                Section("Bang hội trong máy chủ") {
                    ForEach(store.guilds) { guild in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(guild.name).font(.headline); Text("\(guild.members) thành viên · Yêu cầu cấp \(guild.minimumLevel)").font(.caption).foregroundColor(.secondary)
                            Button(store.applications.contains(guild.id) ? "Đã gửi đơn" : guild.approval ? "Xin gia nhập" : "Gia nhập") { store.perform { try await store.joinGuild(guild.id) } }.disabled(store.applications.contains(guild.id) || (store.world?.level ?? 0) < guild.minimumLevel)
                        }
                    }
                    if store.guilds.isEmpty { Text("Chưa có bang hội.").foregroundColor(.secondary) }
                }
            }
            Button("Tải lại bang hội") { store.perform { try await store.loadGuild() } }
        }.navigationTitle("Bang hội")
        .task { if store.guild == nil, !store.busy { store.perform { try await store.loadGuild() } } }
        .confirmationDialog("Dùng 1.000 vàng để lập bang \(name)?", isPresented: $confirmCreate, titleVisibility: .visible) { Button("Lập bang · 1.000 vàng") { store.perform { try await store.createGuild(name: name, flag: flag) } } }
    }
}

@MainActor struct GuildShopView: View {
    @EnvironmentObject var store: GameStore
    @State private var selected: ShopOffer?
    @State private var confirmRefresh = false
    private var refreshCost: Int? { guard let shop = store.shop else { return nil }; return store.content?.catalog.shopRefreshCosts[String(shop.refreshCount + 1)] }
    var body: some View {
        List {
            if let shop = store.shop {
                Section { Text("Tiền bang: \(shop.coins) · May mắn: \(shop.luck)") }
                ForEach(shop.offers) { offer in
                    if let definition = store.content?.shopItem(offer.id) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { HeroArt(path: store.content?.item(definition.item)?.icon ?? "", size: 45); Text("\(store.content?.itemName(definition.item) ?? "Vật phẩm") × \(definition.count)") }
                            Button(offer.bought ? "Đã mua" : "Mua · \(definition.cost(discount: offer.discount)) \(definition.currencyName)") { selected = offer }.disabled(offer.bought)
                        }
                    }
                }
                if let cost = refreshCost { Button(cost == 0 ? "Làm mới miễn phí" : "Làm mới · \(cost) vàng") { confirmRefresh = true } }
                Button("Tải lại cửa hàng") { store.perform { try await store.loadGuild() } }
            }
        }.navigationTitle("Cửa hàng bang")
        .confirmationDialog("Xác nhận mua", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
            if let offer = selected, let definition = store.content?.shopItem(offer.id) {
                Button("Mua · \(definition.cost(discount: offer.discount)) \(definition.currencyName)") { selected = nil; store.perform { try await store.buy(offer) } }
            }
        }
        .confirmationDialog("Làm mới cửa hàng · \(refreshCost ?? 0) vàng", isPresented: $confirmRefresh, titleVisibility: .visible) { Button("Làm mới") { store.perform { try await store.refreshShop() } } }
    }
}
