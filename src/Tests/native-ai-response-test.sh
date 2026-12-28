#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{
echo 'import Foundation'
sed -n '/^\/\/ MARK: - AI response classification/,/^\/\/ MARK: - End AI response classification/p' App/AuraForge.swift
cat <<'SWIFT'
func fixture(_ value: String) -> Data { Data(value.utf8) }
func error(_ status: Int, _ body: String) -> [String:String] {
    forgeAIResponse(status: status, data: fixture(body))["error"] as! [String:String]
}
for message in [
    #"{"error":{"code":"context_length_exceeded","message":"fixture SECRET"}}"#,
    #"{"error":{"message":"Request exceeds maximum context tokens: fixture SECRET"}}"#,
    #"{"error":{"type":"context_length_exceeded"}}"#,
    #"{"error":{"message":"Request too large for context window"}}"#
] {
    let result = error(400, message)
    precondition(result["code"] == "context_length_exceeded")
    precondition(!result.description.contains("SECRET"))
}
precondition(error(401, #"{"error":{"code":"context_length_exceeded"}}"#)["code"] == nil)
precondition(error(400, #"{"error":{"code":"invalid_request_error","message":"fixture SECRET"}}"#)["code"] == nil)
precondition(!error(400, #"{"error":{"message":"fixture SECRET"}}"#).description.contains("SECRET"))
precondition(error(413, "not json")["code"] == "context_length_exceeded")
precondition(error(200, "not json")["code"] == nil)
let good = forgeAIResponse(status: 200, data: fixture(#"{"choices":[{"finish_reason":"stop","message":{"content":"OK"}}]}"#))
precondition(good["choices"] != nil)
print("NATIVE_AI_RESPONSE_OK capacity metadata, auth, invalid JSON, privacy and success")
SWIFT
} > "$work/test.swift"
swift "$work/test.swift"
