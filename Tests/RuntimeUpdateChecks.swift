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
        let tinyMP4=Data(base64Encoded:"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")!
        let movie=ForgeExerciseVideo(asset:asset,mp4:tinyMP4)
        precondition(movie.valid)
        precondition(!ForgeExerciseVideo(asset:"../../other",mp4:tinyMP4).valid)
        precondition(!ForgeExerciseVideo(asset:asset,mp4:Data("bogus".utf8)).valid)
        let videoStore=ForgeUpdateStore(folder:folder.appendingPathComponent("video"),key:nil,appBuild:84)
        let videoPack=ForgeUpdatePayload(schema:3,catalogVersion:1,minimumAppBuild:84,latestAppBuild:84,foods:[],releaseNotes:"Video fixture",videos:[movie])
        let videoRaw=try JSONEncoder().encode(videoPack)
        let videoEnvelope=try JSONEncoder().encode(ForgeProjectEnvelope(payload:videoRaw,sha256:Data(SHA256.hash(data:videoRaw))))
        try videoStore.install(videoEnvelope,fromProjectFeed:true)
        let installedVideo=try videoStore.installed()
        precondition(installedVideo?.videos?.first?.mp4==tinyMP4)
        print("PASS: verified silent 50 fps MP4 is installed and persisted")
    }
}
