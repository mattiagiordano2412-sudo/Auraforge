import Foundation
import CryptoKit

@main struct UpdateChecks {
    static func reject(_ message: String, _ operation: () throws -> Void) {
        do { try operation(); fatalError("Unexpected success: " + message) }
        catch { print("PASS: " + message) }
    }
    static func main() throws {
        // Ephemeral private key, generated only in process, never written.
        let signer = Curve25519.Signing.PrivateKey()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AuraUpdateChecks-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ForgeUpdateStore(folder: folder, key: signer.publicKey, appBuild: 71)
        let validFood = ForgeUpdateFood(name: "Alimento fixture Aura numero uno", kcal: 120, protein: 4.4, carbs: 21.3, fat: 1.9)
        func signed(_ version: Int, entries: [ForgeUpdateFood] = [], minimum: Int = 71, latest: Int = 71) throws -> Data {
            let payload = ForgeUpdatePayload(schema: 1, catalogVersion: version, minimumAppBuild: minimum,
                                             latestAppBuild: latest, foods: entries, releaseNotes: "Test")
            let bytes = try JSONEncoder().encode(payload)
            let signature = try signer.signature(for: bytes)
            return try JSONEncoder().encode(ForgeUpdateEnvelope(payload: bytes, signature: signature))
        }
        let one = try signed(1, entries: [validFood])
        try store.install(one)
        let initial = try store.installed()
        let additions = try store.additions()
        precondition(initial?.catalogVersion == 1 && additions.first?.name == validFood.name)
        print("PASS: valid pack installation and verified reload")
        let oldBytes = try Data(contentsOf: store.current)
        let envelope = try JSONDecoder().decode(ForgeUpdateEnvelope.self, from: one)
        let changed = try signed(2)
        let newEnvelope = try JSONDecoder().decode(ForgeUpdateEnvelope.self, from: changed)
        let tampered = try JSONEncoder().encode(ForgeUpdateEnvelope(payload: newEnvelope.payload, signature: envelope.signature))
        reject("tampered signed bytes") { try store.install(tampered) }
        reject("duplicate version") { try store.install(one) }
        reject("invalid food macros") {
            try store.install(signed(2, entries: [.init(name: "Invalid", kcal: 10, protein: -5, carbs: 0, fat: 0)]))
        }
        reject("built-in food override with case variation") {
            try store.install(signed(2, entries: [.init(name: "RISO COTTO", kcal: 130, protein: 2, carbs: 27, fat: 0)]))
        }
        reject("duplicate names") { try store.install(signed(2, entries: [validFood, validFood])) }
        reject("minimum IPA version") { try store.install(signed(2, minimum: 72, latest: 72)) }
        reject("oversized envelope") { try store.install(Data(repeating: 0, count: ForgeUpdateStore.maxBytes + 1)) }
        let unchangedAfterFailures = try Data(contentsOf: store.current)
        precondition(unchangedAfterFailures == oldBytes)
        print("PASS: invalid updates retain the previous pack byte-for-byte")
        let two = try signed(2, entries: [], latest: 80)
        try store.install(two)
        let replacement = try store.installed()
        let empty = try store.additions()
        precondition(replacement?.catalogVersion == 2 && replacement?.latestAppBuild == 80 && empty.isEmpty)
        reject("previous version replay") { try store.install(one) }
        let wrongSigner = Curve25519.Signing.PrivateKey()
        let wrongStore = ForgeUpdateStore(folder: folder, key: wrongSigner.publicKey, appBuild: 71)
        reject("wrong pinned key") { _ = try wrongStore.verify(two) }
        let broken = Data("{ corrupted".utf8)
        try broken.write(to: store.current)
        reject("corrupt local pack") { _ = try store.additions() }
        reject("corrupt local version cannot silently reset replay guard") { try store.install(two) }
        let preserved = try Data(contentsOf: store.current)
        precondition(preserved == broken)
        let keyText = signer.publicKey.rawRepresentation.base64EncodedString()
        let config = try ForgeUpdateConfig.make(["AuraUpdatePublicKey": keyText])
        precondition(config.endpoint == nil)
        reject("non-HTTPS endpoint") {
            _ = try ForgeUpdateConfig.make(["AuraUpdatePublicKey": keyText, "AuraUpdateEndpoint": "http://example.invalid"])
        }
        reject("unconfigured signing key") { _ = try ForgeUpdateConfig.make([:]) }
        print("PASS: offline configuration and fail-closed key handling")
    }
}
