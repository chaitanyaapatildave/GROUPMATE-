// Milestone 1.1 step 4: Firestore deny-all base (docs/phase-1.1/02-firestore-storage-rules.md §2).
// Every read and write is denied for every persona, including a group's own OWNER.
// Step 5 replaces the expected denials for intended Phase 1 reads with allow tests.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  updateDoc,
  where,
  type Firestore,
} from "firebase/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const PROJECT_ID = "demo-groupmate";
const RULES_PATH = fileURLToPath(new URL("../../firestore.rules", import.meta.url));

// Every Phase 1 document path from the rules plan, plus paths that must never be reachable.
const DOCUMENT_PATHS = [
  "config/auth",
  "config/app",
  "config/flags",
  "users/alice",
  "users/bob",
  "groups/g1",
  "groups/g1/members/m1",
  "groups/g1/expenses/e1",
  "groups/g1/expenses/e1/revisions/1",
  "groups/g1/ledger_entries/le1",
  "groups/g1/balances/current",
  "groups/g1/settlements/s1",
  "groups/g1/settlements/s1/events/ev1",
  "groups/g1/activity_logs/a1",
  // Not Phase 1: an unlisted subcollection, a nested private path and a random top-level path.
  "groups/g1/tasks/t1",
  "groups/g1/members/m1/private/x",
  "random_collection/x",
];

// Collections that a client could try to list.
const COLLECTION_PATHS = [
  "config",
  "users",
  "groups",
  "groups/g1/members",
  "groups/g1/expenses",
  "groups/g1/expenses/e1/revisions",
  "groups/g1/ledger_entries",
  "groups/g1/balances",
  "groups/g1/settlements",
  "groups/g1/settlements/s1/events",
  "groups/g1/activity_logs",
  "groups/g1/tasks",
  "random_collection",
];

// Synthetic seed data only. alice is the OWNER of g1, so the tests prove that
// even a group's owner cannot read or write anything under the deny-all base.
const SEED: Record<string, Record<string, unknown>> = Object.fromEntries(
  DOCUMENT_PATHS.map((path) => [path, { seeded: true }]),
);
SEED["groups/g1"] = { memberUids: ["alice"], memberRoles: { alice: "OWNER" } };

type Persona = { name: string; db: () => Firestore };

let env: RulesTestEnvironment;
let personas: Persona[];

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules: readFileSync(RULES_PATH, "utf8") },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const [path, data] of Object.entries(SEED)) {
      await setDoc(doc(ctx.firestore(), path), data);
    }
  });
  personas = [
    { name: "unauthenticated", db: () => env.unauthenticatedContext().firestore() },
    { name: "signed-in group owner (alice)", db: () => env.authenticatedContext("alice").firestore() },
    { name: "signed-in non-member (mallory)", db: () => env.authenticatedContext("mallory").firestore() },
  ];
});

afterAll(async () => {
  await env?.cleanup();
});

describe("harness control", () => {
  it("targets the demo project", () => {
    expect(PROJECT_ID.startsWith("demo-")).toBe(true);
  });

  it("seed data exists (rules disabled), so denials below are not caused by missing documents", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      for (const path of DOCUMENT_PATHS) {
        const snap = await assertSucceeds(getDoc(doc(ctx.firestore(), path)));
        expect(snap.exists(), path).toBe(true);
      }
    });
  });
});

describe("Firestore deny-all base", () => {
  for (const persona of ["unauthenticated", "signed-in group owner (alice)", "signed-in non-member (mallory)"]) {
    describe(persona, () => {
      const db = () => personas.find((p) => p.name === persona)!.db();

      for (const path of DOCUMENT_PATHS) {
        it(`get ${path} is denied`, async () => {
          await assertFails(getDoc(doc(db(), path)));
        });
        it(`update ${path} is denied`, async () => {
          await assertFails(updateDoc(doc(db(), path), { tampered: true }));
        });
        it(`delete ${path} is denied`, async () => {
          await assertFails(deleteDoc(doc(db(), path)));
        });
        it(`create ${path}_new is denied`, async () => {
          await assertFails(setDoc(doc(db(), `${path}_new`), { created: true }));
        });
      }

      for (const path of COLLECTION_PATHS) {
        it(`list ${path} is denied`, async () => {
          await assertFails(getDocs(collection(db(), path)));
        });
      }

      it("groups query filtered on the owner's uid is denied", async () => {
        await assertFails(getDocs(query(collection(db(), "groups"), where("memberUids", "array-contains", "alice"))));
      });
    });
  }
});
