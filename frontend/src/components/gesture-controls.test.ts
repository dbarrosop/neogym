import { expect, test } from "bun:test";
import { fileURLToPath } from "node:url";

test("week gestures preserve day links and workout tap actions reorder the draft", () => {
  const result = Bun.spawnSync(
    [
      process.execPath,
      fileURLToPath(new URL("../../scripts/gesture-controls.fixture.tsx", import.meta.url)),
    ],
    { cwd: fileURLToPath(new URL("../..", import.meta.url)), timeout: 15_000 },
  );
  expect({
    exitCode: result.exitCode,
    output: result.stdout.toString() + result.stderr.toString(),
  }).toEqual({ exitCode: 0, output: "" });
}, 20_000);
