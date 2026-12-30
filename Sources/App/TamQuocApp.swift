import SwiftUI

@main @MainActor struct TamQuocApp: App {
    @StateObject private var store = GameStore()
    var body: some Scene { WindowGroup { GameRoot().environmentObject(store).preferredColorScheme(.dark) } }
}

@MainActor struct GameRoot: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationView {
            Group {
                if store.content == nil {
                    VStack(spacing: 16) {
                        Text("Không nạp được tài nguyên game").font(.headline)
                        Text(store.error ?? "Kiểm tra bộ tài nguyên được đóng kèm bản build.")
                            .multilineTextAlignment(.center)
                    }.padding()
                } else if store.world != nil {
                    OriginalCityView()
                } else {
                    OriginalEntryView()
                }
            }.navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .statusBarHidden(true)
        .accentColor(.yellow).disabled(store.busy)
        .overlay { if store.busy { ProgressView().padding(22).background(.regularMaterial).cornerRadius(16) } }
        .alert("Thông báo", isPresented: Binding(get: { store.error != nil || store.notice != nil }, set: { if !$0 { store.error = nil; store.notice = nil } })) {
            Button("Đóng") { store.error = nil; store.notice = nil }
        } message: { Text(store.error ?? store.notice ?? "") }
        .onChange(of: phase) { value in
            if value == .active, store.authenticated, store.world != nil, !store.busy { store.perform { try await store.refresh() } }
        }
    }
}

@MainActor struct HeroArt: View {
    @EnvironmentObject var store: GameStore
    let path: String; var size: CGFloat = 58
    var body: some View {
        Group { if let image = store.content?.image(path) { Image(uiImage: image).resizable().scaledToFit() } else { Image(systemName: "person.fill").resizable().scaledToFit().padding(14).foregroundColor(.secondary) } }
            .frame(width: size, height: size)
    }
}
@MainActor struct HomeView: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List {
            Section {
                Text("Tam Quốc Bùm Chíu").font(.title2.bold())
                Text("S1 · Phiên bản tài nguyên 1.1.10").foregroundColor(.secondary)
            }
            if let world = store.world {
                Section(store.roleName) {
                    Label("Cấp \(world.level) · Kinh nghiệm \(world.exp)", systemImage: "star.fill")
                    Label("Bạc: \(world.silver)", systemImage: "circle.fill")
                    Label("Vàng: \(world.gems)", systemImage: "diamond.fill")
                    Label("Thể lực: \(world.stamina)", systemImage: "bolt.fill")
                }
                Section("Đội hình") {
                    ForEach(world.items.filter { $0.position > 0 && store.content?.hero($0.config) != nil }.sorted { $0.position < $1.position }) { item in
                        if let hero = store.content?.hero(item.config) {
                            NavigationLink { HeroDetail(hero: hero) } label: {
                                HStack { HeroArt(path: hero.head); VStack(alignment: .leading) { Text(hero.name); Text("Vị trí \(item.position) · Cấp \(item.level)").font(.caption).foregroundColor(.secondary) } }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink("Chiêu mộ") { RecruitView() }
                    NavigationLink("Nhiệm vụ") { AchievementView() }
                    NavigationLink("Túi đồ") { InventoryView() }
                    NavigationLink("Điểm danh và quà đăng nhập") { EventView() }
                    NavigationLink("Bang hội") { GuildView() }
                    NavigationLink("Đấu trường") { ArenaView() }
                    Button("Đồng bộ tiến độ") { store.perform { try await store.refresh() } }
                }
            } else {
                Section { Text("Đăng nhập để xem nhân vật và tiến độ đã lưu."); NavigationLink("Đăng nhập") { AccountView() } }
            }
        }.navigationTitle("Thành")
    }
}
@MainActor struct HeroList: View {
    @EnvironmentObject var store: GameStore
    @State private var search = ""
    @State private var ownedOnly = false
    private var heroes: [HeroDefinition] {
        (store.content?.catalog.heroes ?? []).filter { h in
            (!ownedOnly || store.world?.items.contains(where: { $0.config == h.id }) == true) &&
            (search.isEmpty || h.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(search.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)) || String(h.id).contains(search))
        }
    }
    var body: some View {
        List {
            if store.world != nil { Toggle("Chỉ tướng sở hữu", isOn: $ownedOnly) }
            ForEach(heroes) { hero in
                NavigationLink { HeroDetail(hero: hero) } label: {
                    HStack { HeroArt(path: hero.head); VStack(alignment: .leading, spacing: 5) { Text(hero.name).font(.headline); Text("\(job(hero.job)) · \(quality(hero.quality))").font(.caption).foregroundColor(.secondary) } }
                }
            }
        }.navigationTitle("Tướng (\(heroes.count))").searchable(text: $search, prompt: "Tên hoặc mã tướng")
    }
}
@MainActor struct HeroDetail: View {
    @EnvironmentObject var store: GameStore
    let hero: HeroDefinition
    private var owned: [OwnedItem] { store.world?.items.filter { $0.config == hero.id } ?? [] }
    var body: some View {
        List {
            Section {
                HStack { Spacer(); HeroArt(path: hero.body, size: 240); Spacer() }
                Text(hero.name).font(.title2.bold()); Text("\(job(hero.job)) · \(quality(hero.quality))")
                Text("Kỹ năng: \(store.content?.catalog.skillNames[String(hero.skill)] ?? (hero.skill == 0 ? "—" : String(hero.skill)))")
            }
            ForEach(owned) { item in
                Section("Tướng sở hữu") {
                    Text("Cấp \(item.level) · \(item.star) sao · Kinh nghiệm \(item.exp)")
                    Text(item.position > 0 ? "Đang ở vị trí \(item.position)" : "Chưa vào đội hình")
                    Menu("Xếp đội hình") {
                        ForEach(store.availableSlots(for: item), id: \.self) { position in Button("Vị trí \(position)") { store.perform { try await store.useHero(item, position: position) } } }
                    }
                    NavigationLink("Luyện và trang bị") { OwnedHeroView(uid: item.id) }
                }
            }
            if owned.isEmpty { Section { Text("Chưa sở hữu tướng này.").foregroundColor(.secondary) } }
        }.navigationTitle(hero.name)
    }
}
@MainActor struct CampaignList: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List(store.content?.catalog.campaigns ?? []) { campaign in
            NavigationLink(campaign.title) {
                List(campaign.gates) { gate in
                    HStack { VStack(alignment: .leading) { Text(gate.title); Text("Thể lực: \(gate.cost)").font(.caption).foregroundColor(.secondary) }; Spacer(); Text(String(repeating: "★", count: max(0, min(3, store.world?.campaigns[campaign.id]?.stars[gate.id] ?? 0)))).foregroundColor(.yellow) }
                }.navigationTitle(campaign.title)
            }
        }.navigationTitle("Tiến độ ải")
    }
}
@MainActor struct MailList: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List {
            if store.world == nil { Text("Đăng nhập để đọc thư.") }
            else if store.world?.mail.isEmpty == true { Text("Không có thư mới.") }
            ForEach(store.world?.mail ?? []) { mail in
                NavigationLink(mail.title) {
                    List {
                        Section { Text(mail.body); Text("Từ: \(mail.sender)").foregroundColor(.secondary) }
                        ForEach(Array(mail.attachments.enumerated()), id: \.offset) { _, attachment in
                            Text("\(attachment.type == 1 ? "Vàng" : attachment.type == 2 ? "Bạc" : store.content?.itemName(attachment.item) ?? "Vật phẩm") × \(attachment.count)")
                        }
                        if !mail.attachments.isEmpty { Button("Nhận đính kèm") { store.perform { try await store.claim(mail) } } }
                    }.navigationTitle(mail.title)
                }
            }
        }.navigationTitle("Thư")
    }
}
@MainActor struct InventoryView: View {
    @EnvironmentObject var store: GameStore
    var body: some View {
        List((store.world?.items ?? []).filter { store.content?.hero($0.config) == nil }.sorted { $0.config < $1.config }) { item in
            NavigationLink { ItemDetailView(uid: item.id) } label: {
                HStack {
                    HeroArt(path: store.content?.item(item.config)?.icon ?? "", size: 45)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.content?.itemName(item.config) ?? "Vật phẩm")
                        Text("Số lượng: \(item.count) · Cấp \(item.level)").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }.navigationTitle("Túi đồ")
    }
}
@MainActor struct AccountView: View {
    @EnvironmentObject var store: GameStore
    @State private var username = ""
    @State private var password = ""
    @State private var newRoleName = ""
    var body: some View {
        Form {
            if !store.authenticated {
                Section("Tài khoản game") {
                    TextField("Tài khoản", text: $username).textInputAutocapitalization(.never).disableAutocorrection(true)
                    SecureField("Mật khẩu", text: $password)
                    Button("Đăng nhập") { signIn(false) }.disabled(username.isEmpty || password.isEmpty)
                    Button("Đăng ký") { signIn(true) }.disabled(username.isEmpty || password.isEmpty)
                }
            } else if store.roleID == 0 {
                Section("Tạo nhân vật") { TextField("Tên nhân vật", text: $newRoleName); Button("Vào thành") { store.perform { try await store.createRole(name: newRoleName) } }.disabled(newRoleName.isEmpty) }
            } else {
                Section { Text(store.roleName); Text("S2 - Tam Quốc Bùm Chíu"); Button("Đồng bộ tiến độ") { store.perform { try await store.refresh() } }; Button("Đăng xuất", role: .destructive) { store.logout() } }
            }
        }.navigationTitle("Tài khoản")
    }
    private func signIn(_ register: Bool) {
        let u = username, p = password
        store.perform { try await store.login(username: u, password: p, register: register); password = "" }
    }
}
private func job(_ n: Int) -> String { ["Cung thủ", "Pháp sư", "Quân sư", "Pháo thủ"].indices.contains(n) ? ["Cung thủ", "Pháp sư", "Quân sư", "Pháo thủ"][n] : "Tướng" }
private func quality(_ n: Int) -> String { [1: "Lục", 2: "Lam", 3: "Tím", 4: "Vàng", 5: "Thần", 6: "Đỏ", 7: "Đỏ +1", 8: "Đỏ +2"][n] ?? "Phẩm chất \(n)" }
