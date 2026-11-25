// Server pin for the iOS leave fix (25 November 2026): (1) the iOS case of a claim secret
// SHARED by iCloud Keychain between a device still in H1 and the device that
// rebound for H2 — who gets next month's token; (2) a device in H1 whose
// stored household key is replaced by H2's key (one synced Keychain slot),
// driven through the reference sync client (the iOS SyncClient mirrors it).
import assert from "node:assert/strict";
import { test } from "node:test";

import { syncOnce } from "../../extension/dist/lib/sync/client.js";
import { generateRootSecret } from "../../extension/dist/lib/sync/crypto.js";
import { bumpRev, emptyHouseholdState, type HouseholdState } from "../../extension/dist/lib/household.js";
import { ClaimHandler } from "../../server/sync/dist/claim.js";
import { ClaimStore } from "../../server/sync/dist/claim-store.js";
import { SyncHandler, type SyncRequest, type SyncResponse } from "../../server/sync/dist/http.js";
import { SyncStore } from "../../server/sync/dist/store.js";
import { configFromEnv } from "../../server/sync/dist/config.js";
import { keygen } from "../../server/sync/dist/mint.js";

const SUB = "6f1c2a3b-1d2e-4f50-8a9b-0c1d2e3f4a5b";
function world() {
  const kp = keygen();
  const clock = { t: Date.parse("2026-11-10T12:00:00Z") };
  const base = configFromEnv({ SITR_POLAR_PRODUCTS: "prod_y=family:year" });
  const polar = (async () =>
    Response.json({ status: "active", product_id: "prod_y", recurring_interval: "year", current_period_end: "2027-06-01T00:00:00Z" })) as unknown as typeof fetch;
  const claimH = new ClaimHandler({ ...base, entitlementPrivKeyB64: kp.privateB64, polarAccessToken: "t", claimKey: Buffer.alloc(32, 4) }, () => clock.t, polar, {
    store: new ClaimStore(":memory:"),
  });
  const syncH = new SyncHandler(new SyncStore(":memory:"), { ...base, entitlementPubKeyB64: kp.publicB64 }, () => clock.t);
  const claim = async (s: number, replace = false) => {
    const r = await claimH.handle({
      method: "POST", path: "/v1/entitlement/claim", ip: "203.0.113.5", headers: {},
      body: new TextEncoder().encode(JSON.stringify({ source: "polar", credential: SUB, claim_secret: Buffer.alloc(32, s).toString("base64url"), replace })),
    });
    return { status: r.status, tok: (JSON.parse(new TextDecoder().decode(r.body)) as { token?: string }).token };
  };
  const fetchImpl = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const h = new Headers(init?.headers);
    const body = init?.body;
    const req: SyncRequest = {
      method: init?.method ?? "GET", path: new URL(String(input)).pathname, ip: "192.0.2.1",
      headers: {
        authorization: h.get("authorization") ?? undefined, "if-match": h.get("if-match") ?? undefined,
        "if-none-match": h.get("if-none-match") ?? undefined, "x-sitr-entitlement": h.get("x-sitr-entitlement") ?? undefined,
      },
      body: body == null ? new Uint8Array(0) : typeof body === "string" ? new TextEncoder().encode(body) : new Uint8Array(body as ArrayBuffer),
    };
    const res: SyncResponse = syncH.handle(req);
    return new Response(res.body.length > 0 ? (res.body as unknown as BodyInit) : null, { status: res.status, headers: res.headers });
  }) as typeof fetch;
  const deps = { fetch: fetchImpl, now: () => clock.t, baseUrl: "https://sync.test" };
  return { clock, claim, deps };
}

test("iOS shared claim secret: after the rebind, a device still in H1 that shares the NEW secret races H2 for each month's token", async () => {
  for (const firstWriter of ["H1", "H2"] as const) {
    const w = world();
    const r1 = generateRootSecret(), r2 = generateRootSecret();
    const t1 = await w.claim(1);
    const h1 = await syncOnce({ rootSecret: r1, local: emptyHouseholdState("ipad", 1), maxSeenRev: 0, deviceId: "ipad", entitlement: t1.tok }, w.deps);
    assert.equal(h1.status.state, "ok");
    const t2 = await w.claim(2, true); // rebind for H2 with secret 2 — which iCloud then syncs to the iPad
    const h2 = await syncOnce({ rootSecret: r2, local: emptyHouseholdState("iphone", 1), maxSeenRev: 0, deviceId: "iphone", entitlement: t2.tok }, w.deps);
    assert.equal(h2.status.state, "ok");
    w.clock.t = Date.parse("2026-11-26T09:00:00Z");
    const dec = (await w.claim(2)).tok; // the iPad (holding synced secret 2) and the iPhone get the SAME token
    assert.equal((await w.claim(2)).tok, dec);
    const write = (root: Uint8Array, local: HouseholdState, rev: number, dev: string) =>
      syncOnce({ rootSecret: root, local: bumpRev(local, dev, w.clock.t), maxSeenRev: rev, deviceId: dev, entitlement: dec, forceWrite: true }, w.deps);
    const a = firstWriter === "H1" ? await write(r1, h1.state, h1.maxSeenRev, "ipad") : await write(r2, h2.state, h2.maxSeenRev, "iphone");
    const b = firstWriter === "H1" ? await write(r2, h2.state, h2.maxSeenRev, "iphone") : await write(r1, h1.state, h1.maxSeenRev, "ipad");
    const winner = firstWriter;
    console.log(`first writer ${firstWriter}: ${firstWriter} E=${new Date(a.entExp!).toISOString().slice(0, 10)}, other E=${new Date(b.entExp!).toISOString().slice(0, 10)} -> ${winner} gets December`);
    assert.equal(a.entExp, Date.parse("2027-01-04"));
    assert.equal(b.entExp, Date.parse("2026-12-04"));
  }
});

test("one synced key slot: a device in H1 whose key is replaced by H2's key", async () => {
  // Case A: H1 has been used (rev ahead of new H2): rollback refusal, device stuck.
  // Case B: H1 young (rev not ahead): H1's local state merges INTO H2 and is pushed.
  for (const [h1Edits, offlineEdits] of [[5, 0], [0, 0], [0, 2]] as const) {
    const w = world();
    const r1 = generateRootSecret(), r2 = generateRootSecret();
    let h1Local: HouseholdState = { ...emptyHouseholdState("ipad", 1), blockDomains: ["h1-only.example"], devices: ["ipad"] };
    let o = await syncOnce({ rootSecret: r1, local: h1Local, maxSeenRev: 0, deviceId: "ipad", entitlement: (await w.claim(1)).tok }, w.deps);
    for (let i = 0; i < h1Edits; i++) {
      o = await syncOnce({ rootSecret: r1, local: bumpRev(o.state, "ipad", w.clock.t + i), maxSeenRev: o.maxSeenRev, deviceId: "ipad" }, w.deps);
    }
    h1Local = o.state;
    for (let i = 0; i < offlineEdits; i++) h1Local = bumpRev(h1Local, "ipad", w.clock.t + 100 + i); // edits not yet synced
    const h2 = await syncOnce(
      { rootSecret: r2, local: { ...emptyHouseholdState("iphone", 2), blockDomains: ["h2-only.example"], devices: ["iphone"] }, maxSeenRev: 0, deviceId: "iphone", entitlement: (await w.claim(2, true)).tok },
      w.deps,
    );
    // The iPad's next round: settings still say "household H1", the Keychain now returns r2.
    const ipad = await syncOnce({ rootSecret: r2, local: h1Local, maxSeenRev: o.maxSeenRev, deviceId: "ipad" }, w.deps);
    const after = await syncOnce({ rootSecret: r2, local: h2.state, maxSeenRev: h2.maxSeenRev, deviceId: "iphone" }, w.deps);
    console.log(
      `H1 local rev ${h1Local.rev} (maxSeen ${o.maxSeenRev}) vs H2 rev ${h2.state.rev}: iPad round -> ${ipad.status.state}` +
        `${ipad.status.error ? ` "${ipad.status.error}"` : ""}, iPad now holds ${JSON.stringify(ipad.state.blockDomains)}; H2 on the server blocks ${JSON.stringify(after.state.blockDomains)}, devices ${JSON.stringify(after.state.devices)}`,
    );
  }
});
