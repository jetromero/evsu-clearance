import { emailAddress, EmailError, sendEmail } from "./email.ts";
import { type Clients, HttpError, readBody, requireActor } from "./platform.ts";

export async function sendTestEmail(req: Request, clients: Clients, sender = sendEmail) {
  await requireActor(req, clients, true);
  const body = await readBody(req);
  let to: string;
  try {
    to = emailAddress(body.to);
  } catch {
    throw new HttpError(400, "Enter one valid recipient email address.");
  }
  try {
    await sender({
      to,
      subject: "EVSU Clearance test email",
      text:
        "This is a test email from EVSU Ormoc Student Clearance. The configured email provider accepted the test request. No student information is included.",
      idempotencyKey: `test/${crypto.randomUUID()}`,
    });
  } catch (error) {
    const code = error instanceof EmailError ? error.message : "email_delivery_unavailable";
    throw new HttpError(503, `Test email could not be sent (${code}). Check the email settings.`);
  }
  return {
    accepted: true,
    message: "Email provider accepted the test. Check the recipient's inbox and spam folder.",
  };
}
