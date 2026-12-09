import express from 'express';
import {
  ApiFailure,
  collectionRequest,
  createRateLimiter,
  isUuid,
  normalizeApiFailure,
  validateHttpsUrl,
  verifyHmacSignature,
} from './errors.js';
import {
  authenticatePaymentUser,
  authorizePaymentOrder,
} from './payment_authorization.js';
import { createPayoutRouter } from './payouts.js';
import { createPayoutRepository } from './payout_repository.js';

const collectionProviders = new Map([
  ['mtn_momo', { prefix: 'MTN_MOMO', signatureHeader: 'x-mtn-signature' }],
  ['airtel_money', { prefix: 'AIRTEL_MONEY', signatureHeader: 'x-airtel-signature' }],
]);

const acceptedCollectionStatuses = new Set([
  'PENDING',
  'PROCESSING',
  'ACCEPTED',
  'SUCCESS',
  'SUCCESSFUL',
]);

const rejectedCollectionStatuses = new Set([
  'DECLINED',
  'FAILED',
  'REJECTED',
]);

const webhookStatuses = new Set([
  'SUCCESSFUL',
  'SUCCESS',
  'FAILED',
  'DECLINED',
  'REJECTED',
  'PENDING',
]);

export function createApp({
  supabase,
  env = process.env,
  fetchImpl = fetch,
  payoutRepository = createPayoutRepository(supabase),
  rateLimiter = createRateLimiter({ limit: 5, windowMs: 60_000 }),
  logger = console,
} = {}) {
  if (!supabase) {
    throw new Error('A configured Supabase client is required.');
  }

  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({
    limit: '1mb',
    verify: (req, _res, buf) => {
      req.rawBody = buf;
    },
  }));

  app.get('/health', (_req, res) => {
    res.status(200).json({
      status: 'ok',
      service: 'pickapp-backend',
      timestamp: new Date().toISOString(),
    });
  });

  app.use(createPayoutRouter({
    repository: payoutRepository,
    env,
    fetchImpl,
  }));

  app.post('/payments/:provider/collect', async (req, res, next) => {
    try {
      const provider = req.params.provider;
      const { orderId, phone, amount, idempotencyKey } =
        collectionRequest(provider, req.body);
      const user = await authenticatePaymentUser(
        req.get('authorization'),
        supabase,
      );
      const retryAfter = rateLimiter(user.id);
      if (retryAfter > 0) {
        res.set('Retry-After', String(retryAfter));
        throw new ApiFailure(
          'payment_rate_limited',
          'Too many payment attempts. Wait briefly and try again.',
          429,
        );
      }
      await authorizePaymentOrder(user, orderId, supabase);

      const providerConfig = collectionProviders.get(provider);
      const rawCollectionUrl = env[`${providerConfig.prefix}_COLLECTION_URL`];
      if (typeof rawCollectionUrl !== 'string' || !rawCollectionUrl.trim()) {
        throw new ApiFailure(
          'payment_provider_not_configured',
          'The selected payment service is not available.',
          503,
        );
      }
      const collectionUrl = validateHttpsUrl(
        rawCollectionUrl.trim(),
        'payment_provider_configuration_invalid',
        'Payment collection endpoints must use HTTPS and must not contain embedded credentials.',
      );
      const rawApiKey = env[`${providerConfig.prefix}_COLLECTION_API_KEY`];
      const collectionApiKey =
        typeof rawApiKey === 'string' && rawApiKey.trim() ? rawApiKey.trim() : null;

      const { data: payment, error: paymentError } = await supabase.rpc(
        'begin_order_payment',
        {
          p_order_id: orderId,
          p_provider: provider,
          p_idempotency_key: idempotencyKey,
          p_requested_amount_zmw: amount,
        },
      );
      if (paymentError) throw paymentError;
      if (!payment || typeof payment !== 'object' || Array.isArray(payment)) {
        throw new ApiFailure(
          'payment_record_unavailable',
          'The payment request could not be recorded. Check payment status before retrying.',
          500,
        );
      }
      const paymentId = payment.payment_id;
      const amountZmw = Number(payment.amount_zmw);
      if (typeof paymentId !== 'string' || !Number.isFinite(amountZmw)) {
        throw new ApiFailure(
          'payment_record_invalid',
          'The payment service returned an invalid payment record.',
          500,
        );
      }
      if (payment.status === 'failed') {
        throw new ApiFailure(
          'payment_already_failed',
          'This payment attempt already failed. Start a new payment attempt.',
          409,
        );
      }

      const response = await fetchImpl(collectionUrl, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-idempotency-key': idempotencyKey,
          ...(collectionApiKey && { authorization: `Bearer ${collectionApiKey}` }),
        },
        body: JSON.stringify({
          orderId,
          phone,
          amount: amountZmw,
          currency: 'ZMW',
        }),
        signal: AbortSignal.timeout(20000),
      });
      const responseText = await response.text();
      let providerResponse = null;
      try {
        providerResponse = responseText ? JSON.parse(responseText) : {};
      } catch {
        providerResponse = null;
      }
      if (!response.ok) {
        const isDefinitiveClientRejection =
          response.status >= 400 &&
          response.status < 500 &&
          response.status !== 408 &&
          response.status !== 429;
        if (isDefinitiveClientRejection) {
          const { error: failError } = await supabase.rpc('fail_order_payment', {
            p_payment_id: paymentId,
          });
          if (failError) throw failError;
          throw new ApiFailure(
            'payment_collection_rejected',
            'The mobile money request was not accepted. Check the phone number and try again.',
            422,
          );
        }
        throw new ApiFailure(
          'payment_collection_rejected',
          'The mobile money service is temporarily unavailable. Check payment status before retrying.',
          502,
        );
      }
      if (
        providerResponse === null ||
        typeof providerResponse !== 'object' ||
        Array.isArray(providerResponse)
      ) {
        throw new ApiFailure(
          'invalid_payment_provider_response',
          'The payment service returned an invalid response. Check payment status before retrying.',
          502,
        );
      }

      const providerStatus = typeof providerResponse.status === 'string'
        ? providerResponse.status.trim().toUpperCase()
        : '';
      if (rejectedCollectionStatuses.has(providerStatus)) {
        const { error: failError } = await supabase.rpc('fail_order_payment', {
          p_payment_id: paymentId,
        });
        if (failError) throw failError;
        throw new ApiFailure(
          'payment_declined',
          'The mobile money request was declined. Check the phone number and try again.',
          402,
        );
      }
      if (providerStatus && !acceptedCollectionStatuses.has(providerStatus)) {
        throw new ApiFailure(
          'invalid_payment_provider_status',
          'The payment service returned an unrecognized status. Check payment status before retrying.',
          502,
        );
      }

      const reference =
        typeof providerResponse.reference === 'string' && providerResponse.reference.trim()
          ? providerResponse.reference.trim()
          : idempotencyKey;
      const { error } = await supabase
        .from('payment_transactions')
        .update({
          provider_reference: reference,
          updated_at: new Date().toISOString(),
        })
        .eq('id', paymentId);
      if (error) throw error;

      return res.status(202).json({
        paymentId,
        reference,
        amount: amountZmw,
        status: payment.status,
      });
    } catch (error) {
      return next(error);
    }
  });

  async function handleCollectionWebhook(req, res, provider) {
    const providerConfig = collectionProviders.get(provider);
    const secret = env[`${providerConfig.prefix}_WEBHOOK_SECRET`];
    if (typeof secret !== 'string' || !secret.trim()) {
      throw new ApiFailure(
        'webhook_not_configured',
        'Webhook verification is not configured.',
        503,
      );
    }
    if (!req.body || typeof req.body !== 'object' || Array.isArray(req.body)) {
      throw new ApiFailure('invalid_webhook_payload', 'Webhook payload is invalid.', 400);
    }
    verifyHmacSignature(
      req,
      secret.trim(),
      providerConfig.signatureHeader,
      'invalid_webhook_signature',
      'Webhook signature verification failed.',
    );

    const status = typeof req.body.status === 'string'
      ? req.body.status.trim().toUpperCase()
      : '';
    if (!webhookStatuses.has(status)) {
      throw new ApiFailure('invalid_payment_status', 'Payment status is not recognized.', 400);
    }
    const explicitEventId =
      typeof req.body.eventId === 'string' ? req.body.eventId.trim() : '';
    const fallbackEventId = req.body.reference ?? req.body.transactionId;
    const rawEventId = explicitEventId ||
      (typeof fallbackEventId === 'string' && fallbackEventId.trim()
        ? `${fallbackEventId.trim()}:${status}`
        : fallbackEventId);
    const orderId = req.body.orderId;
    const eventId = typeof rawEventId === 'string' ? rawEventId.trim() : '';
    if (!eventId || eventId.length > 200) {
      throw new ApiFailure(
        'missing_webhook_event_id',
        'Webhook event ID is required.',
        400,
      );
    }
    if (!isUuid(orderId)) {
      throw new ApiFailure(
        'invalid_payment_order_id',
        'A valid payment order ID is required.',
        400,
      );
    }

    const rawAmount = req.body.amount ?? req.body.amountZmw;
    const amount = rawAmount == null ? null : Number(rawAmount);
    if (amount != null && (!Number.isFinite(amount) || amount < 0)) {
      throw new ApiFailure(
        'invalid_webhook_amount',
        'Payment callback amount is invalid.',
        400,
      );
    }
    const rawReference = req.body.reference ?? req.body.transactionId;
    const reference = typeof rawReference === 'string' && rawReference.trim()
      ? rawReference.trim().slice(0, 200)
      : null;

    const { data: result, error } = await supabase.rpc(
      'process_payment_webhook',
      {
        p_provider: provider,
        p_provider_event_id: eventId,
        p_order_id: orderId,
        p_reference: reference,
        p_amount_zmw: amount,
        p_status: status,
        p_payload: req.body,
      },
    );
    if (error) throw error;
    const successful = status === 'SUCCESSFUL' || status === 'SUCCESS';
    return res.status(200).json({
      received: true,
      duplicate: result?.duplicate === true,
      status: successful ? 'SUCCESS' : status,
    });
  }

  app.post('/webhooks/mtn-momo', (req, res, next) => {
    handleCollectionWebhook(req, res, 'mtn_momo').catch(next);
  });

  app.post('/webhooks/airtel-money', (req, res, next) => {
    handleCollectionWebhook(req, res, 'airtel_money').catch(next);
  });

  app.use((_req, res) => {
    res.status(404).json({
      error: 'Route not found.',
      code: 'not_found',
      retryable: false,
    });
  });

  app.use((error, req, res, _next) => {
    const failure = normalizeApiFailure(error);
    const rawOrderId = req.params?.orderId ??
      (typeof req.body?.orderId === 'string' ? req.body.orderId : undefined);
    const orderId = isUuid(rawOrderId) ? rawOrderId : undefined;
    const causeCode = typeof error?.code === 'string' &&
        /^[\da-z_-]{1,32}$/i.test(error.code)
      ? error.code
      : undefined;
    const reference = typeof req.body?.reference === 'string'
      ? req.body.reference.slice(0, 80)
      : undefined;
    logger.error(JSON.stringify({
      scope: 'PickAppAPI',
      method: req.method,
      route: req.route?.path ?? 'unmatched',
      errorType: error?.name ?? typeof error,
      ...(causeCode && { causeCode }),
      code: failure.code,
      status: failure.status,
      message: failure.message,
      ...(orderId && { orderId }),
      ...(req.params?.provider && { provider: req.params.provider }),
      ...(reference && { reference }),
    }));
    res.status(failure.status).json({
      error: failure.message,
      code: failure.code,
      retryable: failure.status >= 500 || failure.code === 'payment_declined',
    });
  });

  return app;
}
