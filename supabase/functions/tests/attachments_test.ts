import {
  attachmentCleanupEndpoint,
  attachmentEndpoint,
  maxFileSize,
  uploadForm,
  validateAttachment,
} from "../_shared/attachments.ts";
import type { Clients } from "../_shared/platform.ts";

function assert(value: unknown, message = "Assertion failed"): asserts value {
  if (!value) throw new Error(message);
}
function rejects(work: () => unknown) {
  try {
    work();
  } catch {
    return;
  }
  throw new Error("Expected rejection");
}
const pdf = new TextEncoder().encode("%PDF-1.7\n%%EOF");
const item = { id: "a48b3896-d333-412c-b3a0-454024ad9ca3", file_path: "request/random.pdf" };
const secret = "attachment-test-only-secret-32-characters";
function request(action: string, body: unknown = {}, headers: Record<string, string> = {}) {
  return new Request(`https://example.invalid/request-attachments?action=${action}`, {
    method: "POST",
    headers: { "cf-connecting-ip": "192.0.2.2", ...headers },
    body: body instanceof FormData ? body : JSON.stringify(body),
  });
}
function form(name = "receipt.pdf", bytes = pdf) {
  const data = new FormData();
  data.set("reference", "EVSU-ABCD-EFGH-JKLM");
  data.set("device_id", item.id);
  data.set("file", new File([bytes], name, { type: "text/plain" }));
  return data;
}
function fixture(
  options: {
    denied?: boolean;
    storageFailure?: boolean;
    finalizeFailure?: boolean;
    throttle?: boolean;
    completedComment?: boolean;
    list?: boolean;
    rpcFailure?: string;
    diagnosticFailure?: boolean;
  } = {},
) {
  const calls: { name: string; args: Record<string, unknown> }[] = [];
  const logs: Record<string, unknown>[] = [];
  const client = {
    admin: {
      rpc(name: string, args: Record<string, unknown> = {}) {
        if (name === "record_student_service_failure") {
          logs.push(args);
          return Promise.resolve({ data: null, error: options.diagnosticFailure ? {} : null });
        }
        calls.push({ name, args });
        if (options.rpcFailure === name) {
          return Promise.resolve({
            data: null,
            error: {
              code: "PGRST202",
              message: "PRIVATE database details and file path",
            },
          });
        }
        const data = name === "attachment_rate_limit"
          ? !options.throttle
          : name === "attachment_student"
          ? options.denied
            ? {}
            : options.completedComment
            ? { id: item.id, saved: true }
            : options.list
            ? { files: [], can_modify: true }
            : item
          : name === "attachment_finalize"
          ? !options.finalizeFailure
          : name === "attachment_cleanup_batch"
          ? [item]
          : true;
        return Promise.resolve({ data, error: null });
      },
      storage: {
        from(bucket: string) {
          assert(bucket === "request-attachments");
          return {
            upload(path: string, bytes: Uint8Array, args: Record<string, unknown>) {
              calls.push({ name: "upload", args: { path, size: bytes.length, ...args } });
              return Promise.resolve({
                error: options.storageFailure
                  ? { message: "Bucket not found", statusCode: "404" }
                  : null,
              });
            },
            remove(paths: string[]) {
              calls.push({ name: "remove", args: { paths } });
              return Promise.resolve({ error: options.storageFailure ? {} : null });
            },
            createSignedUrl(path: string, expiry: number, args: Record<string, unknown>) {
              calls.push({ name: "sign", args: { path, expiry, ...args } });
              return Promise.resolve({
                data: { signedUrl: "https://signed.invalid" },
                error: null,
              });
            },
          };
        },
      },
    },
  } as unknown as Clients;
  return { client, calls, logs, endpoint: attachmentEndpoint(() => client) };
}

Deno.test("File signatures and extensions must agree, including exact 5 MB boundary", () => {
  assert(
    validateAttachment("SCAN.JPEG", new Uint8Array([255, 216, 255, 224])).mime === "image/jpeg",
  );
  assert(
    validateAttachment("scan.png", new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10])).extension ===
      "png",
  );
  assert(validateAttachment("receipt.pdf", pdf).mime === "application/pdf");
  for (
    const name of ["receipt.png", "receipt.exe", "receipt.pdf.exe", "../receipt.pdf", "bad\n.pdf"]
  ) {
    rejects(() => validateAttachment(name, pdf));
  }
  rejects(() => validateAttachment("fake.pdf", new TextEncoder().encode("<html>")));
  rejects(() => validateAttachment("empty.pdf", new Uint8Array()));
  const boundary = new Uint8Array(maxFileSize);
  boundary.set(pdf);
  assert(validateAttachment("large.pdf", boundary).extension === "pdf");
  rejects(() => validateAttachment("large.pdf", new Uint8Array(maxFileSize + 1)));
});

Deno.test("Oversized chunked multipart body is stopped without trusting Content-Length", async () => {
  const body = new ReadableStream({
    start(controller) {
      controller.enqueue(new Uint8Array(maxFileSize + 16385));
      controller.close();
    },
  });
  let rejected = false;
  try {
    await uploadForm(new Request("https://test.invalid", { method: "POST", body }));
  } catch {
    rejected = true;
  }
  assert(rejected);
});

Deno.test("Upload validates MIME itself, reserves first, then publishes only after Storage succeeds", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture();
  const response = await f.endpoint(request("upload", form()));
  assert(response.status === 200);
  assert(
    f.calls.map((c) => c.name).join(",") ===
      "attachment_rate_limit,attachment_student,upload,attachment_finalize",
  );
  assert(f.calls[2].args.contentType === "application/pdf" && f.calls[2].args.upsert === false);
  assert(f.calls[1].args.p_name === "receipt.pdf");
  assert(!JSON.stringify(await response.json()).includes("file_path"));
});

Deno.test("JSON and multipart attachment honeypots consume budget and never access files", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const multipart = form();
  multipart.append("website", "bot");
  for (const [action, body] of [["upload", multipart], ["list", { website: "bot" }]] as const) {
    const f = fixture();
    assert((await f.endpoint(request(action, body))).status === 400);
    assert(f.calls.map((c) => c.name).join() === "attachment_rate_limit");
  }
});

Deno.test("Invalid file, duplicate files, blocked IP and invalid reference never upload", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const bad = fixture();
  assert((await bad.endpoint(request("upload", form("fake.jpg")))).status === 400);
  const two = form();
  two.append("file", new File([pdf], "two.pdf"));
  assert((await bad.endpoint(request("upload", two))).status === 400);
  assert(bad.calls.every((c) => c.name === "attachment_rate_limit"));
  for (const options of [{ denied: true }, { throttle: true }]) {
    const f = fixture(options);
    assert((await f.endpoint(request("upload", form()))).status === 400);
    assert(f.calls.every((c) => c.name !== "upload"));
  }
});

Deno.test("Storage failures and completion race never report upload success", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const failed = fixture({ storageFailure: true });
  assert((await failed.endpoint(request("upload", form()))).status === 503);
  assert(failed.calls.every((c) => c.name !== "attachment_finalize"));
  const completed = fixture({ finalizeFailure: true });
  assert((await completed.endpoint(request("upload", form()))).status === 400);
  assert(completed.calls.every((c) => c.name !== "remove")); // no destructive compensation on uncertain finalize
});

Deno.test("Signed downloads are short lived and never accept a client supplied path", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture();
  const res = await f.endpoint(
    request("view", {
      reference: "ref",
      attachment_id: item.id,
      file_path: "another-request/secret.pdf",
    }),
  );
  assert(res.status === 200);
  const sign = f.calls.find((c) => c.name === "sign")!;
  assert(
    sign.args.path === item.file_path && sign.args.expiry === 60 && sign.args.download === true,
  );
  assert(res.headers.get("Cache-Control") === "no-store");
});

Deno.test("Storage delete failure stays queued and is not falsely acknowledged", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture({ storageFailure: true });
  const res = await f.endpoint(request("remove", { reference: "ref", attachment_id: item.id }));
  assert(res.status === 202 && (await res.json()).queued);
  assert(!f.calls.some((c) => c.name === "attachment_deleted"));
});

Deno.test("CORS denies unknown origins and preflight does not initialize privileged clients", async () => {
  Deno.env.set("ALLOWED_WEB_ORIGINS", "https://school.invalid");
  const endpoint = attachmentEndpoint(() => {
    throw new Error("Must not initialize");
  });
  assert((await endpoint(request("list", {}, { Origin: "https://evil.invalid" }))).status === 403);
  const res = await endpoint(
    new Request("https://test.invalid", {
      method: "OPTIONS",
      headers: { Origin: "https://school.invalid" },
    }),
  );
  assert(
    res.status === 204 &&
      res.headers.get("Access-Control-Allow-Origin") === "https://school.invalid",
  );
  const f = fixture();
  assert(
    (await f.endpoint(
      new Request("https://test.invalid?action=list", { method: "POST", body: "{}" }),
    )).status === 503,
  );
  assert(f.calls.length === 0); // no untrusted forwarded-IP fallback
});

Deno.test("Cleanup authenticates a server secret; failed Storage removals retry without an audit acknowledgement", async () => {
  const f = fixture({ storageFailure: true });
  const handler = attachmentCleanupEndpoint(() => f.client, () => secret);
  assert((await handler(request("cleanup"))).status === 401);
  assert(f.calls.length === 0);
  const res = await handler(request("cleanup", {}, { Authorization: `Bearer ${secret}` }));
  assert((await res.json()).pending_retry === 1);
  assert(f.calls.map((c) => c.name).join(",") === "attachment_cleanup_batch,remove");
  const ok = fixture();
  const success = await attachmentCleanupEndpoint(() => ok.client, () => secret)(
    request("cleanup", {}, { Authorization: `Bearer ${secret}` }),
  );
  assert((await success.json()).removed === 1);
  assert(ok.calls.at(-1)?.name === "attachment_deleted");
});

Deno.test("Staff download checks Auth and passes only its verified JWT to the flow-authorized RPC", async () => {
  for (const mode of ["allowed", "invalid", "setup", "outside-flow"]) {
    const f = fixture();
    let flowChecked = false;
    const clients = {
      admin: {
        ...f.client.admin,
        auth: {
          getUser: () =>
            Promise.resolve({
              data: {
                user: mode === "invalid" ? null : { id: item.id, email: "staff@example.invalid" },
              },
              error: null,
            }),
        },
        from: () => ({
          select: () => ({
            eq: () => ({
              maybeSingle: () =>
                Promise.resolve({
                  data: {
                    id: item.id,
                    role: "staff",
                    is_active: true,
                    must_change_password: mode === "setup",
                  },
                  error: null,
                }),
            }),
          }),
        }),
      },
      passwordClient: () => ({
        rpc: (name: string, args: Record<string, unknown>) => {
          assert(name === "attachment_staff_path" && args.p_attachment_id === item.id);
          flowChecked = true;
          return {
            setHeader: (key: string, value: string) => {
              assert(key === "Authorization" && value === "Bearer verified-staff-jwt");
              return Promise.resolve({
                data: mode === "outside-flow" ? null : item,
                error: mode === "outside-flow" ? {} : null,
              });
            },
          };
        },
      }),
    } as unknown as Clients;
    const res = await attachmentEndpoint(() => clients)(request("staff-view", {
      attachment_id: item.id,
      actor_id: "caller-cannot-choose",
      file_path: "other-request/file.pdf",
    }, { Authorization: "Bearer verified-staff-jwt" }));
    assert(res.status === (mode === "allowed" ? 200 : mode === "invalid" ? 401 : 403));
    assert(flowChecked === ["allowed", "outside-flow"].includes(mode));
    assert(f.calls.some((c) => c.name === "sign") === (mode === "allowed"));
  }
});

Deno.test("Completed claim upload uses the same signature check, reservation and finalize flow", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture();
  const data = form("authorization.pdf");
  data.set("comment", "  My representative will bring their ID.  ");
  data.set("file_path", "untrusted/path.pdf");
  const response = await f.endpoint(request("completed-upload", data));
  assert(response.status === 200);
  assert(f.calls[1].args.p_action === "completed-reserve");
  assert(f.calls[1].args.p_comment === "My representative will bring their ID.");
  assert(
    f.calls[2].args.path === item.file_path && f.calls[2].args.contentType === "application/pdf",
  );
  assert(f.calls[3].name === "attachment_finalize");
  assert(!JSON.stringify(await response.json()).includes("file_path"));
  const bad = form("fake.jpg");
  bad.set("comment", "Claim instructions");
  assert((await f.endpoint(request("completed-upload", bad))).status === 400);
});

Deno.test("Completed text-only comment requires reference authorization and no Storage access", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture({ completedComment: true });
  const body = {
    reference: "EVSU-ABCD-EFGH-JKLM",
    device_id: item.id,
    comment: "Claim instructions",
  };
  const response = await f.endpoint(request("completed-comment", body));
  assert(response.status === 200 && (await response.json()).saved === true);
  assert(f.calls.map((c) => c.name).join(",") === "attachment_rate_limit,attachment_student");
  assert(
    f.calls[1].args.p_action === "completed-comment" && f.calls[1].args.p_comment === body.comment,
  );
  for (const comment of ["", " ", "x".repeat(2001), null]) {
    assert((await f.endpoint(request("completed-comment", { ...body, comment }))).status === 400);
  }
  const denied = fixture({ denied: true });
  assert((await denied.endpoint(request("completed-comment", body))).status === 400);
});

Deno.test("Claim upload cannot publish when release wins the race", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture({ finalizeFailure: true });
  const data = form();
  data.set("comment", "Claim instructions");
  assert((await f.endpoint(request("completed-upload", data))).status === 400);
  assert(f.calls.at(-1)?.name === "attachment_finalize");
  assert(f.calls.every((c) => c.name !== "remove"));
});

Deno.test("Empty attachment list succeeds with the same normalized reference authorization as upload", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture({ list: true });
  const res = await f.endpoint(request("list", {
    reference: "  evsu-abcd-efgh-jklm  ",
    device_id: item.id,
  }));
  assert(res.status === 200 && (await res.json()).files.length === 0);
  assert(f.calls[0].name === "attachment_rate_limit");
  assert(f.calls[1].name === "attachment_student");
  assert(f.calls[1].args.p_reference === "EVSU-ABCD-EFGH-JKLM");
  assert(f.calls[1].args.p_action === "list");
  assert(!f.calls.some((c) => ["upload", "sign", "remove"].includes(c.name)));
  assert(f.logs.length === 0);
});

Deno.test("Attachment failures log private reason codes and keep public errors generic", async () => {
  for (const mode of ["secret", "ip", "rpc", "storage", "denied", "limit"] as const) {
    Deno.env.set("STUDENT_VERIFICATION_SECRET", mode === "secret" ? "" : secret);
    const f = fixture({
      rpcFailure: mode === "rpc" ? "attachment_student" : undefined,
      storageFailure: mode === "storage",
      denied: mode === "denied",
      throttle: mode === "limit",
    });
    const res = await f.endpoint(
      request(
        mode === "storage" ? "upload" : "list",
        mode === "storage" ? form() : { reference: "PRIVATE_REFERENCE", device_id: item.id },
        mode === "ip" ? { "cf-connecting-ip": "" } : {},
      ),
    );
    assert(res.status === (["denied", "limit"].includes(mode) ? 400 : 503));
    const body = await res.text();
    assert(!/PRIVATE|PGRST|Bucket|secret|managed_ip/.test(body));
    assert(f.logs.length === 1);
    const saved = JSON.stringify(f.logs);
    assert(!/PRIVATE|receipt.pdf|192.0.2.2|file_path/.test(saved));
    assert(
      f.logs[0].p_reason === {
        secret: "missing_or_short_verification_secret",
        ip: "missing_or_invalid_managed_ip",
        rpc: "PGRST202",
        storage: "bucket_not_found",
        denied: "reference_limit_or_state_denied",
        limit: "ip_rate_limited",
      }[mode],
    );
    assert(f.logs[0].p_action === (mode === "storage" ? "attachment_upload" : "attachment_list"));
  }
});

Deno.test("A missing diagnostics migration does not replace the original generic failure", async () => {
  Deno.env.set("STUDENT_VERIFICATION_SECRET", secret);
  const f = fixture({ rpcFailure: "attachment_rate_limit", diagnosticFailure: true });
  const res = await f.endpoint(request("list", { reference: "PRIVATE_REFERENCE" }));
  assert(res.status === 503);
  assert(f.logs.length === 1 && f.logs[0].p_reason === "PGRST202");
  assert(!(await res.text()).includes("PGRST"));
});

Deno.test("Attachment preflight supports separate exact development origins", async () => {
  Deno.env.set("ALLOWED_WEB_ORIGINS", "https://school.invalid");
  Deno.env.set("DEVELOPMENT_WEB_ORIGINS", "http://localhost:7357");
  try {
    const handler = attachmentEndpoint(() => {
      throw new Error("Must not initialize");
    });
    for (
      const origin of ["http://localhost:7357", "https://school.invalid", "http://localhost:7358"]
    ) {
      const res = await handler(
        new Request("https://test.invalid", {
          method: "OPTIONS",
          headers: { Origin: origin },
        }),
      );
      assert(res.status === (origin.endsWith("7358") ? 403 : 204));
      assert(
        res.headers.get("Access-Control-Allow-Origin") === (res.status === 204 ? origin : null),
      );
    }
  } finally {
    Deno.env.delete("DEVELOPMENT_WEB_ORIGINS");
  }
});
