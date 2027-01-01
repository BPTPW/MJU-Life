import Foundation
import Observation

@MainActor @Observable
final class ParcelStore {
    private(set) var accounts: [ParcelPlatform: ParcelAccount] = [:]
    private(set) var parcels: [Parcel] = []
    private(set) var problems: [ParcelPlatform: String] = [:]
    private(set) var loaded = false
    private var refreshID: UUID?
    var refreshing: Bool { refreshID != nil }
    private(set) var needsRefresh = true
    private let vault: KeychainStore
    let ephemeral: Bool
    var storageError: String?

    init(ephemeral: Bool = false, vault: KeychainStore = .shared) {
        self.ephemeral = ephemeral
        self.vault = vault
    }

    func load() async {
        guard !loaded else { return }
        do {
            if !ephemeral, let data = try await vault.data(for: .parcels) {
                for account in try JSONDecoder().decode([ParcelAccount].self, from: data) {
                    accounts[account.platform] = account
                }
            }
            loaded = true
        } catch { storageError = "无法读取快递账号，请解锁设备后重试。" }
    }

    func update(_ platform: ParcelPlatform, account: ParcelAccount?) async throws {
        var next = accounts
        next[platform] = account
        if !ephemeral {
            if next.isEmpty {
                try await vault.remove(.parcels)
            } else {
                try await vault.save(JSONEncoder().encode(Array(next.values)), for: .parcels)
            }
        }
        accounts = next
        refreshID = nil
        problems[platform] = nil
        // 同一运单可能由多个账号补齐，换绑后不沿用合并过的个人信息。
        if ephemeral { parcels.removeAll { $0.platform == platform } }
        else { parcels.removeAll() }
        needsRefresh = true
    }

    func refresh(onEntry: Bool = false) async {
        guard !accounts.isEmpty, !ephemeral, !Task.isCancelled else { return }
        // 切回取件码时，上次离开列表取消的任务可能还没退出。
        guard onEntry ? needsRefresh : !refreshing else { return }
        let id = UUID()
        refreshID = id
        defer { if refreshID == id { refreshID = nil } }
        let snapshot = Array(accounts.values)
        await withTaskGroup(of: (ParcelPlatform, [Parcel], String?).self) { group in
            for account in snapshot {
                group.addTask {
                    do {
                        let items = try await Self.fetch(account)
                        return (account.platform, items, nil)
                    } catch {
                        return (account.platform, [], ParcelFailure.message(error))
                    }
                }
            }
            var rows: [Parcel] = []
            for await (platform, batch, error) in group {
                guard !Task.isCancelled, refreshID == id else {
                    group.cancelAll()
                    return
                }
                problems[platform] = error
                rows += batch
                parcels = Parcel.merged(rows)
            }
            if !Task.isCancelled, refreshID == id { needsRefresh = false }
        }
    }

    private static func fetch(_ account: ParcelAccount) async throws -> [Parcel] {
        switch account.platform {
        case .cainiao: try await ParcelClient().cainiaoList(account.token)
        case .duoduo: try await DuoduoClient().list(account.token)
        case .sf: try await ParcelClient().sfList(account.token)
        case .ruyi: try await ParcelClient().ruyiList(account.token)
        }
    }

    func identity(_ platform: ParcelPlatform) async throws -> ParcelIdentity {
        guard let account = accounts[platform] else { throw ParcelFailure.expired }
        #if DEBUG
            if ephemeral {
                return try ParcelIdentity(platform == .cainiao ? .qr : .barcode,
                                          "DEMO" +
                                              String(Int.random(in: 100_000_000 ... 999_999_999)))
            }
        #endif
        switch platform {
        case .cainiao: return try await ParcelClient().cainiaoIdentity(account.token)
        case .duoduo: return try await DuoduoClient().identity(account.token)
        case .sf: return try await ParcelClient().sfIdentity(account.token)
        case .ruyi: return try await ParcelClient().ruyiIdentity(account.token)
        }
    }
}

#if DEBUG
    extension ParcelStore {
        static func example() -> ParcelStore {
            let store = ParcelStore(ephemeral: true)
            store.loaded = true
            store.parcels = [
                Parcel(
                    platform: .cainiao,
                    code: "12-5-8306",
                    tracking: "DEMO0013806",
                    courier: "中通快递",
                    station: "闽江学院一区菜鸟驿站",
                    address: "学生公寓一区 2 号楼一层",
                    goods: "帆布单肩包",
                    arrived: "今天 10:28"
                ),
                Parcel(platform: .duoduo, code: "6-2-019", tracking: "DEMO0025019", courier: "极兔速递",
                       station: "闽江学院多多驿站", address: "学生公寓二区生活广场", arrived: "昨天 16:35"),
                Parcel(platform: .sf, code: "A-2068", courier: "顺丰速运",
                       station: "闽江学院驿收发", address: "校园服务中心"),
                Parcel(platform: .ruyi, code: "35-1-720", tracking: "DEMO0034720", courier: "圆通速递",
                       station: "闽江学院妈妈驿站", address: "学生公寓三区入口"),
            ]
            for (index, platform) in ParcelPlatform.allCases.enumerated() {
                store.accounts[platform] = ParcelAccount(
                    platform: platform,
                    number: "demo302\(index)",
                    token: ""
                )
            }
            return store
        }
    }
#endif
