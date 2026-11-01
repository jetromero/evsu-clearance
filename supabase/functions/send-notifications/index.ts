import { notificationWorker } from "../_shared/notifications.ts";

Deno.serve(notificationWorker(false));
