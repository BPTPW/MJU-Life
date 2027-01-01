import Foundation
@testable import MJU_Life
import Testing
import UIKit

struct ParcelTests {
    @Test func mergesOnlyByWaybillInPlatformOrder() {
        let duplicate = Parcel(platform: .sf, code: "888", tracking: "  ")
        let rows = Parcel.merged([
            Parcel(platform: .ruyi, code: "15", tracking: "YT1"),
            duplicate, Parcel(platform: .sf, code: "888"),
            Parcel(platform: .duoduo, code: "75", tracking: "YT2"),
            Parcel(platform: .duoduo, code: "12", tracking: "YT1", address: "南区", image: "photo"),
            Parcel(platform: .cainiao, code: "23", tracking: " yt1 ", station: "南门"),
            Parcel(platform: .ruyi, code: "23", tracking: "YT3"),
        ])
        #expect(rows.map(\.code) == ["23", "75", "888", "888", "23"])
        #expect(rows.first?.station == "南门")
        #expect(rows.first?.address == "南区")
        #expect(rows.first?.image == "photo")
        #expect(Set(rows.map(\.id)).count == 5)
    }
}

extension ParcelTests {
    @Test func excludesCollectedAndInTransitOrders() {
        let rows: [JSONMap] = [["status": "3", "signTime": "昨天"], ["pickedWaybill": true],
                               ["pickupCode": "A1", "upCpCode": "ZTO"], ["status": "4"]]
        let page = ParcelDecoder.cainiaoPage(["stationPackageAssembleList": [
            ["stationMessageDTO": ["stationName": "北门"], "groupList": [["certainPickupWaybillList": rows]]],
        ]])
        #expect(page.count == 4)
        #expect(page.parcels.map(\.code) == ["A1"])
        #expect(page.parcels.first?.station == "北门")
        #expect(page.parcels.first?.courier == "中通快递")

        let orders = ParcelDecoder.duoduo([
            "track_info_list": [["status_type": 500], ["status_type": 200],
                                ["status_type": 400, "tracking_number": "A", "goods_name": "书"]],
            "combine_list": [["company_name": "一区", "combine_track_list": [
                ["pick_code": "取件码 1-2-3", "tracking_number": "A"],
            ]]],
        ])
        let merged = Parcel.merged(orders)
        #expect(merged.map(\.code) == ["1-2-3"])
        #expect(merged.first?.goods == "书")
        #expect(merged.first?.station == "一区")
    }

    @Test func stationGroupsAndCabinets() {
        let ruyi = ParcelDecoder.ruyi(["waitTakeOrderResponseList": [
            ["stationName": "二区", "orderList": [["takeCode": "001"], ["pickCode": "002"]]],
            ["pickupCode": "003"],
        ], "takeOrderResponseList": [["takeCode": "004"]]])
        #expect(ruyi.map(\.code) == ["001", "002", "003"])
        #expect(ruyi.first?.station == "二区")
        let sf = ParcelDecoder.sf([["pickUpCode": "123"], ["pickUpCode": "123"]])
        #expect(Parcel.merged(sf).count == 2)
    }
}

@MainActor
extension ParcelTests {
    @Test func duoduoOfflineWebModule() async throws {
        let header = try await DuoduoClient().requestHeader(time: "1800000000000")
        #expect(header.count > 50)
    }
}

@MainActor
extension ParcelTests {
    @Test func bindingPersistsAndLastUnbindRemovesKeychainItem() async throws {
        let vault = KeychainStore(service: "parcel-tests-\(UUID())")
        let store = ParcelStore(vault: vault)
        let account = ParcelAccount(platform: .sf, number: "demo0000", token: "demo")
        try await store.update(.sf, account: account)
        let reopened = ParcelStore(vault: vault)
        await reopened.load()
        #expect(reopened.accounts[.sf]?.preview == "•••• 0000")
        try await reopened.update(.sf, account: nil)
        let data = try await vault.data(for: .parcels)
        #expect(data == nil)
    }
}

@MainActor
extension ParcelTests {
    @Test func identityPayloadFormats() throws {
        let qr = try ParcelIdentity(.qr, "DEMO1234").render()
        let bars = try ParcelIdentity(.barcode, "DEMO-1234-1234-5678").render()
        #expect(qr.size.width == qr.size.height)
        #expect(bars.size.width > bars.size.height)
        let png = try #require(bars.pngData())
        let original = try ParcelIdentity(.image, "data:image/png;base64," + png.base64EncodedString(),
                                          expires: nil)
        #expect(try original.render().size == bars.size)
        #expect(throws: ParcelFailure.self) { try ParcelIdentity(.qr, "") }
    }

    #if DEBUG
        @Test func exampleUnbindOnlyAffectsExample() async throws {
            let store = ParcelStore.example()
            try await store.update(.ruyi, account: nil)
            #expect(store.accounts.count == 3)
            #expect(store.parcels.map(\.platform) == [.cainiao, .duoduo, .sf])
            #expect(ParcelStore.example().parcels.count == 4)
        }
    #endif
}
