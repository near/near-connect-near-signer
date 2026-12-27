# near-connect-near-signer

The near-connect executor for the NEAR Signer iPhone app, its camera page, and the camera transfer's
JavaScript codec, terminal command and browser page. README.md describes the behavior.

## Commands

- `npm run build` rebuilds `near-signer-qr-executor.js` and `near-signer-qr-camera.html`. Never edit
  them by hand; CI fails if they differ from a fresh build.
- `npm run lint`, `npm run format:check`, `npm test`.
- `npm run test:sim` runs both transports against `near-signer-sim` from near-signer-ios (a checkout
  next to this one, or `NEAR_SIGNER_SIM`).

## Rules

- The wire format is specified in near-signer-ios's README ("Camera transfer", "Protocol"). The Swift,
  JavaScript and Rust (near-signer-connector-rs) implementations must stay byte for byte compatible;
  that README's "Changing the format" gives the order of a change.
- near-signer-connector-rs's `scripts/test-interop.sh` uses `near-signer-qr.mjs`, `borsh.mjs` and
  `scripts/make-deploy-tx.mjs`, and near-signer-ios's CI runs `scripts/test-sim.sh`: keep their names
  and options, or change them there too. CI's `interop` job runs both tests.
- No runtime dependencies. `vendor/` is third-party code, unchanged.
- The bundle has one scope: modules lose their imports and exports, so top-level names must not clash
  (`scripts/build.mjs`).
- The executor's screens must fit near-connect's 417 × 556 pixel window.
- Never fill in what a dapp left out of a request; refuse it. Check every ed25519 signature.
- README.md describes the current behavior only, and the test counts it states.
