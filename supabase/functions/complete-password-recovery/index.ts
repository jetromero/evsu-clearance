import { endpoint } from "../_shared/platform.ts";
import { completePasswordRecovery } from "../_shared/recovery.ts";

Deno.serve(endpoint(completePasswordRecovery));
