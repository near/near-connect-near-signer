# NEAR Signer for near-connect

The browser side of [NEAR Signer](https://github.com/near/near-signer-ios), an iPhone app that keeps
NEAR keys like a hardware wallet. This repository holds the wallet executor that
[near-connect](https://www.npmjs.com/package/@hot-labs/near-connect) dapps load, with the camera page it opens. A
request goes to the phone as QR codes on the screen, or over Bluetooth, and the phone's answer comes
back through the computer's camera, a photo, or typing.

The same codec also drives a terminal command and a standalone browser page. Nothing here has
runtime dependencies.

| Repository | What it is |
|---|---|
| [near-signer-ios](https://github.com/near/near-signer-ios) | the app, and the specification of both transports: "Camera transfer (QR codes)" and "Protocol" in its README |
| near-connect-near-signer | this one: near-connect, the browser page and the Node.js command |
| [near-signer-connector-rs](https://github.com/near/near-signer-connector-rs) | the camera transfer in Rust, for command-line tools such as near-cli-rs |

## Layout

```
near-signer-qr-executor.js   the executor near-connect loads (built, committed)
near-signer-qr-camera.html   the camera page it opens (built, committed)
executor/                    their sources: main.js, ble.js (Bluetooth), camera.html, camera.js
optical.mjs                  the camera transfer's codec: frames, fountain code, requests, answers
borsh.mjs, sha3.mjs          transactions, delegate actions, NEP-413 payloads, keys, account ids
qr.mjs, scan.mjs             drawing codes; reading them with a camera or from a photo
near-signer-qr.mjs           the terminal command
index.html                   the standalone page
dapp.html                    a test dapp that registers the executor
vendor/                      qrcode-generator (MIT) and jsQR (Apache-2.0), unchanged
scripts/                     build.mjs, test-sim.sh, make-deploy-tx.mjs
test_*.mjs, test-support/    tests that run in Node
browser-test/                tests that need a browser, run by hand
```

## Using the executor in a dapp

Serve `near-signer-qr-executor.js`, `near-signer-qr-camera.html` and `icon.svg` from one place, as
JavaScript and HTML with CORS headers (GitHub Pages does; GitHub's raw URLs serve the page as text).
The manifest to register is at the top of `executor/main.js`. A dapp built on near-connect also takes
it by hand: the wallet list's Settings (the gear), paste the manifest, Add.

The manifest's `permissions` need `storage`, `allowsOpen` with the camera page's URL, and `bluetooth`
(without it the browser refuses the device chooser, and the executor says so and offers the camera).

To try it here:

```bash
python3 -m http.server 8080
```

http://localhost:8080/dapp.html is a small dapp that registers the executor as a debug wallet, with a
message to sign, a transfer, and a contract deployment of 30, 120 or 300 KB as a delegate action that
is signed and returned but never sent. http://localhost:8080/ is the standalone page.

## How it behaves

**Accounts.** The connect screen offers Quantum-safe (ML-DSA-65, the default for a new connection; its
address starts with `0u`) and Classic (ed25519). The account number picks Account N on the phone by
writing its derivation path (`44'/397'/0'/0'/N'`), which Advanced shows and lets you replace. Both
types use the same path: the type chooses which of the phone's two keys at that path answers, and
every later request names its key's type (instruction bit `40`, P1 bit `40` over Bluetooth). The
account screen lists the accounts FastNEAR's index gives for the key, and the key's own account.

**The request.** The code's width sets the bytes per code, about 4 pixels a module: near-connect's
417 × 556 pixel window gives 500 bytes a code at 20 codes a second, up to 10 KB/s. A small request
gets a small still code. Contract code travels compressed.

**The answer.** near-connect runs the executor in a sandboxed iframe whose opaque origin gets no
camera from the browser. So the executor opens the camera page in a window of its own, through
`window.selector.open`, and near-connect relays what the page reads. On a phone or tablet the executor
takes a photo in place instead. The page reads codes with the browser's `BarcodeDetector` where that
knows QR codes (Chrome, Edge, Android) and with jsQR elsewhere (Safari, Firefox), at several
contrasts, since a webcam washes out a bright screen. A quantum-safe answer is a loop of codes, which
the page collects ("Reading the answer: 2 of 12"); a photo holds one of them at best and is turned
down. Typing or pasting the text under the code always works.

**Bluetooth.** With Web Bluetooth (Chrome, Edge) each request screen also offers "Use Bluetooth
instead": the request goes to the phone's Ledger Mode over the Ledger protocol. The link stays up for
the rest of the flow, and the next request starts the way the last one went.

**Checks.** The executor fills in nothing a dapp left out: a message without a 32-byte nonce or a
recipient, or an AddKey without a permission, is refused. It verifies every ed25519 signature with
WebCrypto and refuses to go on in a browser without it. WebCrypto has no ML-DSA-65, so the network
verifies those signatures.

**A new quantum-safe account.** Its account is a universal account (`0u…`), looked up before its first
transaction or delegate action. On mainnet, one that doesn't exist or isn't activated is created and
activated for free by the sponsor contract on `helper.trezu.near`
([near-account-sponsor](https://github.com/NEAR-DevHub/near-account-sponsor)):
`create_universal_account` with the account's key-only state init, signed with a public function-call
key that can call only that method, 30 TGas, no deposit. When the sponsor can't (testnet, its rate
limit, a network error), the executor asks for a first deposit, then has the phone sign the
activation ("Activate the account"). The app's request follows.

## Terminal

```bash
node near-signer-qr.mjs pubkey --key-type ml-dsa-65
node near-signer-qr.mjs sign-tx --tx "<base64 of an unsigned transaction>"
```

It shows the request as QR codes made of block characters and takes the phone's answer typed or
pasted. `sign-tx` and `sign-delegate` follow the type of the key the payload names; `--key-type` sets
it for the others (default ed25519). `sign-message`, `sign-delegate`, `verify` and `receive` are
described at the top of the file. The window's height sets the speed: from 50 bytes a code in 26 rows
to 1 200 in 68, with codes side by side where they fit. `NEAR_SIGNER_QR_FPS` (1–30) sets another rate.
An ML-DSA-65 signature is reported as `verified: false` with a note, as Node has no ML-DSA.

## Development

```bash
npm ci
npm run build          # after changing anything the executor or the camera page is made of
npm run lint
npm run format         # Prettier
npm test               # 22 unit tests of the codec
npm run test:sim       # both transports against near-signer-sim, the app's signing core
```

`test:sim` needs the simulator, built from a checkout of near-signer-ios next to this one
(`swift build --product near-signer-sim`), or named by `NEAR_SIGNER_SIM`. It pipes requests through it
with codes lost and reordered (every kind of request, a 300 KB deployment and a quantum-safe account
with its loop of answer codes among them) and runs the
Bluetooth transport's 5 tests over a fake `navigator.bluetooth`.

CI runs all of this, against near-signer-ios's `main`, and fails if the committed bundles differ from a
fresh build. It also runs near-signer-connector-rs's `scripts/test-interop.sh` on this code: that test
uses `near-signer-qr.mjs`, `borsh.mjs` and `scripts/make-deploy-tx.mjs`, and the other two repositories'
CI runs `scripts/test-sim.sh` or this command, so renaming any of them is a change in all three. `browser-test/` drives the pages, the dapp and the executor in a headless Chromium; it
isn't in CI, and `browser-test/lib.mjs` says how to run it.

The frames must stay byte for byte the same as the app's and near-signer-connector-rs's. A change of
the format starts in near-signer-ios, whose README specifies it and says in which order to change the
three ("Changing the format").

## License

MIT, see [LICENSE](LICENSE). `vendor/` has its own licenses. The NEAR logo belongs to its owner.
