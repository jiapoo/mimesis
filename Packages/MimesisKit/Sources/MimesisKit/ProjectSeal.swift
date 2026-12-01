import CryptoKit
import Foundation

/// What a project keeps besides its videos (every edit, and a body found in 3D) is sealed: only
/// Mimesis can read it back. AES-GCM, with a key made inside the app (so a project opened by hand shows
/// nothing readable, and a changed file isn't read). Not a guarantee against someone who takes the app
/// itself apart: the key travels with it. The videos stay as they are; they're the user's own.
enum ProjectSeal {
    /// What a sealed file starts with.
    private static let mark = Data("MIMSEAL1".utf8)

    /// The key: worked out from pieces kept apart, never written whole.
    private static let key: SymmetricKey = {
        let a: [UInt8] = [0x4d, 0x9e, 0x21, 0xc7, 0x5a, 0x13, 0xe8, 0x70, 0x3b, 0xd4, 0x86, 0x0f, 0xa1, 0x62, 0x2c, 0xf9]
        let b: [UInt8] = [0x17, 0xb3, 0x58, 0xe2, 0x09, 0x6d, 0xc4, 0x91, 0x7e, 0x25, 0xfa, 0x4b, 0xd0, 0x38, 0x83, 0x5c]
        let secret = SymmetricKey(data: zip(a, b).map { $0 ^ $1 } + a.reversed())
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: Data("com.ljworkshop.mimesis".utf8),
                                       info: Data("project".utf8), outputByteCount: 32)
    }()

    static func seal(_ data: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key).combined else { throw CocoaError(.fileWriteUnknown) }
        return mark + combined
    }

    /// A sealed file's contents; a file from before projects were sealed (plain JSON) as it is.
    static func open(_ data: Data) -> Data? {
        guard data.starts(with: mark) else { return data }
        guard let box = try? AES.GCM.SealedBox(combined: data.dropFirst(mark.count)) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}
