#!/usr/bin/env bash
# Runs this repository's side of NEAR Signer against the app's signing core, near-signer-sim (from
# near-signer-ios), with no phone, camera or Bluetooth: the camera transfer through a pipe, and the
# executor's Bluetooth transport over TCP. Build the simulator first:
#
#   git clone https://github.com/near/near-signer-ios ../near-signer-ios
#   swift build --package-path ../near-signer-ios --product near-signer-sim
#
# NEAR_SIGNER_SIM names another binary.
set -euo pipefail
cd "$(dirname "$0")/.."

sim="${NEAR_SIGNER_SIM:-$PWD/../near-signer-ios/.build/debug/near-signer-sim}"
if [ ! -x "$sim" ]; then
    echo "$sim is not built: see the top of $0" >&2
    exit 1
fi
export NEAR_SIGNER_SIM="$sim"

# The BIP-39 test phrase's key, the simulator's default.
public_key=ed25519:EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz
session=(--session-id 0badcafe)
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "== camera transfer: a transfer, 30% of the codes lost and the rest reordered"
transfer_tx="DQAAAGFsaWNlLnRlc3RuZXQAxXHjPi42wsco1hfqd6iOIyDIaX6si0Y638ASi5aCXL8HAAAAAAAAAAsAAABib2IudGVzdG5ldDlKvrNecHYJ3o9ztj1DvRo3b/5nk1yqaJN90pvATmc8AQAAAAMAAIBxZDO2KaM9AQAAAAAA"
response="$(node near-signer-qr.mjs sign-tx --tx "$transfer_tx" --frames-out 400 --loss 0.3 --shuffle \
    "${session[@]}" --seed 7 | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --tx "$transfer_tx" --public-key "$public_key"

echo "== camera transfer: a public key, a message and a delegate action"
response="$(node near-signer-qr.mjs pubkey --frames-out 10 "${session[@]}" | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" | grep "\"publicKey\": \"$public_key\""
# borsh of a NEP-413 payload, and of a delegate action (NEP-366) that names the test phrase's key.
message="EwAAAFNpZ24gaW4gdG8gdGhlIHRlc3QJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQsAAABhcHAudGVzdG5ldAA="
response="$(node near-signer-qr.mjs sign-message --payload "$message" --frames-out 10 "${session[@]}" \
    | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --payload "$message" --public-key "$public_key" \
    | grep '"verified": true'
delegate="DQAAAGFsaWNlLnRlc3RuZXQLAAAAYm9iLnRlc3RuZXQBAAAAAwAAAKHtzM4bwtMAAAAAAAAHAAAAAAAAAOgDAAAAAAAAAMVx4z4uNsLHKNYX6neojiMgyGl+rItGOt/AEouWgly/"
response="$(node near-signer-qr.mjs sign-delegate --delegate "$delegate" --frames-out 10 "${session[@]}" \
    | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --delegate "$delegate" --public-key "$public_key" \
    | grep '"verified": true'

echo "== camera transfer: a 300 KB contract deployment, compressed, 20% lost"
deploy_tx="$work/deploy-tx.b64"
node scripts/make-deploy-tx.mjs > "$deploy_tx"
response="$(node near-signer-qr.mjs sign-tx --tx-file "$deploy_tx" --frames-out 3000 --loss 0.2 --shuffle \
    --fragment-size 800 "${session[@]}" --seed 7 | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --tx-file "$deploy_tx" --public-key "$public_key"

echo "== camera transfer: a quantum-safe account"
# The phrase's account 1 in the ML-DSA-65 tree (NEP-649) signs a transfer that names it. The answer
# is 3309 bytes: first as text, as pasting carries it, then as the loop of NSR1: codes a phone shows,
# read from its fourth code on. Node has no ML-DSA, so only the answer's type and shape are checked (verified: false);
# near-signer-connector-rs verifies the signature in its scripts/test-interop.sh.
pq_key="$("$sim" pubkey --key-type ml-dsa-65 2> /dev/null)"
pq_tx="$(node --input-type=module -e '
import { buildTransaction } from "./borsh.mjs";
const [key] = process.argv.slice(1);
const tx = buildTransaction({ signerId: "alice.testnet", publicKey: key, nonce: 7n, receiverId: "bob.testnet",
    blockHash: new Uint8Array(32).fill(9), actions: [{ type: "Transfer", params: { deposit: 10n ** 24n } }] });
process.stdout.write(Buffer.from(tx).toString("base64"));
' "$pq_key")"
response="$(node near-signer-qr.mjs sign-tx --tx "$pq_tx" --frames-out 400 --loss 0.3 --shuffle \
    "${session[@]}" --seed 7 | "$sim" optical --auto-approve)"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --tx "$pq_tx" --public-key "$pq_key" \
    | grep '"keyType": "ml-dsa-65"'
node near-signer-qr.mjs sign-tx --tx "$pq_tx" --frames-out 60 "${session[@]}" \
    | "$sim" optical --auto-approve --answer-frames > "$work/answer.txt"
response="$(tail -n +4 "$work/answer.txt" | node --input-type=module -e '
import fs from "node:fs";
import { ResponseReceiver } from "./optical.mjs";
const reader = new ResponseReceiver();
for (const code of fs.readFileSync(0, "utf8").trim().split("\n")) {
    const outcome = reader.receive(code);
    if (outcome.kind === "complete") {
        console.log(outcome.text);
        process.exit(outcome.total > 1 ? 0 : 1);
    }
}
process.exit(1);
')"
node near-signer-qr.mjs verify --response "$response" "${session[@]}" --tx "$pq_tx" --public-key "$pq_key" \
    | grep '"keyType": "ml-dsa-65"'

echo "== Bluetooth: the executor's transport against the simulator's Ledger BLE packets"
node --test test_ble.mjs
