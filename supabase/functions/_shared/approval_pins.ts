import { type Clients, HttpError, optionalUuid, readBody, requireActor } from "./platform.ts";
import { emailProviderName, sendEmail } from "./email.ts";
import { approvalPinFailure } from "./approval_pin_diagnostics.ts";

export async function approvalPinAction(req: Request, clients: Clients, sender = sendEmail) {
  const context = {
    actor_id: null as string | null,
    request_id: null as string | null,
    action: null as string | null,
    stage: "authenticate",
  };
  try {
    const actor = await requireActor(req, clients);
    context.actor_id = actor.id;
    if (actor.must_change_password || actor.is_recovery) {
      throw new HttpError(403, "Complete password setup first.");
    }
    const body = await readBody(req);
    context.stage = "validate";
    const request = optionalUuid(body.request_id, "request");
    if (!request || !["verify", "approve", "confirm", "release"].includes(String(body.action))) {
      throw new HttpError(400, "Choose a valid action.");
    }
    context.request_id = request;
    context.action = String(body.action);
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
    context.stage = "issue";
    const { data, error } = await clients.admin.rpc("issue_approval_pin", {
      p_profile: actor.id,
      p_request: request,
      p_action: body.action,
      p_code: pin,
      p_session: claims.session_id,
    });
    if (error) throw error;
    if (data?.error) {
      context.stage = "cooldown";
      await approvalPinFailure(clients, context, { code: "pin_cooldown", status: 429 });
      throw new HttpError(
        429,
        "Wait 60 seconds before requesting another PIN, including after another action.",
      );
    }
    if (!data?.id || typeof data.email !== "string") throw { code: "invalid_pin_issue_response" };
    // The PIN is transient; PostgreSQL stores only a salted bcrypt hash.
    // Recipients are resolved by the server, never supplied by the caller.
    context.stage = "email";
    await sender({
      to: data.email,
      subject: "EVSU Clearance approval PIN",
      text: `Your PIN for ${body.action} is ${pin}. It expires in 10 minutes. Do not share it.`,
      idempotencyKey: `approval-pin/${data.id}`,
    });
    console.info(
      "approval_pin_email_accepted",
      JSON.stringify({
        actor_id: actor.id,
        request_id: request,
        action: body.action,
        provider: emailProviderName(),
      }),
    );
    return { sent: true, expires_in: 600 };
  } catch (error) {
    if (context.stage === "cooldown") throw error;
    await approvalPinFailure(clients, context, error);
    if (context.stage === "authenticate" || context.stage === "validate") {
      if (error instanceof HttpError) throw error;
    }
    throw new HttpError(503, "We couldn't send the PIN. Try again.");
  }
}
