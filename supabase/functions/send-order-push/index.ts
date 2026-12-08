import { createClient } from "npm:@supabase/supabase-js@2";

type NotificationRow = {
  id: string;
  user_id: string;
  order_id: string;
  title: string;
  body: string;
  payload: Record<string, unknown>;
};

type FcmServiceAccount = {
  client_email: string;
  private_key: string;
  project_id: string;
};

const jsonResponse = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function decodeBase64(value: string): Uint8Array {
  const binary = atob(value);
  return Uint8Array.from(binary, (character) => character.charCodeAt(0));
}

async function createFcmAccessToken(
  account: FcmServiceAccount,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const encodedHeader = base64Url(
    new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT" })),
  );
  const encodedClaims = base64Url(
    new TextEncoder().encode(
      JSON.stringify({
        iss: account.client_email,
        scope: "https://www.googleapis.com/auth/firebase.messaging",
        aud: "https://oauth2.googleapis.com/token",
        iat: now,
        exp: now + 3600,
      }),
    ),
  );
  const unsignedToken = `${encodedHeader}.${encodedClaims}`;
  const privateKey = account.private_key
    .replaceAll("\\n", "\n")
    .replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const signingKey = await crypto.subtle.importKey(
    "pkcs8",
    decodeBase64(privateKey),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    signingKey,
    new TextEncoder().encode(unsignedToken),
  );
  const assertion = `${unsignedToken}.${base64Url(new Uint8Array(signature))}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const result = await response.json();
  if (!response.ok || typeof result.access_token !== "string") {
    throw new Error(`FCM OAuth token request failed (${response.status})`);
  }
  return result.access_token;
}

async function sendToFcm(
  projectId: string,
  accessToken: string,
  token: string,
  notification: NotificationRow,
): Promise<{ sent: boolean; invalidToken: boolean; error?: string }> {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          notification: {
            title: notification.title,
            body: notification.body,
          },
          data: {
            ...Object.fromEntries(
              Object.entries(notification.payload).map(([key, value]) => [
                key,
                String(value),
              ]),
            ),
            notificationId: notification.id,
            orderId: notification.order_id,
            targetScreen: "tracking",
          },
          android: {
            priority: "HIGH",
            notification: {
              channel_id: "order_updates",
              tag: notification.id,
            },
          },
          apns: {
            headers: { "apns-priority": "10" },
            payload: {
              aps: { sound: "default", threadId: notification.order_id },
            },
          },
        },
      }),
    },
  );
  const result = await response.json().catch(() => ({}));
  if (response.ok) return { sent: true, invalidToken: false };

  const details = result?.error?.details;
  const errorCode = Array.isArray(details) ? details.find(
    (detail: { errorCode?: string }) => detail.errorCode,
  )?.errorCode : undefined;
  return {
    sent: false,
    invalidToken: errorCode === "UNREGISTERED" || response.status === 404,
    error: `FCM send failed (${response.status})`,
  };
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const dispatchSecret = Deno.env.get("ORDER_PUSH_DISPATCH_SECRET");
  if (!supabaseUrl || !serviceRoleKey) {
    console.error("Missing Supabase Edge Function environment");
    return jsonResponse(500, { error: "Push service is not configured" });
  }
  if (!dispatchSecret ||
      request.headers.get("X-Order-Push-Secret") !== dispatchSecret) {
    return jsonResponse(401, { error: "Unauthorized" });
  }

  const client = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const body = await request.json();
    const notificationId = body?.notificationId;
    if (typeof notificationId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
          .test(notificationId)) {
      return jsonResponse(400, { error: "notificationId is required" });
    }

    const { data: claimedRows, error: claimError } = await client.rpc(
      "claim_order_notification_push",
      { p_notification_id: notificationId },
    );
    if (claimError) throw claimError;
    const notification = (claimedRows as NotificationRow[] | null)?.[0];
    if (!notification) return jsonResponse(202, { status: "already_claimed" });

    let deliveryState: "sent" | "failed" | "skipped" = "failed";
    let failureReason: string | null = null;
    try {
      const { data: tokens, error: tokenError } = await client
        .from("user_push_tokens")
        .select("token")
        .eq("user_id", notification.user_id);
      if (tokenError) throw tokenError;
      if (!tokens?.length) {
        deliveryState = "skipped";
      } else {
        const accountValue = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
        if (!accountValue) throw new Error("FCM service account is not configured");
        const account = JSON.parse(accountValue) as FcmServiceAccount;
        const projectId = account.project_id;
        if (!account.client_email || !account.private_key || !projectId) {
          throw new Error("FCM service account fields are incomplete");
        }

        const { data: knownDeliveries, error: deliveryReadError } = await client
          .from("order_notification_push_deliveries")
          .select("token,delivery_status,attempts")
          .eq("notification_id", notification.id);
        if (deliveryReadError) throw deliveryReadError;

        const deliveries = new Map(
          knownDeliveries?.map((row) => [row.token, row]) ?? [],
        );
        const accessToken = await createFcmAccessToken(account);
        let failedCount = 0;
        let sentCount = 0;
        for (const { token } of tokens) {
          const previous = deliveries.get(token);
          if (previous?.delivery_status === "sent" ||
              previous?.delivery_status === "invalid") {
            if (previous.delivery_status === "sent") sentCount++;
            continue;
          }

          const { error: deliveryUpsertError } = await client
            .from("order_notification_push_deliveries")
            .upsert(
            { notification_id: notification.id, token },
            { onConflict: "notification_id,token", ignoreDuplicates: true },
          );
          if (deliveryUpsertError) throw deliveryUpsertError;
          const result = await sendToFcm(
            projectId,
            accessToken,
            token,
            notification,
          );
          const attempts = (previous?.attempts ?? 0) + 1;
          if (result.sent) {
            sentCount++;
            const { error: deliveryUpdateError } = await client
              .from("order_notification_push_deliveries")
              .update({
                delivery_status: "sent",
                attempts,
                updated_at: new Date().toISOString(),
                last_error: null,
              })
              .eq("notification_id", notification.id)
              .eq("token", token);
            if (deliveryUpdateError) throw deliveryUpdateError;
          } else if (result.invalidToken) {
            const { error: deliveryUpdateError } = await client
              .from("order_notification_push_deliveries")
              .update({
                delivery_status: "invalid",
                attempts,
                updated_at: new Date().toISOString(),
                last_error: result.error,
              })
              .eq("notification_id", notification.id)
              .eq("token", token);
            if (deliveryUpdateError) throw deliveryUpdateError;
            const { error: tokenDeleteError } = await client
              .from("user_push_tokens")
              .delete()
              .eq("token", token);
            if (tokenDeleteError) throw tokenDeleteError;
          } else {
            failedCount++;
            const { error: deliveryUpdateError } = await client
              .from("order_notification_push_deliveries")
              .update({
                attempts,
                updated_at: new Date().toISOString(),
                last_error: result.error,
              })
              .eq("notification_id", notification.id)
              .eq("token", token);
            if (deliveryUpdateError) throw deliveryUpdateError;
          }
        }
        deliveryState = failedCount > 0
          ? "failed"
          : sentCount > 0
          ? "sent"
          : "skipped";
        if (failedCount > 0) {
          failureReason = `${failedCount} device push delivery attempt(s) failed`;
        }
      }
    } catch (error) {
      failureReason = error instanceof Error ? error.message : String(error);
      console.error("Order push dispatch failed", {
        notificationId,
        error: failureReason,
      });
    }

    const { error: completionError } = await client.rpc(
      "complete_order_notification_push",
      {
        p_notification_id: notification.id,
        p_result: deliveryState,
        p_error: failureReason,
      },
    );
    if (completionError) throw completionError;
    return jsonResponse(deliveryState === "failed" ? 503 : 200, {
      status: deliveryState,
    });
  } catch (error) {
    console.error("Order push handler failed", error);
    return jsonResponse(500, { error: "Push dispatch failed" });
  }
});
