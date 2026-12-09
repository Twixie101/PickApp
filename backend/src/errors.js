import crypto from 'node:crypto';

export class ApiFailure extends Error {
  constructor(code, message, status = 400) {
    super(message);
    this.name = 'ApiFailure';
    this.code = code;
    this.status = status;
  }
}

export function isUuid(value) {
  return typeof value === 'string' &&
    /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(value);
}

export function bearerToken(authorization) {
  if (typeof authorization !== 'string') return null;
  return /^Bearer\s+([^\s]+)$/i.exec(authorization.trim())?.[1] ?? null;
}

export function validateHttpsUrl(rawUrl, errorCode, errorMessage) {
  let parsed;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new ApiFailure(errorCode, errorMessage, 500);
  }
  if (parsed.protocol !== 'https:' || parsed.username || parsed.password) {
    throw new ApiFailure(errorCode, errorMessage, 500);
  }
  return parsed.toString();
}

export function verifyHmacSignature(req, secret, headerName, errorCode, errorMessage) {
  const supplied = req.get(headerName);
  const rawPayload = Buffer.isBuffer(req.rawBody)
    ? req.rawBody
    : Buffer.from(JSON.stringify(req.body ?? {}));
  const expected = crypto
    .createHmac('sha256', secret)
    .update(rawPayload)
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
    throw new ApiFailure(errorCode, errorMessage, 401);
  }
}

export function createRateLimiter({ limit, windowMs, maxKeys = 10000 }) {
  const windows = new Map();
  return (key, now = Date.now()) => {
    let entry = windows.get(key);
    if (!entry || entry.resetAt <= now) {
      if (!entry && windows.size >= maxKeys) {
        windows.delete(windows.keys().next().value);
      }
      entry = { count: 0, resetAt: now + windowMs };
    }

    if (entry.count >= limit) {
      return Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
    }

    entry.count += 1;
    windows.delete(key);
    windows.set(key, entry);
    return 0;
  };
}

export function normalizeApiFailure(error) {
  if (error instanceof ApiFailure) return error;

  if (error?.type === 'entity.parse.failed') {
    return new ApiFailure('invalid_json', 'Request body must be valid JSON.', 400);
  }

  switch (error?.code) {
    case '42501':
      return new ApiFailure('permission_denied', 'The operation is not permitted.', 403);
    case '23505':
      return new ApiFailure('duplicate_request', 'This request was already processed.', 409);
    case '23503':
      return new ApiFailure('related_record_missing', 'A related record was not found.', 404);
  }

  if (error?.name === 'AbortError' || error?.name === 'TimeoutError') {
    return new ApiFailure(
      'upstream_timeout',
      'The payment service did not respond in time. Check payment status before retrying.',
      504,
    );
  }

  if (error?.name === 'TypeError' && /fetch failed|network/i.test(error.message ?? '')) {
    return new ApiFailure(
      'upstream_unavailable',
      'The payment service is unreachable. Check payment status before retrying.',
      503,
    );
  }

  return new ApiFailure('internal_error', 'The request could not be completed.', 500);
}

export function collectionRequest(provider, body) {
  if (!['mtn_momo', 'airtel_money'].includes(provider)) {
    throw new ApiFailure('unsupported_provider', 'Unsupported payment provider.', 400);
  }
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new ApiFailure('invalid_request', 'A JSON request body is required.', 400);
  }

  const orderId = typeof body.orderId === 'string' ? body.orderId.trim() : '';
  const phone = typeof body.phone === 'string' ? body.phone.trim() : '';
  const amount = Number(body.amount);
  const idempotencyKey =
    typeof body.idempotencyKey === 'string' ? body.idempotencyKey.trim() : '';
  const digits = phone.replace(/\D/g, '');

  if (!isUuid(orderId)) {
    throw new ApiFailure('invalid_order_id', 'A valid order ID is required.', 400);
  }
  if (!/^\+?[\d()\s-]+$/.test(phone) || digits.length < 9 || digits.length > 15) {
    throw new ApiFailure('invalid_phone', 'Enter a valid mobile money phone number.', 400);
  }
  if (!Number.isFinite(amount) || amount <= 0) {
    throw new ApiFailure('invalid_amount', 'Payment amount must be greater than zero.', 400);
  }
  if (!idempotencyKey || idempotencyKey.length > 128) {
    throw new ApiFailure('invalid_idempotency_key', 'A valid payment request key is required.', 400);
  }

  return { orderId, phone, amount, idempotencyKey };
}
