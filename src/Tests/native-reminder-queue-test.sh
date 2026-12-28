#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
sed -n '/^\/\/ MARK: - Latest notification batch queue$/,/^\/\/ MARK: - End notification batch queue$/p' App/AuraForge.swift
cat <<'SWIFT'
private func check() {
    var queue = ForgeLatestBatchQueue<String,[Int]>()
    precondition(queue.enqueue([1],for:"rest") == nil)
    precondition(queue.begin("rest") == [1])
    precondition(queue.enqueue([2],for:"rest") == nil)
    precondition(queue.begin("rest") == nil)
    precondition(queue.isSuperseded("rest"))
    precondition(queue.enqueue([],for:"rest") == [2])
    precondition(queue.begin("rest") == nil)
    precondition(queue.enqueue([9],for:"life") == nil)
    precondition(queue.begin("life") == [9])
    precondition(queue.complete("rest"))
    precondition(queue.begin("rest") == [])
    precondition(!queue.isSuperseded("rest"))
    precondition(!queue.complete("rest"))
    precondition(queue.begin("rest") == nil)
    precondition(!queue.complete("life"))
    print("PASS native reminder queue: start, coalescing, cancellation, independent scopes, superseded completion")
}
check()
SWIFT
} > "$work/main.swift"
swiftc "$work/main.swift" -o "$work/check"
"$work/check"
