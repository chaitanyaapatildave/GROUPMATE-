// Milestone 1.1 step 5: Phase 1 Firestore rules
// (docs/phase-1.1/02-firestore-storage-rules.md §1.1, §2; SECURITY.md §4; ADR 0003).
//
// Every test name starts with "allow:" or "deny:". Allow tests use assertSucceeds and,
// for single documents, also check the document exists. Deny tests use assertFails,
// which passes only on a permission-denied error, never on any other failure.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  updateDoc,
  where,
  type Firestore,
  type Query,
} from "firebase/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const PROJECT_ID = "demo-groupmate";
const RULES_PATH = fileURLToPath(new URL("../../firestore.rules", import.meta.url));

// ---------------------------------------------------------------------------
// Personas (synthetic uids only)
// ---------------------------------------------------------------------------
// owen/adam/mia: OWNER/ADMIN/MEMBER of g1.          otto: OWNER of g2 only.
// nina: signed in, has a profile, member of nothing. olga: signed in, still ONBOARDING (no profile).
// rex: removed from g1 (member doc REMOVED, uid gone from memberRoles and memberUids).
// gus: GUEST role on g1, signed in with Anonymous Auth, the only documented guest identity
//   (SECURITY.md §2). Guests do not exist until Phase 2 and get no access in Phase 1.
// gina: GUEST role on g1 but signed in with a non-anonymous provider. No documented flow
//   creates this; it is tested so that guests are denied whatever their sign-in provider.
// anon: anonymous user with no group role.
// Guests appear on the group only in memberRoles and guestAccess, never in memberUids
// (ADR 0007): memberUids = the OWNER/ADMIN/MEMBER uids of memberRoles.
const G1_MEMBERS = ["owen", "adam", "mia"] as const;
const G1_OUTSIDERS = ["unauthenticated", "anon", "olga", "nina", "rex", "gus", "gina", "otto"] as const;
const PROFILE_UIDS = ["owen", "adam", "mia", "otto", "nina", "rex", "gina"];
const ANONYMOUS_UIDS = new Set(["gus", "anon"]);

// ---------------------------------------------------------------------------
// Seed data
// ---------------------------------------------------------------------------
const GROUP_SUBDOCS = (g: string) => [
  `groups/${g}/members/m1`,
  `groups/${g}/expenses/e1`,
  `groups/${g}/expenses/e1/revisions/1`,
  `groups/${g}/ledger_entries/le1`,
  `groups/${g}/settlements/s1`,
  `groups/${g}/settlements/s1/events/ev1`,
  `groups/${g}/activity_logs/a1`,
];
const GROUP_SUBCOLLECTIONS = (g: string) => [
  `groups/${g}/members`,
  `groups/${g}/expenses`,
  `groups/${g}/expenses/e1/revisions`,
  `groups/${g}/ledger_entries`,
  `groups/${g}/settlements`,
  `groups/${g}/settlements/s1/events`,
  `groups/${g}/activity_logs`,
];

const SERVER_ONLY_DOCS = [
  "invitations/hash1",
  "invitations/hash1/redemptions/r1",
  "idempotency_keys/owen_req1",
  "processed_events/ev1",
  "rate_limits/counter1",
];
const SERVER_ONLY_COLLECTIONS = [
  "invitations",
  "invitations/hash1/redemptions",
  "idempotency_keys",
  "processed_events",
  "rate_limits",
];

// Paths with no Phase 1 rule: Phase 2+ collections, unlisted subcollections, nested
// paths under allowed documents, and random paths. All must fall through to deny-all.
const UNLISTED_DOCS = [
  "groups/g1/tasks/t1",
  "groups/g1/polls/p1",
  "groups/g1/polls/p1/votes/owen",
  "groups/g1/bookings/b1",
  "groups/g1/documents/d1",
  "groups/g1/members/m1/private/x",
  "groups/g1/expenses/e1/comments/c1",
  "groups/g1/balances/current/history/h1",
  "users/owen/notifications/n1",
  "users/owen/devices/d1",
  "users/owen/avatar/a1",
  "subscriptions/owen",
  "admin_audit_logs/l1",
  "random_collection/x",
];
const UNLISTED_COLLECTIONS = [
  "groups/g1/tasks",
  "groups/g1/polls",
  "groups/g1/bookings",
  "groups/g1/documents",
  "groups/g1/members/m1/private",
  "users/owen/notifications",
  "users/owen/devices",
  "subscriptions",
  "admin_audit_logs",
  "random_collection",
];

function seed(): Record<string, Record<string, unknown>> {
  const data: Record<string, Record<string, unknown>> = {
    "config/auth": { phoneOtpCountries: [{ iso: "IN", callingCode: "+91" }], minimumAge: 18 },
    "config/app": { maintenanceMode: false },
    "config/flags": { example: false },
    "config/secret_ops": { internal: true },
    "groups/g1": {
      name: "Goa trip (test)",
      status: "ACTIVE",
      ownerUid: "owen",
      memberUids: ["owen", "adam", "mia"],
      memberRoles: { owen: "OWNER", adam: "ADMIN", mia: "MEMBER", gus: "GUEST", gina: "GUEST" },
      guestAccess: {
        gus: { expiresAt: 4102444800000, invitationId: "inv_gus", canAddExpenses: false, canRecordSettlements: false },
        gina: { expiresAt: 4102444800000, invitationId: "inv_gina", canAddExpenses: false, canRecordSettlements: false },
      },
      lastActivityAt: 2,
    },
    "groups/g2": {
      name: "Flat (test)",
      status: "ACTIVE",
      ownerUid: "otto",
      memberUids: ["otto"],
      memberRoles: { otto: "OWNER" },
      lastActivityAt: 1,
    },
    "groups/g1/members/m_rex": { uid: "rex", role: "MEMBER", status: "REMOVED" },
    "groups/g1/members/m_mia": { uid: "mia", role: "MEMBER", status: "ACTIVE" },
    "groups/g1/members/m_gus": { uid: "gus", kind: "GUEST", role: "GUEST", status: "ACTIVE" },
    // Deliberately invalid states (they violate the ADR 0007 invariant) used only to test
    // defence in depth and which field each rule reads:
    // g_bad_anon: an anonymous uid wrongly present in memberUids.
    "groups/g_bad_anon": {
      status: "ACTIVE",
      memberUids: ["anon"],
      memberRoles: { anon: "GUEST" },
      lastActivityAt: 1,
    },
    // g_roles_only: a MEMBER present in memberRoles but missing from memberUids. Direct
    // reads must still work (they read memberRoles); only the list query is affected.
    "groups/g_roles_only": {
      status: "ACTIVE",
      memberUids: [],
      memberRoles: { mia: "MEMBER" },
      lastActivityAt: 1,
    },
    "groups/g_roles_only/expenses/e1": { seeded: true },
    "groups/g1/balances/current": { currency: "INR", netMinor: { m1: 0 }, lastSeq: 1 },
    "groups/g1/balances/other": { note: "must never be readable" },
    "groups/g2/balances/current": { currency: "INR", netMinor: { m1: 0 }, lastSeq: 1 },
  };
  for (const uid of PROFILE_UIDS) data[`users/${uid}`] = { status: "ACTIVE", displayName: `${uid} (test)` };
  for (const g of ["g1", "g2"]) {
    for (const path of GROUP_SUBDOCS(g)) data[path] = { seeded: true };
    Object.assign(data[`groups/${g}/expenses/e1`]!, {
      status: "ACTIVE",
      occurredOn: "2026-12-01",
      createdAt: 1,
      category: "FOOD",
      participantMemberIds: ["m1"],
    });
    Object.assign(data[`groups/${g}/settlements/s1`]!, {
      toMemberId: "m1",
      fromMemberId: "m2",
      status: "PENDING_CONFIRMATION",
      createdAt: 1,
    });
    Object.assign(data[`groups/${g}/activity_logs/a1`]!, { entityType: "EXPENSE", createdAt: 1 });
    Object.assign(data[`groups/${g}/ledger_entries/le1`]!, { sourceId: "e1", seq: 1 });
  }
  for (const path of [...SERVER_ONLY_DOCS, ...UNLISTED_DOCS]) data[path] = { seeded: true };
  return data;
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------
let env: RulesTestEnvironment;

function db(persona: string): Firestore {
  if (persona === "unauthenticated") return env.unauthenticatedContext().firestore();
  const provider = ANONYMOUS_UIDS.has(persona) ? "anonymous" : "google.com";
  return env.authenticatedContext(persona, { firebase: { sign_in_provider: provider } }).firestore();
}

async function allowGet(persona: string, path: string) {
  const snap = await assertSucceeds(getDoc(doc(db(persona), path)));
  expect(snap.exists(), `${path} should exist`).toBe(true);
}
const denyGet = (persona: string, path: string) => assertFails(getDoc(doc(db(persona), path)));
async function allowList(q: Query) {
  const snap = await assertSucceeds(getDocs(q));
  expect(snap.size, "query should return seeded documents").toBeGreaterThan(0);
}
const denyList = (q: Query) => assertFails(getDocs(q));

function denyWrites(persona: string, path: string) {
  it(`deny: ${persona} create ${path}_new`, () => assertFails(setDoc(doc(db(persona), `${path}_new`), { x: 1 })));
  it(`deny: ${persona} set (overwrite) ${path}`, () => assertFails(setDoc(doc(db(persona), path), { x: 1 })));
  it(`deny: ${persona} update ${path}`, () => assertFails(updateDoc(doc(db(persona), path), { x: 1 })));
  it(`deny: ${persona} delete ${path}`, () => assertFails(deleteDoc(doc(db(persona), path))));
}

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: readFileSync(RULES_PATH, "utf8") },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [path, data] of Object.entries(seed())) await setDoc(doc(ctx.firestore(), path), data);
  });
});

afterAll(async () => {
  await env?.cleanup();
});

describe("harness control", () => {
  it("allow: targets the demo project", () => {
    expect(PROJECT_ID.startsWith("demo-")).toBe(true);
  });
  it("allow: all seed documents exist (rules disabled)", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      for (const path of Object.keys(seed())) {
        expect((await getDoc(doc(ctx.firestore(), path))).exists(), path).toBe(true);
      }
    });
  });
});

// ---------------------------------------------------------------------------
// config
// ---------------------------------------------------------------------------
describe("config", () => {
  for (const persona of ["unauthenticated", "olga", "nina", "owen"]) {
    it(`allow: ${persona} get config/auth`, () => allowGet(persona, "config/auth"));
  }
  for (const persona of ["olga", "nina", "owen"]) {
    it(`allow: ${persona} get config/app`, () => allowGet(persona, "config/app"));
    it(`allow: ${persona} get config/flags`, () => allowGet(persona, "config/flags"));
    it(`deny: ${persona} get config/secret_ops (unlisted config doc)`, () => denyGet(persona, "config/secret_ops"));
    it(`deny: ${persona} list config`, () => denyList(collection(db(persona), "config")));
  }
  it("deny: unauthenticated get config/app", () => denyGet("unauthenticated", "config/app"));
  it("deny: unauthenticated get config/flags", () => denyGet("unauthenticated", "config/flags"));
  it("deny: unauthenticated list config", () => denyList(collection(db("unauthenticated"), "config")));
  for (const path of ["config/auth", "config/app", "config/flags"]) {
    denyWrites("unauthenticated", path);
    denyWrites("owen", path);
  }
});

// ---------------------------------------------------------------------------
// users (server-written profiles, ADR 0003)
// ---------------------------------------------------------------------------
describe("users", () => {
  for (const uid of ["owen", "nina", "otto"]) {
    it(`allow: ${uid} get own users/${uid}`, () => allowGet(uid, `users/${uid}`));
  }
  it("allow: olga (ONBOARDING, no profile yet) get own users/olga returns not-found", async () => {
    const snap = await assertSucceeds(getDoc(doc(db("olga"), "users/olga")));
    expect(snap.exists()).toBe(false);
  });
  it("deny: owen get another user's profile users/mia", () => denyGet("owen", "users/mia"));
  it("deny: nina get another user's profile users/owen", () => denyGet("nina", "users/owen"));
  it("deny: unauthenticated get users/owen", () => denyGet("unauthenticated", "users/owen"));
  for (const persona of ["unauthenticated", "owen"]) {
    it(`deny: ${persona} list users`, () => denyList(collection(db(persona), "users")));
  }
  it("deny: owen query users filtered to own uid", () =>
    denyList(query(collection(db("owen"), "users"), where("displayName", "==", "owen (test)"))));
  // Profile writes are server-only, including the own document and the reserved avatarUrl.
  denyWrites("owen", "users/owen");
  it("deny: olga create own profile users/olga", () =>
    assertFails(setDoc(doc(db("olga"), "users/olga"), { status: "ACTIVE", ageConfirmedAdult: true })));
  it("deny: owen set reserved avatarUrl on own profile", () =>
    assertFails(updateDoc(doc(db("owen"), "users/owen"), { avatarUrl: "https://example.invalid/a.jpg" })));
  it("deny: owen change own status", () =>
    assertFails(updateDoc(doc(db("owen"), "users/owen"), { status: "DELETED" })));
  denyWrites("unauthenticated", "users/owen");
});

// ---------------------------------------------------------------------------
// groups root documents
// ---------------------------------------------------------------------------
describe("groups/{g}", () => {
  for (const persona of G1_MEMBERS) {
    it(`allow: ${persona} get groups/g1`, () => allowGet(persona, "groups/g1"));
  }
  for (const persona of G1_OUTSIDERS) {
    it(`deny: ${persona} get groups/g1`, () => denyGet(persona, "groups/g1"));
  }
  it("allow: otto get own group groups/g2", () => allowGet("otto", "groups/g2"));
  it("deny: owen get other group groups/g2 (cross-group isolation)", () => denyGet("owen", "groups/g2"));
  it("deny: owen get nonexistent group groups/nope", () => denyGet("owen", "groups/nope"));

  // list: only the "my groups" query constrained on the caller's own uid.
  for (const persona of [...G1_MEMBERS, "otto"]) {
    it(`allow: ${persona} list groups where memberUids array-contains own uid`, () =>
      allowList(query(collection(db(persona), "groups"), where("memberUids", "array-contains", persona))));
  }
  it("allow: owen 'my groups, most recent first' (memberUids, lastActivityAt desc)", () =>
    allowList(
      query(collection(db("owen"), "groups"), where("memberUids", "array-contains", "owen"), orderBy("lastActivityAt", "desc")),
    ));
  it("allow: owen 'my active groups' (memberUids, status, lastActivityAt desc)", () =>
    allowList(
      query(
        collection(db("owen"), "groups"),
        where("memberUids", "array-contains", "owen"),
        where("status", "==", "ACTIVE"),
        orderBy("lastActivityAt", "desc"),
      ),
    ));
  it("allow: nina 'my groups' query succeeds and returns nothing", async () => {
    const snap = await assertSucceeds(
      getDocs(query(collection(db("nina"), "groups"), where("memberUids", "array-contains", "nina"))),
    );
    expect(snap.size).toBe(0);
  });
  for (const persona of ["unauthenticated", "owen", "nina"]) {
    it(`deny: ${persona} list groups without a filter`, () => denyList(collection(db(persona), "groups")));
  }
  it("deny: owen list groups filtered on another uid (otto)", () =>
    denyList(query(collection(db("owen"), "groups"), where("memberUids", "array-contains", "otto"))));
  it("deny: owen list groups filtered on status only", () =>
    denyList(query(collection(db("owen"), "groups"), where("status", "==", "ACTIVE"), limit(10))));
  it("deny: unauthenticated list groups with a memberUids filter", () =>
    denyList(query(collection(db("unauthenticated"), "groups"), where("memberUids", "array-contains", "owen"))));
  it("allow: 'my groups' returns only the caller's groups (owen sees g1, not g2)", async () => {
    const snap = await getDocs(query(collection(db("owen"), "groups"), where("memberUids", "array-contains", "owen")));
    expect(snap.docs.map((d) => d.id)).toEqual(["g1"]);
  });
  it("allow: 'my groups' returns only the caller's groups (otto sees g2, not g1)", async () => {
    const snap = await getDocs(query(collection(db("otto"), "groups"), where("memberUids", "array-contains", "otto")));
    expect(snap.docs.map((d) => d.id)).toEqual(["g2"]);
  });

  // Guests cannot list groups, with or without filters, whatever their sign-in provider:
  // guest uids are never in memberUids (ADR 0007), and anonymous users are denied anyway.
  it("deny: gus (anonymous GUEST) list groups where memberUids array-contains own uid", () =>
    denyList(query(collection(db("gus"), "groups"), where("memberUids", "array-contains", "gus"))));
  it("deny: gus (anonymous GUEST) 'my groups, most recent first'", () =>
    denyList(
      query(collection(db("gus"), "groups"), where("memberUids", "array-contains", "gus"), orderBy("lastActivityAt", "desc")),
    ));
  it("deny: gus (anonymous GUEST) 'my active groups'", () =>
    denyList(
      query(
        collection(db("gus"), "groups"),
        where("memberUids", "array-contains", "gus"),
        where("status", "==", "ACTIVE"),
        orderBy("lastActivityAt", "desc"),
      ),
    ));
  it("deny: gus (anonymous GUEST) list groups without a filter", () => denyList(collection(db("gus"), "groups")));
  it("deny: anon (anonymous, no role) list groups where memberUids array-contains own uid", () =>
    denyList(query(collection(db("anon"), "groups"), where("memberUids", "array-contains", "anon"))));
  // A non-anonymous GUEST is in no group's memberUids (ADR 0007). Firestore allows a query
  // it can prove safe, so the "my groups" query on the guest's own uid is not refused;
  // it returns no groups, exactly as for any non-member (nina). Every other shape is denied.
  const ginaMyGroups: Array<[string, () => Query]> = [
    ["list groups where memberUids array-contains own uid", () =>
      query(collection(db("gina"), "groups"), where("memberUids", "array-contains", "gina"))],
    ["'my groups, most recent first'", () =>
      query(collection(db("gina"), "groups"), where("memberUids", "array-contains", "gina"), orderBy("lastActivityAt", "desc"))],
    ["'my active groups'", () =>
      query(
        collection(db("gina"), "groups"),
        where("memberUids", "array-contains", "gina"),
        where("status", "==", "ACTIVE"),
        orderBy("lastActivityAt", "desc"),
      )],
  ];
  for (const [name, q] of ginaMyGroups) {
    it(`allow: gina (non-anonymous GUEST) ${name} returns no groups`, async () => {
      const snap = await assertSucceeds(getDocs(q()));
      expect(snap.size).toBe(0);
    });
  }
  it("deny: gina (non-anonymous GUEST) list groups without a filter", () => denyList(collection(db("gina"), "groups")));
  it("deny: gina (non-anonymous GUEST) list groups filtered on a member's uid", () =>
    denyList(query(collection(db("gina"), "groups"), where("memberUids", "array-contains", "owen"))));
  it("deny: gus (anonymous GUEST) list groups filtered on a member's uid", () =>
    denyList(query(collection(db("gus"), "groups"), where("memberUids", "array-contains", "owen"))));
  // Defence in depth: even if a server bug put an anonymous uid into memberUids, it cannot list.
  it("deny: anon listed in memberUids by mistake (g_bad_anon) still cannot list groups", () =>
    denyList(query(collection(db("anon"), "groups"), where("memberUids", "array-contains", "anon"))));

  for (const persona of ["owen", "adam", "otto", "unauthenticated"]) denyWrites(persona, "groups/g1");
  it("deny: nina create a new group document", () =>
    assertFails(setDoc(doc(db("nina"), "groups/g3"), { memberUids: ["nina"], memberRoles: { nina: "OWNER" } })));
  it("deny: owen add self as ADMIN of g2", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g2"), { "memberRoles.owen": "ADMIN" })));
});

// ---------------------------------------------------------------------------
// Guest access model (ADR 0007): guests are identified by memberRoles + guestAccess,
// never memberUids. Guest reads arrive in Phase 2 (isActiveGuest, SECURITY.md §4.3)
// on the direct-read path, which reads memberRoles only. These tests pin that the
// memberUids change cannot break that path, and that Phase 1 still gives guests nothing.
// ---------------------------------------------------------------------------
describe("guest access model", () => {
  it("allow: seed follows the schema: guests are in memberRoles and guestAccess, not memberUids", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const g = (await getDoc(doc(ctx.firestore(), "groups/g1"))).data()!;
      expect(g.memberUids).toEqual(["owen", "adam", "mia"]);
      expect(Object.entries(g.memberRoles).filter(([, r]) => r === "GUEST").map(([u]) => u).sort()).toEqual(["gina", "gus"]);
      expect(Object.keys(g.guestAccess).sort()).toEqual(["gina", "gus"]);
      expect((await getDoc(doc(ctx.firestore(), "groups/g1/members/m_gus"))).data()!.kind).toBe("GUEST");
    });
  });
  it("allow: direct get of a group is keyed on memberRoles, not memberUids (mia on g_roles_only)", () =>
    allowGet("mia", "groups/g_roles_only"));
  it("allow: subcollection reads are keyed on memberRoles, not memberUids (mia on g_roles_only)", () =>
    allowGet("mia", "groups/g_roles_only/expenses/e1"));
  it("allow: 'my groups' for mia omits g_roles_only, because listing uses memberUids", async () => {
    const snap = await assertSucceeds(
      getDocs(query(collection(db("mia"), "groups"), where("memberUids", "array-contains", "mia"))),
    );
    expect(snap.docs.map((d) => d.id)).toEqual(["g1"]);
  });
  for (const guest of ["gus", "gina"]) {
    it(`deny: ${guest} (GUEST) get groups/g1 in Phase 1`, () => denyGet(guest, "groups/g1"));
    it(`deny: ${guest} (GUEST) get own member slot groups/g1/members/m_gus in Phase 1`, () =>
      denyGet(guest, "groups/g1/members/m_gus"));
    it(`deny: ${guest} (GUEST) change own guestAccess expiry`, () =>
      assertFails(updateDoc(doc(db(guest), "groups/g1"), { [`guestAccess.${guest}.expiresAt`]: 4102444800001 })));
    it(`deny: ${guest} (GUEST) add self to memberUids`, () =>
      assertFails(updateDoc(doc(db(guest), "groups/g1"), { memberUids: arrayUnion(guest) })));
  }
  it("deny: gus (GUEST) redeem an invitation by writing it directly", () =>
    assertFails(updateDoc(doc(db("gus"), "invitations/hash1"), { useCount: 1 })));
});

// ---------------------------------------------------------------------------
// memberships and roles: only server callables create memberships or change roles
// (SECURITY.md §2 onboarding gate, §4.1). Membership is held in three places:
// groups/{g}.memberUids, groups/{g}.memberRoles and groups/{g}/members/{m}.
// ---------------------------------------------------------------------------
describe("memberships and roles are server-only", () => {
  const join = (uid: string) => ({ memberUids: arrayUnion(uid), [`memberRoles.${uid}`]: "MEMBER" });
  for (const persona of ["nina", "olga", "anon", "otto", "rex"]) {
    it(`deny: ${persona} add self to groups/g1 memberUids and memberRoles`, () =>
      assertFails(updateDoc(doc(db(persona), "groups/g1"), join(persona))));
    it(`deny: ${persona} add self to groups/g1 memberUids only`, () =>
      assertFails(updateDoc(doc(db(persona), "groups/g1"), { memberUids: arrayUnion(persona) })));
    it(`deny: ${persona} create own member document in g1`, () =>
      assertFails(
        setDoc(doc(db(persona), `groups/g1/members/m_${persona}_new`), { uid: persona, role: "MEMBER", status: "ACTIVE" }),
      ));
  }
  it("deny: mia promote self to ADMIN in memberRoles", () =>
    assertFails(updateDoc(doc(db("mia"), "groups/g1"), { "memberRoles.mia": "ADMIN" })));
  it("deny: mia promote self to OWNER in memberRoles", () =>
    assertFails(updateDoc(doc(db("mia"), "groups/g1"), { "memberRoles.mia": "OWNER", ownerUid: "mia" })));
  it("deny: mia change role on own member document", () =>
    assertFails(updateDoc(doc(db("mia"), "groups/g1/members/m_mia"), { role: "ADMIN" })));
  it("deny: gus (GUEST) promote self to MEMBER", () =>
    assertFails(updateDoc(doc(db("gus"), "groups/g1"), { "memberRoles.gus": "MEMBER" })));
  it("deny: owen (OWNER) change mia's role", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g1"), { "memberRoles.mia": "ADMIN" })));
  it("deny: adam (ADMIN) demote the owner", () =>
    assertFails(updateDoc(doc(db("adam"), "groups/g1"), { "memberRoles.owen": "MEMBER" })));
  it("deny: owen (OWNER) add nina as a member", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g1"), join("nina"))));
  it("deny: owen (OWNER) remove mia from memberUids and memberRoles", () =>
    assertFails(
      updateDoc(doc(db("owen"), "groups/g1"), { memberUids: arrayRemove("mia"), "memberRoles.mia": deleteField() }),
    ));
  it("deny: rex (removed) reactivate own member document", () =>
    assertFails(updateDoc(doc(db("rex"), "groups/g1/members/m_rex"), { status: "ACTIVE" })));
  it("deny: owen (OWNER) mark mia's member document REMOVED", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g1/members/m_mia"), { status: "REMOVED" })));
});

// ---------------------------------------------------------------------------
// group subcollections (members, expenses, revisions, ledger_entries, settlements, events, activity_logs)
// ---------------------------------------------------------------------------
describe("group subcollections", () => {
  for (const path of GROUP_SUBDOCS("g1")) {
    describe(path, () => {
      for (const persona of G1_MEMBERS) it(`allow: ${persona} get ${path}`, () => allowGet(persona, path));
      for (const persona of G1_OUTSIDERS) it(`deny: ${persona} get ${path}`, () => denyGet(persona, path));
      denyWrites("owen", path);
      denyWrites("mia", path);
    });
  }
  for (const path of GROUP_SUBCOLLECTIONS("g1")) {
    for (const persona of G1_MEMBERS) {
      it(`allow: ${persona} list ${path}`, () => allowList(collection(db(persona), path)));
    }
    for (const persona of G1_OUTSIDERS) {
      it(`deny: ${persona} list ${path}`, () => denyList(collection(db(persona), path)));
    }
  }
  // Cross-group isolation: g1 members cannot read g2 data and vice versa.
  for (const path of GROUP_SUBDOCS("g2")) {
    it(`allow: otto get ${path}`, () => allowGet("otto", path));
    it(`deny: owen get ${path} (cross-group)`, () => denyGet("owen", path));
  }
  for (const path of GROUP_SUBCOLLECTIONS("g2")) {
    it(`deny: owen list ${path} (cross-group)`, () => denyList(collection(db("owen"), path)));
  }
  it("deny: owen get members of a nonexistent group", () => denyGet("owen", "groups/nope/members/m1"));
  it("deny: owen list expenses of a nonexistent group", () => denyList(collection(db("owen"), "groups/nope/expenses")));

  // Documented Phase 1 queries (DATABASE_SCHEMA §4).
  const g1 = (persona: string, path: string) => collection(db(persona), `groups/g1/${path}`);
  const queries: Array<[string, (p: string) => Query]> = [
    ["group expense list", (p) => query(g1(p, "expenses"), where("status", "==", "ACTIVE"), orderBy("occurredOn", "desc"), orderBy("createdAt", "desc"))],
    ["my expenses in a group", (p) => query(g1(p, "expenses"), where("participantMemberIds", "array-contains", "m1"), where("status", "==", "ACTIVE"), orderBy("occurredOn", "desc"))],
    ["expenses by category", (p) => query(g1(p, "expenses"), where("category", "==", "FOOD"), where("status", "==", "ACTIVE"), orderBy("occurredOn", "desc"))],
    ["settlements awaiting my confirmation", (p) => query(g1(p, "settlements"), where("toMemberId", "==", "m1"), where("status", "==", "PENDING_CONFIRMATION"), orderBy("createdAt", "desc"))],
    ["my recorded payments", (p) => query(g1(p, "settlements"), where("fromMemberId", "==", "m2"), where("status", "==", "PENDING_CONFIRMATION"), orderBy("createdAt", "desc"))],
    ["filtered activity", (p) => query(g1(p, "activity_logs"), where("entityType", "==", "EXPENSE"), orderBy("createdAt", "desc"))],
    ["ledger entries for one source", (p) => query(g1(p, "ledger_entries"), where("sourceId", "==", "e1"), orderBy("seq", "asc"))],
    ["ledger entries by seq", (p) => query(g1(p, "ledger_entries"), orderBy("seq", "asc"))],
  ];
  for (const [name, q] of queries) {
    it(`allow: mia query '${name}'`, () => allowList(q("mia")));
    it(`deny: nina query '${name}'`, () => denyList(q("nina")));
    it(`deny: otto query '${name}' (cross-group)`, () => denyList(q("otto")));
  }

  // Financial writes are server-only, even for the OWNER.
  it("deny: owen create an expense", () =>
    assertFails(setDoc(doc(db("owen"), "groups/g1/expenses/e_new"), { amountMinor: 100, currency: "INR" })));
  it("deny: owen void an expense", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g1/expenses/e1"), { status: "VOIDED" })));
  it("deny: owen append a ledger entry", () =>
    assertFails(setDoc(doc(db("owen"), "groups/g1/ledger_entries/le2"), { seq: 2, lines: [] })));
  it("deny: mia confirm a settlement", () =>
    assertFails(updateDoc(doc(db("mia"), "groups/g1/settlements/s1"), { status: "CONFIRMED" })));
  it("deny: adam add a member", () =>
    assertFails(setDoc(doc(db("adam"), "groups/g1/members/m_new"), { uid: "nina", role: "MEMBER" })));
  it("deny: owen write an activity log", () =>
    assertFails(setDoc(doc(db("owen"), "groups/g1/activity_logs/a_new"), { entityType: "EXPENSE" })));
});

// ---------------------------------------------------------------------------
// balances: only the single `current` document, get only
// ---------------------------------------------------------------------------
describe("groups/{g}/balances", () => {
  for (const persona of G1_MEMBERS) {
    it(`allow: ${persona} get groups/g1/balances/current`, () => allowGet(persona, "groups/g1/balances/current"));
    it(`deny: ${persona} get groups/g1/balances/other`, () => denyGet(persona, "groups/g1/balances/other"));
    it(`deny: ${persona} list groups/g1/balances`, () => denyList(collection(db(persona), "groups/g1/balances")));
  }
  for (const persona of G1_OUTSIDERS) {
    it(`deny: ${persona} get groups/g1/balances/current`, () => denyGet(persona, "groups/g1/balances/current"));
  }
  it("allow: otto get groups/g2/balances/current", () => allowGet("otto", "groups/g2/balances/current"));
  it("deny: owen get groups/g2/balances/current (cross-group)", () => denyGet("owen", "groups/g2/balances/current"));
  denyWrites("owen", "groups/g1/balances/current");
  it("deny: owen change own net balance", () =>
    assertFails(updateDoc(doc(db("owen"), "groups/g1/balances/current"), { "netMinor.m1": 500 })));
});

// ---------------------------------------------------------------------------
// server-only collections
// ---------------------------------------------------------------------------
describe("server-only collections", () => {
  for (const path of SERVER_ONLY_DOCS) {
    for (const persona of ["unauthenticated", "owen", "nina"]) {
      it(`deny: ${persona} get ${path}`, () => denyGet(persona, path));
    }
    denyWrites("owen", path);
  }
  for (const path of SERVER_ONLY_COLLECTIONS) {
    it(`deny: owen list ${path}`, () => denyList(collection(db("owen"), path)));
  }
  it("deny: owen query invitations of own group", () =>
    denyList(query(collection(db("owen"), "invitations"), where("groupId", "==", "g1"))));
});

// ---------------------------------------------------------------------------
// deny-by-default baseline: unlisted, nested and future paths
// ---------------------------------------------------------------------------
describe("deny-by-default baseline", () => {
  for (const path of UNLISTED_DOCS) {
    for (const persona of ["unauthenticated", "owen", "mia"]) {
      it(`deny: ${persona} get ${path}`, () => denyGet(persona, path));
    }
    it(`deny: owen create ${path}_new`, () => assertFails(setDoc(doc(db("owen"), `${path}_new`), { x: 1 })));
    it(`deny: owen update ${path}`, () => assertFails(updateDoc(doc(db("owen"), path), { x: 1 })));
    it(`deny: owen delete ${path}`, () => assertFails(deleteDoc(doc(db("owen"), path))));
  }
  for (const path of UNLISTED_COLLECTIONS) {
    it(`deny: owen list ${path}`, () => denyList(collection(db("owen"), path)));
  }
});
