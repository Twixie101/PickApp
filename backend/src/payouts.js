import crypto from 'node:crypto';
import express from 'express';
import { ApiFailure, isUuid } from './errors.js';

const providers = new Set(['mtn_momo', 'airtel_money']);
const acceptedStatuses = new Map([
  ['PENDING', 'processing'],
  ['PROCESSING', 'processing'],
  ['ACCEPTED', 'processing'],
  ['SUCCESS', 'paid'],
  ['SUCCESSFUL', 'paid'],
  ['COMPLETED', 'paid'],
  ['PAID', 'paid'],
  ['FAILED', 'failed'],
  ['DECLINED', 'failed'],
  ['REJECTED', 'failed'],
]);

export function payoutConfiguration(env) {
  const provider = typeof env.PAYOUT_PROVIDER === 'string'
    ? env.PAYOUT_PROVIDER.trim().toLowerCase()
    : '';
  const mode = typeof env.PAYOUT_MODE === 'string'
    ? env.PAYOUT_MODE.trim().toLowerCase()
    : 'sandbox';
  if (!providers.has(provider) || !['sandbox', 'live'].includes(mode)) {
    throw new ApiFailure(
      'payout_provider_not_configured',
      'Payout provider and sandbox/live mode must be configured.',
      503,
    );
  }

  const prefix = provider === 'mtn_momo' ? 'MTN_MOMO' : 'AIRTEL_MONEY';
  const endpointName = `${prefix}_PAYOUT_${mode.toUpperCase()}_URL`;
  const endpoint = env[endpointName];
  const apiKey = env[`${prefix}_PAYOUT_API_KEY`];
  const webhookSecret = env[`${prefix}_PAYOUT_WEBHOOK_SECRET`];
  if (
    typeof endpoint !== 'string' ||
    typeof apiKey !== 'string' ||
    !apiKey.trim() ||
    typeof webhookSecret !== 'string' ||
    !webhookSecret.trim()
  ) {
    throw new ApiFailure(
      'payout_provider_not_configured',
      `Configure ${endpointName}, ${prefix}_PAYOUT_API_KEY, and ${prefix}_PAYOUT_WEBHOOK_SECRET.`,
      503,
    );
  }

  let url;
  try {
    url = new URL(endpoint);
  } catch {
    throw new ApiFailure(
      'payout_provider_configuration_invalid',
      'The configured payout endpoint is not a valid URL.',
      500,
    );
  }
  if (
    url.protocol !== 'https:' ||
    url.username ||
    url.password
  ) {
    throw new ApiFailure(
      'payout_provider_configuration_invalid',
      'Payout endpoints must use HTTPS and must not contain embedded credentials.',
      500,
    );
  }

  return {
    provider,
    mode,
    endpoint: url.toString(),
    apiKey: apiKey.trim(),
    webhookSecret: webhookSecret.trim(),
  };
}

function providerStatus(value) {
  return typeof value === 'string'
    ? acceptedStatuses.get(value.trim().toUpperCase())
    : undefined;
}

function providerReference(body) {
  for (const field of ['reference', 'transactionId', 'providerReference']) {
    const value = body[field];
    if (typeof value === 'string' && value.trim()) return value.trim().slice(0, 200);
  }
  return null;
}

async function sendPayout({ payout, orderId, phone, config, fetchImpl }) {
  const amount = Number(payout.net_amount_zmw ?? payout.amount_zmw);
  if (!Number.isFinite(amount) || amount <= 0) {
    throw new ApiFailure(
      'invalid_payout_amount',
      'The payout amount is invalid. No transfer was sent.',
      409,
    );
  }

  const idempotencyKey = payout.provider_idempotency_key;
  if (typeof idempotencyKey !== 'string' || !idempotencyKey) {
    throw new ApiFailure(
      'payout_idempotency_unavailable',
      'The payout could not be safely retried. Contact support.',
      500,
    );
  }

  const response = await fetchImpl(config.endpoint, {
    method: 'POST',
    headers: {
      authorization: `Bearer ${config.apiKey}`,
      'content-type': 'application/json',
      'x-idempotency-key': idempotencyKey,
    },
    body: JSON.stringify({
      orderId,
      payoutId: payout.id,
      payeeType: payout.payee_type,
      amount,
      currency: 'ZMW',
      phone,
      idempotencyKey,
    }),
    signal: AbortSignal.timeout(20000),
  });

  const responseText = await response.text();
  let result;
  try {
    result = responseText ? JSON.parse(responseText) : {};
  } catch {
    result = null;
  }
  if (!response.ok) {
    throw new ApiFailure(
      'payout_provider_rejected',
      'The payout service did not accept the transfer. Check payout status before retrying.',
      response.status >= 500 ? 503 : 502,
    );
  }
  if (!result || typeof result !== 'object' || Array.isArray(result)) {
    throw new ApiFailure(
      'invalid_payout_provider_response',
      'The payout service returned an invalid response. Check payout status before retrying.',
      502,
    );
  }

  const status = providerStatus(result.status);
  if (!status) {
    throw new ApiFailure(
      'invalid_payout_provider_status',
      'The payout service returned an unrecognized status. Check payout status before retrying.',
      502,
    );
  }
  return {
    status,
    reference: providerReference(result),
  };
}

function verifyPayoutWebhook(req, secret, headerName) {
  const supplied = req.get(headerName);
  const expected = crypto
    .createHmac('sha256', secret)
    .update(JSON.stringify(req.body))
    .digest('hex');
  const suppliedBuffer =
    typeof supplied === 'string' && /^[\da-f]+$/i.test(supplied)
      ? Buffer.from(supplied, 'hex')
      : Buffer.alloc(0);
  const expectedBuffer = Buffer.from(expected, 'hex');
  if (
    suppliedBuffer.length !== expectedBuffer.length ||
    !crypto.timingSafeEqual(suppliedBuffer, expectedBuffer)
  ) {
    throw new ApiFailure(
      'invalid_payout_webhook_signature',
      'Payout callback signature verification failed.',
      401,
    );
  }
}

export function createPayoutRouter({ repository, env, fetchImpl = fetch }) {
  const router = express.Router();

  router.post('/orders/:orderId/release', async (req, res, next) => {
    try {
      const { orderId } = req.params;
      if (!isUuid(orderId)) {
        throw new ApiFailure('invalid_order_id', 'A valid order ID is required.', 400);
      }

      await repository.requireAdmin(req.get('authorization'));
      const order = await repository.getOrder(orderId);
      if (!order) {
        throw new ApiFailure('order_not_found', 'The order was not found.', 404);
      }
      if (
        String(order.payment_status).toLowerCase() !== 'paid' ||
        String(order.delivery_status).toLowerCase() !== 'delivered'
      ) {
        throw new ApiFailure(
          'payout_order_not_releasable',
          'Payouts remain locked until payment is confirmed and delivery is complete.',
          409,
        );
      }

      const payouts = (await repository.getPayouts(orderId))
        .filter((payout) => payout.payee_type === 'vendor');
      if (!Array.isArray(payouts) || payouts.length === 0) {
        throw new ApiFailure(
          'payouts_not_found',
          'No rider or vendor payouts are available for this order.',
          409,
        );
      }
      const pendingPayouts = payouts.filter((payout) => payout.status !== 'paid');
      if (pendingPayouts.length === 0) {
        return res.status(200).json({
          orderId,
          payouts: payouts.map((payout) => ({
            payoutId: payout.id,
            payeeType: payout.payee_type,
            status: payout.status,
            reference: payout.provider_reference ?? null,
          })),
        });
      }
      const amounts = new Map(
        pendingPayouts.map((payout) => {
          const amount = Number(payout.net_amount_zmw ?? payout.amount_zmw);
          if (!Number.isFinite(amount) || amount < 0) {
            throw new ApiFailure(
              'invalid_payout_amount',
              'A payout amount is invalid. No transfer was started.',
              409,
            );
          }
          return [payout.id, amount];
        }),
      );
      const config = [...amounts.values()].some((amount) => amount > 0)
        ? payoutConfiguration(env)
        : null;
      const recipients = await Promise.all(
        pendingPayouts.map(async (payout) => ({
          payout,
          phone: amounts.get(payout.id) === 0
            ? null
            : await repository.getRecipientPhone(payout),
        })),
      );
      for (const { payout, phone } of recipients) {
        if (amounts.get(payout.id) === 0) continue;
        if (
          typeof phone !== 'string' ||
          !/^\+?[\d()\s-]+$/.test(phone) ||
          phone.replace(/\D/g, '').length < 9 ||
          phone.replace(/\D/g, '').length > 15
        ) {
          throw new ApiFailure(
            'payout_recipient_unavailable',
            'A rider or vendor payout phone number is missing or invalid. No payout was started.',
            409,
          );
        }
      }

      const results = payouts
        .filter((payout) => payout.status === 'paid')
        .map((payout) => ({
          payoutId: payout.id,
          payeeType: payout.payee_type,
          status: 'paid',
          reference: payout.provider_reference ?? null,
        }));
      for (const { payout, phone } of recipients) {
        const claimed = await repository.claimPayout(
          payout.id,
          config?.provider ?? null,
        );
        if (claimed.status === 'paid') {
          results.push({
            payoutId: claimed.id,
            payeeType: claimed.payee_type,
            status: 'paid',
            reference: claimed.provider_reference ?? null,
          });
          continue;
        }
        if (config == null) {
          throw new ApiFailure(
            'payout_provider_not_configured',
            'A payout provider must be configured before sending this transfer.',
            503,
          );
        }
        const transfer = await sendPayout({
          payout: claimed,
          orderId,
          phone,
          config,
          fetchImpl,
        });
        const updated = await repository.applyPayoutResult({
          payoutId: claimed.id,
          provider: config.provider,
          idempotencyKey: claimed.provider_idempotency_key,
          ...transfer,
        });
        results.push({
          payoutId: updated.id,
          payeeType: updated.payee_type,
          status: updated.status,
          reference: updated.provider_reference ?? null,
        });
      }

      const hasFailure = results.some((result) => result.status === 'failed');
      const stillProcessing = results.some((result) => result.status === 'processing');
      return res.status(hasFailure ? 502 : stillProcessing ? 202 : 200).json({
        ...(hasFailure && {
          code: 'payout_disbursement_failed',
          error: 'One or more payouts failed. Review their statuses before retrying.',
        }),
        orderId,
        payouts: results,
      });
    } catch (error) {
      return next(error);
    }
  });

  router.post('/webhooks/:provider/payouts', async (req, res, next) => {
    try {
      const provider = req.params.provider.replaceAll('-', '_');
      if (!providers.has(provider)) {
        throw new ApiFailure('unsupported_provider', 'Unsupported payout provider.', 400);
      }
      const prefix = provider === 'mtn_momo' ? 'MTN_MOMO' : 'AIRTEL_MONEY';
      const secret = env[`${prefix}_PAYOUT_WEBHOOK_SECRET`];
      if (typeof secret !== 'string' || !secret.trim()) {
        throw new ApiFailure(
          'payout_webhook_not_configured',
          'Payout callback verification is not configured.',
          503,
        );
      }
      if (!req.body || typeof req.body !== 'object' || Array.isArray(req.body)) {
        throw new ApiFailure(
          'invalid_payout_webhook',
          'Payout callback payload is invalid.',
          400,
        );
      }
      verifyPayoutWebhook(
        req,
        secret,
        provider === 'mtn_momo' ? 'x-mtn-signature' : 'x-airtel-signature',
      );

      const payoutId = req.body.payoutId;
      const eventId = req.body.eventId;
      const idempotencyKey = req.body.idempotencyKey;
      const status = providerStatus(req.body.status);
      if (
        !isUuid(payoutId) ||
        typeof eventId !== 'string' ||
        !eventId.trim() ||
        eventId.length > 200 ||
        typeof idempotencyKey !== 'string' ||
        !idempotencyKey.trim() ||
        idempotencyKey.length > 200 ||
        !status
      ) {
        throw new ApiFailure(
          'invalid_payout_webhook',
          'Payout callback fields are invalid.',
          400,
        );
      }

      const result = await repository.processPayoutWebhook({
        provider,
        eventId: eventId.trim(),
        payoutId,
        idempotencyKey: idempotencyKey.trim(),
        status,
        reference: providerReference(req.body),
        payload: req.body,
      });
      return res.status(200).json({
        received: true,
        duplicate: result?.duplicate === true,
        ignored: result?.ignored === true,
        status: result?.status ?? status,
      });
    } catch (error) {
      return next(error);
    }
  });

  return router;
}
