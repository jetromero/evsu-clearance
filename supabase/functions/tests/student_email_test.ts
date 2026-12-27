import { renderStudentEmail, studentEmailFooter } from "../_shared/student_email.ts";
import { type Delivery, sendDelivery } from "../_shared/notifications.ts";
function assert(value: unknown): asserts value {
  if (!value) throw new Error("Assertion failed");
}
const event = {
  action: "submitted",
  reference: "EVSU-TEST",
  role: "Head/SASO",
  step: 1,
  total: 3,
  next_role: "Librarian Designate",
};
Deno.test("Every student event has safe matching HTML/text, status, reference, next step and footer", () => {
  for (
    const action of ["submitted", "verified", "approved", "rejected", "confirmed", "resubmitted"]
  ) {
    const mail = renderStudentEmail({
      ...event,
      action,
      ...{
        birthdate: "2000-01-02",
        student_id: "PRIVATE-ID",
        email: "private@example.invalid",
        staff_name: "Private Staff",
        remarks: "Private rejection reason",
      },
    });
    for (const body of [mail.text, mail.html]) {
      assert(
        body.includes(event.reference) && body.includes("Status:") && body.includes("Next step:"),
      );
      assert(body.includes("reference number"));
      assert(!body.includes("birthdate") && !body.includes("Student ID"));
      for (
        const secret of [
          "2000-01-02",
          "PRIVATE-ID",
          "private@example.invalid",
          "Private Staff",
          "Private rejection reason",
        ]
      ) assert(!body.includes(secret));
    }
    assert(mail.text.endsWith(studentEmailFooter));
    assert(!/<a\b|href=|<button\b/i.test(mail.html));
    assert(mail.html.includes("#800000") && mail.html.includes("#FAF9F5"));
    if (action === "approved") assert(mail.text.includes("Head/SASO approved - step 1 of 3"));
    if (action === "rejected") {
      assert(mail.text.includes("Open the app to see the reason and resubmit."));
    }
  }
});
Deno.test("Final approval combines step progress and waiting for Registrar in one email", () => {
  const mail = renderStudentEmail({ ...event, action: "approved", step: 3, next_role: null });
  assert(mail.text.includes("step 3 of 3. All signatories approved"));
  assert(mail.text.includes("waiting for Registrar final confirmation"));
});
Deno.test("Dynamic role and reference text are escaped in HTML", () => {
  const mail = renderStudentEmail({
    ...event,
    action: "approved",
    role: "<img src=x>",
    reference: "EVSU-<x>&",
  });
  assert(!mail.html.includes("<img") && mail.html.includes("&lt;img src=x&gt;"));
  assert(mail.html.includes("EVSU-&lt;x&gt;&amp;"));
});
Deno.test("Student transport ignores generic copy and keeps the same idempotency key on retries", async () => {
  Deno.env.set("RESEND_API_KEY", "test");
  Deno.env.set("NOTIFICATION_FROM_EMAIL", "test@example.invalid");
  const row: Delivery = {
    id: "event-id",
    lease_id: "lease",
    channel: "email",
    notification_type: "request_status",
    recipient: "student@example.invalid",
    profile_id: null,
    request_id: "request",
    title: "Private Staff",
    body: "Private rejection reason",
    student_email: event,
  };
  const payloads: string[] = [];
  try {
    for (let i = 0; i < 2; i++) {
      await sendDelivery(row, async (_, init) => {
        assert(new Headers(init?.headers).get("Idempotency-Key") === "clearance/event-id");
        const mail = JSON.parse(String(init?.body));
        assert(mail.html && mail.text && mail.to[0] === row.recipient);
        assert(!mail.text.includes("Private") && !mail.subject.includes("Private"));
        assert(!mail.html.includes(row.recipient));
        payloads.push(String(init?.body));
        return Response.json({ id: "sent" });
      });
    }
    assert(payloads[0] === payloads[1]);
  } finally {
    Deno.env.delete("RESEND_API_KEY");
    Deno.env.delete("NOTIFICATION_FROM_EMAIL");
  }
});
