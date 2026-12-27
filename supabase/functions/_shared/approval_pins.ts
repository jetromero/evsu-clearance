import {
  type Clients,
  HttpError,
  optionalUuid,
  readBody,
  requireActor,
} from "./platform.ts";
import { sendEmail } from "./email.ts";

export async function approvalPinAction(req: Request, clients: Clients, sender = sendEmail) {
  const actor = await requireActor(req, clients);
  if (actor.must_change_password || actor.is_recovery) {
    throw new HttpError(403, "Complete password setup first.");
  }
  const body = await readBody(req);
  const request = optionalUuid(body.request_id, "request");
  if (!request || !["verify", "approve", "confirm", "release"].includes(String(body.action))) {
    throw new HttpError(400, "Choose a valid action.");
  }
  // Decode session binding only AFTER getUser has verified the exact JWT.
  const token = req.headers.get("Authorization")!.split(/\s+/)[1];
  const encoded = token.split(".")[1].replaceAll("-", "+").replaceAll("_", "/");
  const claims = JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, "=")));
  if (typeof claims.session_id !== "string") throw new HttpError(401, "Sign in again.");
  const sample = new Uint32Array(1);
  do {
    crypto.getRandomValues(sample);
  } while (sample[0] >= Math.floor(0x100000000 / 1000000) * 1000000);
  const pin = (sample[0] % 1000000).toString().padStart(6, "0");
  const { data, error } = await clients.admin.rpc("issue_approval_pin", {
    p_profile: actor.id,
    p_request: request,
    p_action: body.action,
    p_code: pin,
    p_session: claims.session_id,
  });
  if (error) throw new HttpError(403, "This action is unavailable. Refresh the request.");
  if (data?.error) throw new HttpError(429, "Wait 60 seconds before requesting another PIN.");
  // The PIN is transient; PostgreSQL stores only a salted bcrypt hash.
  // Recipients are resolved by the server, never supplied by the caller.
  try {
    await sender({
      to: data.email,
      subject: "EVSU Clearance approval PIN",
      text: `Your PIN for ${body.action} is ${pin}. It expires in 10 minutes. Do not share it.`,
      idempotencyKey: `approval-pin/${data.id}`,
    });
  } catch {
    throw new HttpError(503, "Could not send the PIN. Wait 60 seconds and try again.");
  }
  return { sent: true, expires_in: 600 };
}


