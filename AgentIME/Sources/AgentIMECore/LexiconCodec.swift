import Foundation
import Compression
import CryptoKit

/// Packed lexicon: LZFSE + AES-GCM. Plaintext TSV stays in repo; only `.lex` ships in app.
public enum LexiconCodec {
    public static let fileName = "words.lex"

    /// Obfuscation key (not perfect DRM — raises cost of casual copy).
    private static let keyMaterial: [UInt8] = [
        0x43, 0x6F, 0x64, 0x65, 0x49, 0x4D, 0x45, 0x2D, // CodeIME-
        0x6C, 0x65, 0x78, 0x2D, 0x76, 0x31, 0x2D, 0x6B, // lex-v1-k
        0x39, 0x71, 0x32, 0x77, 0x65, 0x38, 0x72, 0x74, // 9q2we8rt
        0x37, 0x79, 0x75, 0x31, 0x6F, 0x70, 0x33, 0x61, // 7yu1op3a
    ]

    public static func pack(tsvData: Data) throws -> Data {
        let compressed = try compress(tsvData)
        let key = SymmetricKey(data: Data(keyMaterial))
        let sealed = try AES.GCM.seal(compressed, using: key)
        guard let combined = sealed.combined else {
            throw CodecError.seal
        }
        // magic "CLEX" + version 1 + payload
        var out = Data("CLEX".utf8)
        out.append(1)
        out.append(combined)
        return out
    }

    public static func unpack(_ data: Data) throws -> Data {
        guard data.count > 5, String(data: data.prefix(4), encoding: .utf8) == "CLEX" else {
            throw CodecError.magic
        }
        let ver = data[4]
        guard ver == 1 else { throw CodecError.version }
        let payload = data.dropFirst(5)
        let key = SymmetricKey(data: Data(keyMaterial))
        let box = try AES.GCM.SealedBox(combined: payload)
        let compressed = try AES.GCM.open(box, using: key)
        return try decompress(compressed)
    }

    public enum CodecError: Error {
        case seal, magic, version, compress, decompress
    }

    private static func compress(_ data: Data) throws -> Data {
        let dstSize = data.count + 4096
        var dst = Data(count: dstSize)
        let written = dst.withUnsafeMutableBytes { dstPtr -> Int in
            data.withUnsafeBytes { srcPtr -> Int in
                guard let s = srcPtr.bindMemory(to: UInt8.self).baseAddress,
                      let d = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return -1 }
                return compression_encode_buffer(d, dstSize, s, data.count, nil, COMPRESSION_LZFSE)
            }
        }
        guard written > 0 else { throw CodecError.compress }
        return dst.prefix(written)
    }

    private static func decompress(_ data: Data) throws -> Data {
        // Grow buffer until fits (lexicon ~few MB uncompressed)
        var cap = max(data.count * 8, 1_000_000)
        for _ in 0..<6 {
            var dst = Data(count: cap)
            let written = dst.withUnsafeMutableBytes { dstPtr -> Int in
                data.withUnsafeBytes { srcPtr -> Int in
                    guard let s = srcPtr.bindMemory(to: UInt8.self).baseAddress,
                          let d = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return -1 }
                    return compression_decode_buffer(d, cap, s, data.count, nil, COMPRESSION_LZFSE)
                }
            }
            if written > 0 { return dst.prefix(written) }
            cap *= 2
        }
        throw CodecError.decompress
    }
}
