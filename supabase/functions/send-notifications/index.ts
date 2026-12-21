import { notificationWorker } from "../_shared/notifications.ts";

// Email uses _shared/email.ts; FCM delivery remains in the existing worker.
Deno.serve(notificationWorker(false));
