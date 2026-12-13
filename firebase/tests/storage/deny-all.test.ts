// Milestone 1.1 step 4: Storage deny-all (docs/phase-1.1/02-firestore-storage-rules.md §3).
// Phase 1 has no Storage access at all (initials-only avatars, ADR 0003). Every read,
// list, upload, metadata change and delete is denied for every persona, including an
// upload to the user's own users/{uid}/avatar/ path.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  deleteObject,
  getBytes,
  getMetadata,
  listAll,
  ref,
  updateMetadata,
  uploadString,
  type FirebaseStorage,
} from "firebase/storage";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

const PROJECT_ID = "demo-groupmate";
const RULES_PATH = fileURLToPath(new URL("../../storage.rules", import.meta.url));

const OBJECT_PATHS = [
  "users/alice/avatar/photo.jpg",
  "users/bob/avatar/photo.jpg",
  "groups/g1/documents/d1/receipt.pdf",
  "random/file.txt",
];

const FOLDER_PATHS = ["", "users/alice/avatar", "groups/g1/documents/d1"];

let env: RulesTestEnvironment;
let personas: Record<string, () => FirebaseStorage>;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    storage: { rules: readFileSync(RULES_PATH, "utf8") },
  });
  await env.clearStorage();
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const path of OBJECT_PATHS) {
      await uploadString(ref(ctx.storage(), path), "synthetic test content");
    }
  });
  personas = {
    unauthenticated: () => env.unauthenticatedContext().storage(),
    "signed-in owner of users/alice (alice)": () => env.authenticatedContext("alice").storage(),
    "signed-in other user (mallory)": () => env.authenticatedContext("mallory").storage(),
  };
});

afterAll(async () => {
  await env?.cleanup();
});

describe("harness control", () => {
  it("targets the demo project", () => {
    expect(PROJECT_ID.startsWith("demo-")).toBe(true);
  });

  it("seed objects exist (rules disabled), so denials below are not caused by missing objects", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      for (const path of OBJECT_PATHS) {
        await assertSucceeds(getMetadata(ref(ctx.storage(), path)));
      }
    });
  });
});

describe("Storage deny-all", () => {
  for (const persona of ["unauthenticated", "signed-in owner of users/alice (alice)", "signed-in other user (mallory)"]) {
    describe(persona, () => {
      const storage = () => personas[persona]!();

      for (const path of OBJECT_PATHS) {
        it(`read ${path} is denied`, async () => {
          await assertFails(getBytes(ref(storage(), path)));
        });
        it(`get metadata of ${path} is denied`, async () => {
          await assertFails(getMetadata(ref(storage(), path)));
        });
        it(`overwrite ${path} is denied`, async () => {
          await assertFails(uploadString(ref(storage(), path), "tampered"));
        });
        it(`update metadata of ${path} is denied`, async () => {
          await assertFails(updateMetadata(ref(storage(), path), { contentType: "text/plain" }));
        });
        it(`delete ${path} is denied`, async () => {
          await assertFails(deleteObject(ref(storage(), path)));
        });
      }

      it("upload of a new image to users/alice/avatar/ is denied", async () => {
        await assertFails(
          uploadString(ref(storage(), "users/alice/avatar/new.jpg"), "synthetic", "raw", { contentType: "image/jpeg" }),
        );
      });

      for (const folder of FOLDER_PATHS) {
        it(`list "${folder || "/"}" is denied`, async () => {
          await assertFails(listAll(ref(storage(), folder)));
        });
      }
    });
  }
});
