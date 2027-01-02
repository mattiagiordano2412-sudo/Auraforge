import Foundation
import CryptoKit

@main struct RuntimeUpdateChecks {
    static func reject(_ message:String,_ body:() throws -> Void) {
        do {try body();fatalError("Unexpected success: "+message)}
        catch {print("PASS: "+message)}
    }
    static func main() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("ForgeRuntime-"+UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let store=ForgeUpdateStore(folder:folder,key:nil,appBuild:82)
        var policy=ForgeRuntimePolicy.baseline
        policy.homeOrder=[.training,.energy,.actions,.balance]
        policy.headerSize=35;policy.calorieSize=43;policy.weightStep=1
        policy.autoAdvance=true;policy.recipeServings=3;policy.recipeStyle = .quick
        policy.photoAction="Foto pasto"
        let gif=Data(base64Encoded:"R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")!
        let asset=catalogue[0].asset
        let image=ForgeExerciseMedia(asset:asset,gif:gif)
        precondition(policy.valid && image.valid)
        func envelope(_ version:Int,_ value:ForgeRuntimePolicy?=nil,media:[ForgeExerciseMedia]?=nil,minimum:Int=82) throws -> Data {
            let payload=ForgeUpdatePayload(schema:2,catalogVersion:version,minimumAppBuild:minimum,latestAppBuild:minimum,foods:[],releaseNotes:"Runtime test",runtime:value ?? policy,media:media)
            let raw=try JSONEncoder().encode(payload)
            return try JSONEncoder().encode(ForgeProjectEnvelope(payload:raw,sha256:Data(SHA256.hash(data:raw))))
        }
        let one=try envelope(1,media:[image])
        reject("project feed cannot be imported as unsigned local file"){try store.install(one)}
        try store.install(one,fromProjectFeed:true)
        let installed=try store.installed()
        precondition(installed?.policy == policy && installed?.media?.first?.gif == gif)
        print("PASS: actual configurable ordering, labels, weight/rest workflow and GIF persisted")
        let bytes=try Data(contentsOf:store.current)
        var bad=policy;bad.homeOrder=[.energy,.energy,.training,.balance]
        reject("duplicate UI blocks"){try store.install(envelope(2,bad),fromProjectFeed:true)}
        bad=policy;bad.headerSize=500
        reject("unusable font size"){try store.install(envelope(2,bad),fromProjectFeed:true)}
        bad=policy;bad.weightStep=100
        reject("unsafe weight increment"){try store.install(envelope(2,bad),fromProjectFeed:true)}
        bad=policy;bad.photoAction="https://invalid.invalid"
        reject("URL supplied as label"){try store.install(envelope(2,bad),fromProjectFeed:true)}
        reject("unrecognized exercise asset"){try store.install(envelope(2,media:[.init(asset:"../../other",gif:gif)]),fromProjectFeed:true)}
        reject("invalid GIF bytes"){try store.install(envelope(2,media:[.init(asset:asset,gif:Data("bogus".utf8))]),fromProjectFeed:true)}
        reject("duplicate animation keys"){try store.install(envelope(2,media:[image,image]),fromProjectFeed:true)}
        reject("old package cannot overwrite installed version"){try store.install(one,fromProjectFeed:true)}
        reject("new native build required"){try store.install(envelope(2,minimum:83),fromProjectFeed:true)}
        let decoded=try JSONDecoder().decode(ForgeProjectEnvelope.self,from:one)
        let damaged=try JSONEncoder().encode(ForgeProjectEnvelope(payload:decoded.payload+Data([0]),sha256:decoded.sha256))
        reject("damaged feed envelope"){try store.install(damaged,fromProjectFeed:true)}
        let afterFailures=try Data(contentsOf:store.current);precondition(afterFailures == bytes)
        let two=try envelope(2,ForgeRuntimePolicy.baseline)
        try store.install(two,fromProjectFeed:true)
        let final=try store.installed()
        precondition(final?.catalogVersion == 2 && final?.policy == .baseline && final?.media == nil)
        print("PASS: invalid update preserved existing file; later complete snapshot applied")
        // Independent signer mode accepts only a valid Ed25519 signature, never the project digest.
        let key=Curve25519.Signing.PrivateKey()
        let signedStore=ForgeUpdateStore(folder:folder.appendingPathComponent("signed"),key:key.publicKey,appBuild:82)
        reject("signed channel rejects project digest"){try signedStore.install(one,fromProjectFeed:true)}
        let raw=decoded.payload
        let signed=try JSONEncoder().encode(ForgeUpdateEnvelope(payload:raw,signature:key.signature(for:raw)))
        try signedStore.install(signed)
        let signedPayload=try signedStore.installed()
        precondition(signedPayload?.policy == policy)
        print("PASS: Ed25519 mode also supports runtime policy and GIF")
    }
}
