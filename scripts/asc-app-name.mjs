#!/usr/bin/env node
// asc-app-name.mjs: reads or sets the App Store Connect name of an app, the
// name TestFlight lists it by.
//
//   node scripts/asc-app-name.mjs show <bundle id>...
//   node scripts/asc-app-name.mjs set <bundle id>=<name>...
//   node scripts/asc-app-name.mjs --self-test
//
// The pairs are set in the order given. App Store Connect refuses a name
// another app of the account holds, so the app giving up a name comes
// first. Neb asked on 2026-12-28 for tech.abera.alarms to show as
// aberaTech in TestFlight, and for the old tech.abera.app record to become
// "aberaTech Old" to free the name. Only the app info in an editable state
// is changed. Nothing is deleted.
//
// The key comes from the environment: ASC_KEY_ID, ASC_ISSUER_ID and
// ASC_KEY_P8, as in asc-capabilities.mjs.

import { sign } from "node:crypto";

const API = "https://api.appstoreconnect.apple.com/v1";

/** The states in which App Store Connect takes a new app name. */
const EDITABLE = new Set(["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW"]);

/** The app whose bundle id is exactly `bundleId`. */
export function exactApp(page, bundleId) {
  return page.data.find((item) => item.attributes.bundleId === bundleId) ?? null;
}

/** The app info that takes a new name, or null when none does. */
export function editableInfo(page) {
  return page.data.find((item) => EDITABLE.has(item.attributes.appStoreState ?? item.attributes.state)) ?? null;
}

/** The localizations whose name differs from `name`. */
export function toRename(page, name) {
  return page.data.filter((item) => item.attributes.name !== name);
}

/** `bundle=name` pairs, in order. */
export function pairs(args) {
  return args.map((arg) => {
    const at = arg.indexOf("=");
    if (at < 1 || at === arg.length - 1) throw new Error(`not <bundle id>=<name>: ${arg}`);
    return [arg.slice(0, at), arg.slice(at + 1)];
  });
}

function token() {
  const { ASC_KEY_ID: kid, ASC_ISSUER_ID: iss, ASC_KEY_P8: p8 } = process.env;
  if (!kid || !iss || !p8) throw new Error("ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 are required");
  const part = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${part({ alg: "ES256", kid, typ: "JWT" })}.${part({ iss, iat: now, exp: now + 600, aud: "appstoreconnect-v1" })}`;
  const signature = sign("sha256", Buffer.from(unsigned), { key: p8, dsaEncoding: "ieee-p1363" });
  return `${unsigned}.${signature.toString("base64url")}`;
}

async function call(method, path, body) {
  const response = await fetch(`${API}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) throw new Error(`${method} ${path.split("?")[0]}: ${response.status} ${await response.text()}`);
  return response.status === 204 ? null : response.json();
}

async function app(bundleId) {
  const found = exactApp(await call("GET", `/apps?filter[bundleId]=${encodeURIComponent(bundleId)}&limit=200`), bundleId);
  if (!found) throw new Error(`no app ${bundleId}`);
  return found;
}

async function show(bundleId) {
  const { id, attributes } = await app(bundleId);
  const infos = await call("GET", `/apps/${id}/appInfos`);
  for (const info of infos.data) {
    const state = info.attributes.appStoreState ?? info.attributes.state;
    const locs = await call("GET", `/appInfos/${info.id}/appInfoLocalizations`);
    for (const loc of locs.data) console.log(`${bundleId}: app ${id} "${attributes.name}", info ${state}, ${loc.attributes.locale} "${loc.attributes.name}"`);
  }
}

async function set(bundleId, name) {
  const { id } = await app(bundleId);
  const info = editableInfo(await call("GET", `/apps/${id}/appInfos`));
  if (!info) throw new Error(`${bundleId}: no app info in an editable state`);
  const locs = await call("GET", `/appInfos/${info.id}/appInfoLocalizations`);
  for (const loc of toRename(locs, name)) {
    await call("PATCH", `/appInfoLocalizations/${loc.id}`, {
      data: { type: "appInfoLocalizations", id: loc.id, attributes: { name } },
    });
    console.log(`${bundleId}: ${loc.attributes.locale} "${loc.attributes.name}" -> "${name}"`);
  }
  await show(bundleId);
}

function selfTest() {
  const apps = { data: [{ id: "1", attributes: { bundleId: "tech.abera.alarms.widget" } }, { id: "2", attributes: { bundleId: "tech.abera.alarms" } }] };
  const infos = { data: [{ id: "i1", attributes: { appStoreState: "READY_FOR_SALE" } }, { id: "i2", attributes: { state: "PREPARE_FOR_SUBMISSION" } }] };
  const locs = { data: [{ id: "l1", attributes: { locale: "en-US", name: "Abera Alarms" } }, { id: "l2", attributes: { locale: "en-GB", name: "aberaTech" } }] };
  let thrown = "";
  try {
    pairs(["tech.abera.app"]);
  } catch (error) {
    thrown = error.message;
  }
  const cases = [
    ["the exact app, not a longer bundle id", exactApp(apps, "tech.abera.alarms")?.id, "2"],
    ["no app for an unknown bundle id", exactApp(apps, "tech.abera.other"), null],
    ["the editable app info, under either state key", editableInfo(infos)?.id, "i2"],
    ["no editable app info", editableInfo({ data: [infos.data[0]] }), null],
    ["only names that differ are changed", toRename(locs, "aberaTech").map((l) => l.id).join(), "l1"],
    ["pairs keep their order and a name with spaces", JSON.stringify(pairs(["tech.abera.app=aberaTech Old", "tech.abera.alarms=aberaTech"])), '[["tech.abera.app","aberaTech Old"],["tech.abera.alarms","aberaTech"]]'],
    ["a pair with no name is refused", thrown, "not <bundle id>=<name>: tech.abera.app"],
  ];
  let failed = false;
  for (const [name, got, want] of cases) {
    const ok = got === want;
    failed ||= !ok;
    console.log(`self-test: ${ok ? "ok" : "FAIL"}: ${name}: ${got}${ok ? "" : ` (want ${want})`}`);
  }
  if (failed) process.exit(1);
}

const [command, ...args] = process.argv.slice(2);
try {
  if (command === "--self-test") selfTest();
  else if (command === "show" && args.length) for (const bundleId of args) await show(bundleId);
  else if (command === "set" && args.length) for (const [bundleId, name] of pairs(args)) await set(bundleId, name);
  else {
    console.error("usage: asc-app-name.mjs show <bundle id>... | set <bundle id>=<name>... | --self-test");
    process.exit(2);
  }
} catch (error) {
  console.error(`error: ${error.message}`);
  process.exit(1);
}
