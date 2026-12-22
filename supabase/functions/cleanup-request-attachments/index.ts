import { attachmentCleanupEndpoint } from "../_shared/attachments.ts";

Deno.serve(attachmentCleanupEndpoint());
