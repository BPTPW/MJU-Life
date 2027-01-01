import Foundation

nonisolated extension Dictionary where Key == String, Value == Any {
    func object(_ key: String) -> JSONMap { self[key] as? JSONMap ?? [:] }
    func rows(_ key: String) -> [JSONMap] { self[key] as? [JSONMap] ?? [] }
}

nonisolated enum ParcelDecoder {
    static func cainiaoPage(_ data: JSONMap) -> (parcels: [Parcel], count: Int) {
        var parcels: [Parcel] = []
        var count = 0
        for station in data.rows("stationPackageAssembleList") {
            let meta = station.object("stationMessageDTO")
            let name = meta.text("stationName", "name")
            let groups = station.rows("groupList")
            let rows = groups.isEmpty
                ? [
                    "packageList",
                    "packages",
                    "pkgList",
                    "waybillList",
                    "cabinetPackages",
                    "packageDTOList",
                    "list",
                ]
                .lazy
                .map { station.rows($0) }
                .first { !$0.isEmpty } ?? []
                : groups.flatMap { $0.rows("certainPickupWaybillList") }
            count += rows.count
            for item in rows where ["", "3"].contains(item.text("status"))
                && item.text("signTime").isEmpty && item.flag("pickedWaybill") != true
            {
                let code = item.text("pickupCode")
                parcels.append(Parcel(
                    platform: .cainiao, code: code.contains("*") ? "" : code,
                    tracking: item.text("waybillNo", "mailNo"),
                    courier: courier(item.text("cpName", "upCpCode", "cpCode")),
                    station: name.isEmpty ? station.text("stationName") : name,
                    address: meta.text("stationAddress", "address"),
                    image: item.text("inStorePicUrl", "picUrl"), goods: item.text("goodsName"),
                    arrived: item.text("collectionTime")
                ))
            }
        }
        return (parcels, count)
    }

    static func duoduo(_ data: JSONMap) -> [Parcel] {
        func package(_ item: JSONMap, station: JSONMap) -> Parcel {
            let code = item.text("pick_code").replacingOccurrences(
                of: #"^取件码[\s:：]*"#, with: "", options: .regularExpression
            )
            var name = station.text("company_name", "station_name")
            if name.isEmpty {
                let desc = item.text("track_desc")
                if let range = desc.range(
                    of: #"(?<=到达\[)[^\]]+\][^，。\s]*"#,
                    options: .regularExpression
                ) {
                    name = desc[range].replacingOccurrences(of: "]", with: "")
                } else if desc.contains("驿站") || desc.contains("代收") || desc.contains("投递"),
                          let range = desc.range(of: #"(?<=【)[^】]+"#, options: .regularExpression)
                {
                    name = String(desc[range])
                }
            }
            return Parcel(
                platform: .duoduo, code: code, tracking: item.text("tracking_number"),
                courier: item.text("shipping_name"), station: name,
                address: station.text("address"),
                image: item.text("pic_url"), goods: item.text("goods_name"),
                arrived: item.text("operation_time")
            )
        }
        // 优先采用门店的正式名称，快递助手补充其他驿站和商品信息。
        let stations = data.rows("combine_list").flatMap { station in
            station.rows("combine_track_list").map { package($0, station: station) }
        }
        let assistant = data.rows("track_info_list").filter {
            $0.text("status_type") == "400" ||
                ($0.text("status_type").isEmpty && !$0.text("pick_code").isEmpty)
        }
        return stations + assistant.map { package($0, station: [:]) }
    }

    static func sf(_ rows: [JSONMap]) -> [Parcel] {
        rows.map { item in
            let cabinet = item.text("waitingPickType") == "1"
            return Parcel(
                platform: .sf, code: item.text("pickUpCode", "pickupCode"),
                tracking: item.text("billCode", "waybillNo"),
                courier: item.text("expressName", "companyName"),
                station: item.text("storeName") + (cabinet ? "（丰巢柜）" : ""),
                address: item.text("storeAddress"), image: item.text("picUrl")
            )
        }
    }

    static func ruyi(_ data: JSONMap) -> [Parcel] {
        data.rows("waitTakeOrderResponseList").flatMap { group in
            let rows = group["orderList"] as? [JSONMap] ?? [group]
            return rows.map { row in
                let item = row.merging(group) { value, _ in value }
                let carrier = item.text(
                    "expressName",
                    "companyName",
                    "cpName",
                    "cpCode",
                    "brandName"
                )
                return Parcel(
                    platform: .ruyi, code: item.text("pickupCode", "takeCode", "pickCode"),
                    tracking: item.text(
                        "waybillNo",
                        "mailNo",
                        "wayBillCode",
                        "expressNo",
                        "orderNo"
                    ),
                    courier: carrier.isEmpty ? "圆通速递" : courier(carrier),
                    station: item.text("stationName", "stationTitle", "station"),
                    address: item.text("stationAddress", "address"),
                    image: item.text("picUrl", "imageUrl", "goodsImage"),
                    goods: item.text("productName", "goodsName", "remark")
                )
            }
        }
    }

    private static func courier(_ code: String) -> String {
        ["ZTO": "中通快递", "YTO": "圆通速递", "STO": "申通快递", "SF": "顺丰速运",
         "YUNDA": "韵达快递", "YD": "韵达快递", "JT": "极兔速递", "JTSD": "极兔速递",
         "EMS": "邮政 EMS", "POSTB": "邮政快递包裹", "JD": "京东物流"][code.uppercased()] ?? code
    }
}
