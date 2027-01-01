import Foundation
import Security

/// Wire format required by the school's CAS page. The password is sent only to CAS over TLS.
nonisolated enum CASPassword {
    static func encode(_ password: String, publicKey: JSONMap) throws -> String {
        guard !password.isEmpty, password.utf8.allSatisfy({ (32 ... 126).contains($0) }) else {
            throw CampusError.malformed("统一认证当前只支持可打印的英文字符、数字和符号。")
        }
        let invalid = CampusError.malformed("无法读取统一认证公钥，请稍后重试。")
        guard let modulus = bytes(publicKey.text("modulus")),
              let exponent = bytes(publicKey.text("exponent")),
              (64 ... 512).contains(modulus.count), exponent.count <= 8 else { throw invalid }
        let sequence = element(0x30, integer(modulus) + integer(exponent))
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        guard let key = SecKeyCreateWithData(
                  Data(sequence) as CFData,
                  attributes as CFDictionary,
                  nil
              ),
              SecKeyIsAlgorithmSupported(key, .encrypt, .rsaEncryptionRaw) else { throw invalid }

        // security.js reverses the input then packs each chunk low byte first.
        let size = SecKeyGetBlockSize(key)
        let chunkSize = 2 * ((size + 1) / 2 - 1)
        let input = Array(password.utf8.reversed())
        var blocks: [String] = []
        for index in stride(from: 0, to: input.count, by: chunkSize) {
            let chunk = input[index ..< min(index + chunkSize, input.count)]
            var buffer = Data(repeating: 0, count: size - chunk.count)
            buffer.append(contentsOf: chunk.reversed())
            guard let result = SecKeyCreateEncryptedData(
                key,
                .rsaEncryptionRaw,
                buffer as CFData,
                nil
            )
            else { throw invalid }
            let hex = (result as Data).map { String(format: "%02x", $0) }.joined()
            var encoded = hex[...]
            while encoded.count > 4 && encoded.hasPrefix("0000") {
                encoded = encoded.dropFirst(4)
            }
            blocks.append(String(encoded))
        }
        return blocks.joined(separator: " ")
    }

    private static func bytes(_ hex: String) -> [UInt8]? {
        guard !hex.isEmpty, hex.count <= 1026, hex.allSatisfy(\.isHexDigit) else { return nil }
        let string = (hex.count.isMultiple(of: 2) ? "" : "0") + hex
        var bytes: [UInt8] = []
        var index = string.startIndex
        while index < string.endIndex {
            let end = string.index(index, offsetBy: 2)
            guard let byte = UInt8(string[index ..< end], radix: 16) else { return nil }
            if byte != 0 || !bytes.isEmpty { bytes.append(byte) }
            index = end
        }
        return bytes.isEmpty ? nil : bytes
    }

    private static func integer(_ bytes: [UInt8]) -> [UInt8] {
        element(0x02, bytes[0] >= 128 ? [0] + bytes : bytes)
    }

    private static func element(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        let count = content.count
        let length: [UInt8]
        if count < 128 { length = [UInt8(count)] }
        else if count < 256 { length = [0x81, UInt8(count)] }
        else { length = [0x82, UInt8(count >> 8), UInt8(count & 0xFF)] }
        return [tag] + length + content
    }
}
