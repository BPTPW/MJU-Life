import Foundation
import Testing
@testable import MJU_Life

struct ParcelTests {
    @Test func mergesOnlyByWaybillInPlatformOrder() {
        let duplicate = Parcel(platform: .sf, code: "888", tracking: "  ")
        let rows = Parcel.merged([
            Parcel(platform: .ruyi, code: "15", tracking: "YT1"),
            duplicate, Parcel(platform: .sf, code: "888"),
            Parcel(platform: .duoduo, code: "75", tracking: "YT2"),
            Parcel(platform: .duoduo, code: "12", tracking: "YT1", address: "南区", image: "photo"),
            Parcel(platform: .cainiao, code: "23", tracking: " yt1 ", station: "南门"),
            Parcel(platform: .ruyi, code: "23", tracking: "YT3")
        ])
        #expect(rows.map(\.code) == ["23", "75", "888", "888", "23"])
        #expect(rows.first?.station == "南门")
        #expect(rows.first?.address == "南区")
        #expect(rows.first?.image == "photo")
        #expect(Set(rows.map(\.id)).count == 5)
    }
}
