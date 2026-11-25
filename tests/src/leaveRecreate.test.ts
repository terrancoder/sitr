// Server pin for the iOS leave fix (25 November 2026): create →
// leave → create again, against the real claim handler (Apple source, test
// anchor, "Production" and "Sandbox" environments) and the real sync handler.
import assert from "node:assert/strict";
import { test } from "node:test";
import { X509Certificate, createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";

import { AppleVerifier, APPLE_INTERMEDIATE_OID, APPLE_LEAF_OID } from "../../server/sync/dist/apple.js";
import { ClaimHandler } from "../../server/sync/dist/claim.js";
import { ClaimStore } from "../../server/sync/dist/claim-store.js";
import { SyncHandler } from "../../server/sync/dist/http.js";
import { SyncStore } from "../../server/sync/dist/store.js";
import { configFromEnv } from "../../server/sync/dist/config.js";
import { keygen } from "../../server/sync/dist/mint.js";

const DAY = 86_400_000;
const T0 = Date.parse("2026-11-10T12:00:00Z");
const pem = (n: string): Buffer => readFileSync(new URL(`../fixtures/apple/${n}.pem`, import.meta.url));
const cert = (n: string) => new X509Certificate(pem(n));
const b64u = (o: unknown) => Buffer.from(JSON.stringify(o)).toString("base64url");
const ANCHOR = { rootFingerprint256: cert("root").fingerprint256, leafOid: APPLE_LEAF_OID, intermediateOid: APPLE_INTERMEDIATE_OID };
const BUNDLE = "com.example.sitr";

function receipt(environment: string): string {
  const h = b64u({ alg: "ES256", x5c: ["leaf", "inter", "root"].map((n) => cert(n).raw.toString("base64")) });
  const p = b64u({
    bundleId: BUNDLE, environment, productId: "com.example.family.year", originalTransactionId: "2000000123456789",
    transactionId: "2000000999", expiresDate: T0 + 400 * DAY, inAppOwnershipType: "PURCHASED", signedDate: T0,
  });
  const sig = sign("sha256", Buffer.from(`${h}.${p}`), { key: createPrivateKey(pem("leaf-key")), dsaEncoding: "ieee-p1363" });
  return `${h}.${p}.${sig.toString("base64url")}`;
}
const secret = (n: number) => Buffer.alloc(32, n).toString("base64url");
const payload = (t: string) => JSON.parse(Buffer.from(t.split(".")[1]!, "base64url").toString()) as Record<string, unknown>;
const iso = (ms: unknown) => (typeof ms === "number" ? new Date(ms).toISOString().slice(0, 10) : String(ms));

function world() {
  const kp = keygen();
  const clock = { t: T0 };
  const store = new ClaimStore(":memory:");
  const base = configFromEnv({ SITR_APPLE_BUNDLE_ID: BUNDLE, SITR_APPLE_PRODUCTS: "com.example.family.year=family:year" });
  const claimH = new ClaimHandler({ ...base, entitlementPrivKeyB64: kp.privateB64, claimKey: Buffer.alloc(32, 9) }, () => clock.t, fetch, {
    store,
    apple: new AppleVerifier(ANCHOR, new Set(["Production", "Sandbox"])),
  });
  const syncStore = new SyncStore(":memory:");
  const syncH = new SyncHandler(syncStore, { ...base, entitlementPubKeyB64: kp.publicB64 }, () => clock.t);
  const log: string[] = [];
  const claim = async (env: string, s: number, o: { replace?: boolean; current?: boolean } = {}) => {
    const r = await claimH.handle({
      method: "POST", path: "/v1/entitlement/claim", ip: "203.0.113.5", headers: {},
      body: new TextEncoder().encode(JSON.stringify({ source: "apple", credential: receipt(env), claim_secret: secret(s), ...o })),
    });
    const body = JSON.parse(new TextDecoder().decode(r.body)) as Record<string, unknown>;
    const tok = typeof body["token"] === "string" ? (body["token"] as string) : undefined;
    const p = tok ? payload(tok) : undefined;
    log.push(`${iso(clock.t)} claim ${env} secret=${s}${o.replace ? " replace" : ""}${o.current ? " current" : ""} -> ${r.status} ` +
      (p ? `jti=${p["jti"]} per=${iso(p["per"])} exp=${iso(p["exp"])}${p["test"] ? " test" : ""}` : JSON.stringify(body)));
    return { status: r.status, body, tok, jti: p?.["jti"] as string | undefined };
  };
  const etags = new Map<string, string>();
  const put = (hh: string, tok: string | undefined, create: boolean) => {
    const r = syncH.handle({
      method: "PUT", path: `/v1/blob/${hh.repeat(32).slice(0, 32)}`, ip: "192.0.2.1",
      headers: {
        authorization: `Bearer ${hh.repeat(64).slice(0, 64)}`,
        ...(create ? { "if-none-match": "*" } : { "if-match": etags.get(hh) }),
        ...(tok ? { "x-sitr-entitlement": tok } : {}),
      },
      body: new TextEncoder().encode(`household ${hh} ${clock.t}`),
    });
    const etag = r.headers["ETag"] ?? r.headers["etag"];
    if (etag) etags.set(hh, etag);
    const E = r.headers["X-Sitr-Entitlement-Expires"];
    const why = r.status >= 400 ? new TextDecoder().decode(r.body).split("\n")[0] : "";
    log.push(`${iso(clock.t)} ${create ? "create" : "write "} H${hh}${tok ? " +token" : ""} -> ${r.status} ${why}${E ? `E=${iso(Number(E))}` : ""}`);
    return { status: r.status, why, E: E ? Number(E) : undefined };
  };
  const rows = () => store.db.prepare("SELECT replaced_day, last_period_end FROM markers").all();
  return { clock, claim, put, log, rows, syncStore };
}

test("PRODUCTION: create → leave → create again, every variant", async () => {
  const w = world();
  const P = "Production";
  // Create H1 with claim secret 1.
  const c1 = await w.claim(P, 1);
  assert.equal(c1.status, 200);
  assert.equal(w.put("1", c1.tok, true).status, 201);

  // Variant 1, iOS today: claim state reset, claim secret kept.
  const c2 = await w.claim(P, 1);
  assert.equal(c2.tok, c1.tok); // byte-identical token
  assert.deepEqual(w.put("2", c2.tok, true), { status: 402, why: "token-used", E: undefined });
  const c2b = await w.claim(P, 1); // the app's one re-claim after a 402
  assert.equal(c2b.tok, c1.tok);
  assert.equal(w.put("2", c2b.tok, true).why, "token-used");
  // Same secret with replace: true: rule 2 (binder matches), replace ignored, same jti.
  const c2c = await w.claim(P, 1, { replace: true });
  assert.equal(c2c.tok, c1.tok);
  assert.equal(w.put("2", c2c.tok, true).why, "token-used");
  assert.equal((w.rows()[0] as { replaced_day: unknown }).replaced_day, null); // nothing used up

  // Variant 2: new claim secret, no replace.
  const c3 = await w.claim(P, 2);
  assert.deepEqual([c3.status, c3.body["error"]], [409, "bound-to-other-device"]);

  // Variant 3: new claim secret with replace: the rebind, a different jti.
  const c4 = await w.claim(P, 2, { replace: true });
  assert.equal(c4.status, 200);
  assert.notEqual(c4.jti, c1.jti);
  assert.equal(w.put("2", c4.tok, true).status, 201);

  // Variant 4: a second rebind within 180 days.
  const c5 = await w.claim(P, 3, { replace: true });
  assert.deepEqual([c5.status, c5.body["error"]], [409, "replacement-used"]);
  const today = Math.floor(T0 / DAY);
  assert.equal(c5.body["retry_after"], (today + 180) * DAY);

  // The old claim secret is now locked out; H1 still syncs until its E.
  assert.equal((await w.claim(P, 1)).body["error"], "bound-to-other-device");
  assert.equal(w.put("1", undefined, false).status, 200);

  // Next month's renewal (window): only the bound secret 2 gets it; one use only.
  w.clock.t = Date.parse("2026-11-26T09:00:00Z");
  const dec = await w.claim(P, 2);
  assert.equal(w.put("2", dec.tok, false).E, Date.parse("2027-01-04"));
  assert.equal(w.put("1", dec.tok, false).E, Date.parse("2026-12-04")); // counts as no token
  // H1 lapses on its E; H2 runs on.
  w.clock.t = Date.parse("2026-12-04T00:00:00Z");
  assert.deepEqual([w.put("1", undefined, false).status, w.put("1", undefined, false).why], [402, "lapsed"]);
  assert.equal(w.put("2", undefined, false).status, 200);

  // The rebind allowance returns exactly 180 days after the rebind day.
  // (Secret 2 keeps renewing monthly, so its binding is never stale; without
  // renewals it would be stale from 4 January and rule 1 would rebind freely.)
  w.clock.t = (today + 179) * DAY + 12 * 3_600_000;
  assert.equal((await w.claim(P, 2)).status, 200); // this month's renewal
  assert.equal((await w.claim(P, 3, { replace: true })).body["error"], "replacement-used");
  w.clock.t = (today + 180) * DAY;
  assert.equal((await w.claim(P, 3, { replace: true })).status, 200);
  console.log(w.log.join("\n"));
});

test("PRODUCTION: same claim secret, leave in the last 7 days → next month's token creates H2 with no rebind", async () => {
  const w = world();
  const c1 = await w.claim("Production", 1); // 10 Nov: November token
  assert.equal(w.put("1", c1.tok, true).status, 201);
  w.clock.t = Date.parse("2026-11-26T09:00:00Z");
  const c2 = await w.claim("Production", 1); // December token, early
  assert.notEqual(c2.jti, c1.jti);
  assert.equal(w.put("2", c2.tok, true).status, 201); // H2 E = 4 January, H1 E = 4 December
  console.log(w.log.join("\n"));
});

test("PRODUCTION: new claim secret without replace after the old binding is stale (H1 not renewed)", async () => {
  const w = world();
  const c1 = await w.claim("Production", 1);
  assert.equal(w.put("1", c1.tok, true).status, 201);
  w.clock.t = Date.parse("2026-12-03T23:00:00Z");
  assert.equal((await w.claim("Production", 2)).body["error"], "bound-to-other-device");
  w.clock.t = Date.parse("2026-12-04T00:00:00Z"); // last_period_end (1 Dec) + 3 days
  const c2 = await w.claim("Production", 2);
  assert.equal(c2.status, 200);
  assert.equal(w.put("2", c2.tok, true).status, 201);
  assert.equal((w.rows()[0] as { replaced_day: unknown }).replaced_day, null); // no rebind used
  console.log(w.log.join("\n"));
});

test("SANDBOX: create → leave → create again the same UTC day", async () => {
  const w = world();
  const S = "Sandbox";
  w.clock.t = Date.parse("2026-11-20T15:00:00Z");
  const c1 = await w.claim(S, 1);
  assert.equal(w.put("1", c1.tok, true).status, 201);
  // Same claim secret (iOS today): same token.
  const c2 = await w.claim(S, 1);
  assert.equal(c2.tok, c1.tok);
  assert.equal(w.put("2", c2.tok, true).why, "token-used");
  // replace changes nothing in Sandbox.
  const c3 = await w.claim(S, 1, { replace: true });
  assert.equal(c3.tok, c1.tok);
  assert.equal(w.put("2", c3.tok, true).why, "token-used");
  // A new claim secret: no binding, a different jti: H2 is created.
  const c4 = await w.claim(S, 2);
  assert.notEqual(c4.jti, c1.jti);
  assert.equal(w.put("2", c4.tok, true).status, 201);
  // ... and a third, with a third secret: no limit at all in Sandbox.
  const c5 = await w.claim(S, 3);
  assert.equal(w.put("3", c5.tok, true).status, 201);
  assert.deepEqual(w.rows(), []); // nothing stored
  // Same secret, next UTC day: a new day token, H4.
  w.clock.t = Date.parse("2026-11-21T00:00:01Z");
  const c6 = await w.claim(S, 1);
  assert.equal(w.put("4", c6.tok, true).status, 201);
  // Test households are deleted by the GC once test_delete_day < today.
  w.clock.t = Date.parse("2026-11-28T00:00:01Z");
  const removed = w.syncStore.gc(w.clock.t, 548 * DAY);
  console.log(w.log.join("\n") + `\n${iso(w.clock.t)} gc removed ${removed} households (H1..H3 from 20 Nov)`);
});
