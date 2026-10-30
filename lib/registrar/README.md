Registrar verification, rejection, and final confirmation screens.

- Only submitted requests appear, oldest first, in pages of 25.
- Verify sends a request to its first configured signatory.
- Reject requires a reason and confirmation; students see the reason in status.
- Database row locks prevent stale screens or simultaneous reviews from changing
  an already verified request. Decisions are audited.
- The Final confirmation button opens requests approved by every signatory.
  Confirm requires a dialog and saves Completed with the server's completion date.
  Completed requests leave the queue and remain available in student status.

See [setup and testing](../../docs/registrar_verification.md).
See [final confirmation setup and testing](../../docs/registrar_final_confirmation.md).
