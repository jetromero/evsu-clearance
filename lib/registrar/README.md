Registrar verification queue and rejection form.

- Only submitted requests appear, oldest first, in pages of 25.
- Verify sends a request to its first configured signatory.
- Reject requires a reason and confirmation; students see the reason in status.
- Database row locks prevent stale screens or simultaneous reviews from changing
  an already verified request. Decisions are audited.

See [setup and testing](../../docs/registrar_verification.md).
Final confirmation is outside this phase.
