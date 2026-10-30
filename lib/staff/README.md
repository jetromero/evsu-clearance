Signatory dashboard and clearance review.

- Pending requests are restricted by database RLS to the logged-in position,
  matching department where required, and the current step. Every earlier step
  must already be approved and Registrar verification must be recorded.
- Review details include student ID, program, term, reference, and saved sequence.
- Approve accepts optional remarks. Reject requires remarks and confirmation.
- The last signatory approval marks the request as awaiting Registrar final
  confirmation; it does not complete the clearance.
- Decisions are audited, double taps are blocked, and stale screens are checked
  against the step displayed when the request was opened.

See [setup and testing](../../docs/staff_dashboard.md).
