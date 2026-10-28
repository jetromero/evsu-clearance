import { completePasswordChange } from "../_shared/handlers.ts";
import { endpoint } from "../_shared/platform.ts";

Deno.serve(endpoint(completePasswordChange));
