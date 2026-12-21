import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    include: ["firestore/**/*.test.ts", "storage/**/*.test.ts"],
    // Both suites share one emulator instance; run files one at a time.
    fileParallelism: false,
    testTimeout: 20_000,
    hookTimeout: 30_000,
  },
});
