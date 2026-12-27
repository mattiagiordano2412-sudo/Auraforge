#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
echo 'import Foundation'
sed -n '/^\/\/ MARK: - Local archive/,/^\/\/ MARK: - Device credentials/p' App/AuraForge.swift
cat <<'SWIFT'
private func check() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    var keys = [String:String]()
    let vault = ForgeVault(insert: { value in
        let key = ForgeVault.prefix + UUID().uuidString
        keys[key] = value
        return key
    }, lookup: {keys[$0]}, remove:{keys.removeValue(forKey:$0)})
    let store = ForgeArchive(directory:dir,vault:vault)
    let empty = try store.load()
    precondition(empty.0 == nil && empty.1 == nil)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let url = dir.appendingPathComponent("state.json")
    let fixture: [String:Any] = ["schema":1,"meals":[],"targets":[:],"settings":["apiKey":"fixture_only"],"workoutArchive":Array(1...500),"future":["opaque":7],"baseXp":1200]
    let json = try JSONSerialization.data(withJSONObject:fixture)
    try json.write(to:url)
    let upgrade = try store.load()
    let disk = try Data(contentsOf:url)
    precondition(!upgrade.0!.contains("fixture_only") && !String(decoding:disk,as:UTF8.self).contains("fixture_only"))
    let object = try JSONSerialization.jsonObject(with:disk) as! [String:Any]
    precondition((object["workoutArchive"] as? [Int])?.count == 500 && (object["future"] as? [String:Int])?["opaque"] == 7)
    precondition(keys.count == 1 && keys.values.first == "fixture_only")
    try store.saveState(json)
    precondition(keys.count == 1)
    let session = Data(#"{"ws":"rest","set":3}"#.utf8)
    try store.saveSession(session)
    do { try store.saveState(json,restore:true); fatalError("Overwrote active session") } catch {}
    let restart = ForgeArchive(directory:dir,vault:vault)
    let loaded = try restart.load()
    precondition(loaded.1! == String(decoding:session,as:UTF8.self))
    let safe = try Data(contentsOf:url)
    for bad in ["null","{}","{", #"{"schema":true,"meals":[],"targets":{}}"#, #"{"schema":1,"meals":[],"targets":{},"workoutArchive":"lost"}"#] {
        do { try restart.saveState(Data(bad.utf8)); fatalError("Accepted invalid state") } catch {}
        let after = try Data(contentsOf:url)
        precondition(after == safe)
    }
    try restart.saveSession(Data("null".utf8))
    try restart.saveState(Data(#"{"schema":1,"settings":{"apiKey":""},"meals":[],"targets":{},"workoutArchive":[]}"#.utf8),restore:true)
    let checkpoint = try Data(contentsOf:dir.appendingPathComponent("state-before-cloud-restore.json"))
    precondition(checkpoint == safe && keys.isEmpty)
    try Data("{".utf8).write(to:url)
    do { _ = try restart.load(); fatalError("Bad file treated as first launch") } catch {}
    print("PASS native archive: first launch, legacy upgrade, 500 workouts, secret migration, restart, corrupt data, active session, restore checkpoint")
}
try check()
SWIFT
} > "$work/main.swift"
swiftc "$work/main.swift" -o "$work/check"
"$work/check"
