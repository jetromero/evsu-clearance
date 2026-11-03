import { HttpError, readBody } from "../_shared/platform.ts";

Deno.test("JSON body accepts UTF-8 objects and rejects arrays or malformed text", async () => {
  const parsed = await readBody(
    new Request("https://test.invalid", {
      method: "POST",
      body: '{"name":"Peña"}',
    }),
  );
  if (parsed.name !== "Peña") throw new Error("UTF-8 was not preserved");
  for (const body of ["[]", "null", "invalid"]) {
    try {
      await readBody(new Request("https://test.invalid", { method: "POST", body }));
      throw new Error("Invalid body was accepted");
    } catch (error) {
      if (!(error instanceof HttpError) || error.status !== 400) throw error;
    }
  }
});

Deno.test("Chunked body is cancelled at the byte limit, before reading the tail", async () => {
  let reads = 0;
  let cancelled = false;
  const body = new ReadableStream<Uint8Array>({
    pull(controller) {
      reads++;
      controller.enqueue(new TextEncoder().encode("é".repeat(5000)));
    },
    cancel() {
      cancelled = true;
    },
  });
  try {
    await readBody(new Request("https://test.invalid", { method: "POST", body }));
    throw new Error("Oversized body was accepted");
  } catch (error) {
    if (!(error instanceof HttpError) || error.status !== 413) throw error;
  }
  if (!cancelled || reads > 3) throw new Error("Body was not bounded while streaming");
});
