import {
  type Clients,
  corsForOrigin,
  createClients,
  HttpError,
  readBody,
  requireActor,
} from "./platform.ts";
import { clientIp, identityHash, lookupFailure } from "./student_identity.ts";

const bucket = "request-attachments";
export const maxFileSize = 5 * 1024 * 1024;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Item = { id: string; file_path: string };

// Extension AND signature must agree. Never trust a browser's Content-Type.
// These are format checks, not an antivirus scanner or a full document parser.
export function validateAttachment(name: string, bytes: Uint8Array) {
  if (!name || name.length > 200 || /[\x00-\x1f\x7f/\\]/.test(name)) {
    throw new HttpError(400, "Use a file name of 1 to 200 characters without path separators.");
  }
  if (!bytes.length || bytes.length > maxFileSize) {
    throw new HttpError(400, "Each file must be between 1 byte and 5 MB.");
  }
  const extension = name.split(".").pop()?.toLowerCase();
  const starts = (values: number[]) => values.every((value, i) => bytes[i] === value);
  if (["jpg", "jpeg"].includes(extension ?? "") && starts([0xff, 0xd8, 0xff])) {
    return { extension: "jpg", mime: "image/jpeg" };
  }
  if (extension === "png" && starts([137, 80, 78, 71, 13, 10, 26, 10])) {
    return { extension: "png", mime: "image/png" };
  }
  if (extension === "pdf" && starts([37, 80, 68, 70, 45])) {
    return { extension: "pdf", mime: "application/pdf" };
  }
  throw new HttpError(400, "Choose a JPG, PNG, or PDF whose contents match its extension.");
}

// Bound allocation even when Content-Length is missing or dishonest. Leave a
// small allowance for multipart fields, headers and boundaries, not another file.
export async function uploadForm(req: Request): Promise<FormData> {
  const limit = maxFileSize + 16384;
  if (Number(req.headers.get("Content-Length")) > limit) {
    await req.body?.cancel();
    throw new HttpError(413, "Upload is too large.");
  }
  const reader = req.body?.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  if (!reader) throw new HttpError(400, "Choose a file.");
  try {
    while (true) {
      const chunk = await reader.read();
      if (chunk.done) break;
      size += chunk.value.byteLength;
      if (size > limit) {
        await reader.cancel();
        throw new HttpError(413, "Upload is too large.");
      }
      chunks.push(chunk.value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  try {
    return await new Response(bytes, {
      headers: { "Content-Type": req.headers.get("Content-Type") ?? "" },
    }).formData();
  } catch {
    throw new HttpError(400, "Send a multipart form with one file.");
  }
}

async function rpc(clients: Clients, name: string, args: Record<string, unknown> = {}) {
  const { data, error } = await clients.admin.rpc(name, args);
  if (error) throw new HttpError(503, "Attachment service is unavailable. Try again later.");
  return data;
}

async function removeObject(clients: Clients, item: Item) {
  const { error } = await clients.admin.storage.from(bucket).remove([item.file_path]);
  if (error) return false; // The deleting row remains for the next cron retry.
  return await rpc(clients, "attachment_deleted", { p_id: item.id }) === true;
}

export function attachmentEndpoint(factory: () => Clients = createClients) {
  return async (req: Request): Promise<Response> => {
    const cors = corsForOrigin(req.headers.get("Origin"));
    const reply = (body: unknown, status = 200) =>
      Response.json(body, {
        status,
        headers: { ...(cors ?? corsForOrigin(null)), "Cache-Control": "no-store" },
      });
    if (!cors) return reply({ message: "This website is not allowed." }, 403);
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    try {
      if (req.method !== "POST") throw new HttpError(405, "Use POST.");
      const action = new URL(req.url).searchParams.get("action");
      if (
        ![
          "upload",
          "list",
          "remove",
          "view",
          "staff-view",
          "completed-comment",
          "completed-upload",
          "completed-list",
        ].includes(action ?? "")
      ) {
        throw new HttpError(400, "Choose a valid attachment operation.");
      }
      const clients = factory();
      let item: Item;
      if (action === "staff-view") {
        const actor = await requireActor(req, clients);
        if (actor.must_change_password || actor.is_recovery) {
          throw new HttpError(403, "Complete password setup first.");
        }
        const body = await readBody(req);
        if (typeof body.attachment_id !== "string" || !uuid.test(body.attachment_id)) {
          throw new HttpError(400, "Attachment unavailable.");
        }
        // Dedicated anon-key client with the verified staff JWT for SQL RLS;
        // never put that JWT on the privileged Storage client.
        const staff = clients.passwordClient();
        const { data, error } = await staff.rpc("attachment_staff_path", {
          p_attachment_id: body.attachment_id,
        }).setHeader("Authorization", req.headers.get("Authorization")!);
        if (error || !data?.file_path) throw new HttpError(403, "Attachment unavailable.");
        item = data;
      } else {
        const secret = Deno.env.get("STUDENT_VERIFICATION_SECRET") ?? "";
        if (secret.length < 32) {
          throw new HttpError(503, "Student services are temporarily unavailable.");
        }
        const ipHash = await identityHash(secret, "ip", clientIp(req));
        if (!await rpc(clients, "attachment_rate_limit", { p_ip_hash: ipHash })) {
          throw new HttpError(400, lookupFailure);
        }
        let body: Record<string, unknown>;
        let bytes: Uint8Array | undefined;
        let format: ReturnType<typeof validateAttachment> | undefined;
        const uploading = action === "upload" || action === "completed-upload";
        if (uploading) {
          const form = await uploadForm(req);
          if (form.has("website") && form.getAll("website").some((v) => v !== "")) {
            throw new HttpError(400, "The request could not be accepted.");
          }
          const files = form.getAll("file");
          if (
            files.length !== 1 || !(files[0] instanceof File) ||
            [...form.entries()].some(([key, value]) => key !== "file" && value instanceof File)
          ) {
            throw new HttpError(400, "Choose exactly one file.");
          }
          const file = files[0];
          bytes = new Uint8Array(await file.arrayBuffer());
          format = validateAttachment(file.name, bytes);
          body = {
            reference: form.get("reference"),
            device_id: form.get("device_id"),
            name: file.name,
            comment: form.get("comment"),
          };
        } else body = await readBody(req);
        if (body.website !== undefined && body.website !== "") {
          throw new HttpError(400, "The request could not be accepted.");
        }
        // Claim instructions stay inside the system. Paths, request IDs and
        // uploader identity always come from the authorized database reservation.
        if (action === "completed-comment" || action === "completed-upload") {
          if (
            typeof body.comment !== "string" || !body.comment.trim() ||
            body.comment.trim().length > 2000
          ) {
            throw new HttpError(400, "Enter a comment of 1 to 2000 characters.");
          }
        }
        const device = typeof body.device_id === "string" && uuid.test(body.device_id)
          ? body.device_id.toLowerCase()
          : "missing";
        const reference = typeof body.reference === "string" && body.reference.length <= 80
          ? body.reference.trim().toUpperCase()
          : "";
        const attachmentId = typeof body.attachment_id === "string" && uuid.test(body.attachment_id)
          ? body.attachment_id
          : null;
        const result = await rpc(clients, "attachment_student", {
          p_reference: reference,
          p_ip_hash: ipHash,
          p_device_hash: await identityHash(secret, "device", device),
          p_action: action === "upload"
            ? "reserve"
            : action === "completed-upload"
            ? "completed-reserve"
            : action,
          p_attachment_id: attachmentId,
          p_name: body.name ?? null,
          p_size: bytes?.length ?? null,
          p_extension: format?.extension ?? null,
          ...((action === "completed-comment" || action === "completed-upload")
            ? { p_comment: (body.comment as string).trim() }
            : {}),
        });
        if (result?.error === "A request can have at most 10 files.") {
          throw new HttpError(400, result.error);
        }
        if (action === "list" && Array.isArray(result?.files)) return reply(result);
        if (action === "completed-list" && Array.isArray(result?.comments)) return reply(result);
        if (action === "completed-comment" && result?.saved === true) return reply(result);
        if (!result?.file_path) throw new HttpError(400, lookupFailure);
        item = result;
        if (uploading) {
          const { error } = await clients.admin.storage.from(bucket).upload(
            item.file_path,
            bytes!,
            {
              contentType: format!.mime,
              cacheControl: "0",
              upsert: false,
            },
          );
          // If upload or finalize loses its response, keep its reservation. The
          // worker reconciles it; never delete a possibly finalized attachment.
          if (error) throw new HttpError(503, "Upload could not finish. Try again later.");
          if (!await rpc(clients, "attachment_finalize", { p_id: item.id })) {
            throw new HttpError(400, "This request can no longer accept the upload.");
          }
          return reply({ id: item.id, uploaded: true });
        }
        if (action === "remove") {
          const deleted = await removeObject(clients, item);
          return reply({ removed: deleted, queued: !deleted }, deleted ? 200 : 202);
        }
      }
      const { data, error } = await clients.admin.storage.from(bucket).createSignedUrl(
        item.file_path,
        60,
        { download: true },
      );
      if (error || !data?.signedUrl) throw new HttpError(503, "File is temporarily unavailable.");
      return reply({ url: data.signedUrl, expires_in: 60 });
    } catch (error) {
      // No references, original names, tokens, paths or raw provider errors in logs.
      return reply({
        message: error instanceof HttpError ? error.message : "Attachment service is unavailable.",
      }, error instanceof HttpError ? error.status : 503);
    }
  };
}

export function attachmentCleanupEndpoint(
  factory: () => Clients = createClients,
  getSecret = () => Deno.env.get("NOTIFICATION_WORKER_SECRET"),
) {
  return async (req: Request): Promise<Response> => {
    if (req.method !== "POST") return Response.json({ message: "Use POST." }, { status: 405 });
    const secret = getSecret();
    if (!secret || req.headers.get("Authorization") !== `Bearer ${secret}`) {
      return Response.json({ message: "Unauthorized." }, { status: 401 });
    }
    try {
      const clients = factory();
      const items: Item[] = await rpc(clients, "attachment_cleanup_batch");
      let removed = 0;
      for (const item of items) if (await removeObject(clients, item)) removed++;
      return Response.json({ removed, pending_retry: items.length - removed });
    } catch {
      return Response.json({ message: "Cleanup unavailable; retry next run." }, { status: 503 });
    }
  };
}
