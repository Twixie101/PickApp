import crypto from 'node:crypto';
import express from 'express';
import test from 'node:test';
import assert from 'node:assert/strict';
import { createPayoutRouter } from '../src/payouts.js';
import { ApiFailure, normalizeApiFailure } from '../src/errors.js';

const orderId = 'a4d3e340-3c9b-44af-a160-422ad9818070';
const webhookSecret = 'test-payout-webhook-secret';

function payout(id, payeeType, status) {
  return {
    id,
    order_id: orderId,
    payee_id: `${id.slice(0, 8)}-3c9b-44af-a160-422ad9818070`,
    payee_type: payeeType,
    amount_zmw: '27.60',
    net_amount_zmw: '27.60',
    status,
    disbursement_provider: null,
    provider_reference: null,
    provider_idempotency_key: null,
    disbursement_attempt: 0,
  };
}

function makeRepository({
  order = { id: orderId, payment_status: 'paid', delivery_status: 'delivered' },
  payouts = [payout('b4d3e340-3c9b-44af-a160-422ad9818070', 'rider', 'settled')],
  recipientPhones = {},
  adminAllowed = true,
} = {}) {
  const state = structuredClone(payouts);
  const events = new Set();
  const calls = { claims: [], resultUpdates: [], webhooks: [] };
  return {
    state,
    calls,
    async requireAdmin(authorization) {
      if (authorization !== 'Bearer admin-token') {
        throw new ApiFailure('authentication_required', 'Sign in.', 401);
      }
      if (!adminAllowed) {
        throw new ApiFailure('admin_required', 'Administrator access is required.', 403);
      }
    },
    async getOrder() {
      return order;
    },
    async getPayouts() {
      return state;
    },
    async getRecipientPhone(row) {
      return Object.hasOwn(recipientPhones, row.payee_type)
        ? recipientPhones[row.payee_type]
        : '+260971234567';
    },
    async claimPayout(id, provider) {
      calls.claims.push({ id, provider });
      const row = state.find((item) => item.id === id);
      if (row.status === 'paid') return row;
      if (Number(row.net_amount_zmw ?? row.amount_zmw) === 0) {
        row.status = 'paid';
        return row;
      }
      if (row.status === 'processing') {
        assert.equal(row.disbursement_provider, provider);
        return row;
      }
      assert.ok(['queued', 'settled', 'failed'].includes(row.status));
      row.disbursement_attempt += 1;
      row.disbursement_provider = provider;
      row.provider_idempotency_key =
        `pickapp:payout:${row.id}:attempt:${row.disbursement_attempt}`;
      row.provider_reference = null;
      row.status = 'processing';
      return row;
    },
    async applyPayoutResult(update) {
      calls.resultUpdates.push(update);
      const row = state.find((item) => item.id === update.payoutId);
      assert.equal(row.disbursement_provider, update.provider);
      assert.equal(row.provider_idempotency_key, update.idempotencyKey);
      if (row.status !== 'paid' && !(row.status === 'failed' && update.status === 'processing')) {
        row.status = update.status;
      }
      row.provider_reference ??= update.reference;
      return row;
    },
    async processPayoutWebhook(callback) {
      calls.webhooks.push(callback);
      if (events.has(callback.eventId)) return { duplicate: true };
      events.add(callback.eventId);
      const row = state.find((item) => item.id === callback.payoutId);
      if (
        row.disbursement_provider !== callback.provider ||
        row.provider_idempotency_key !== callback.idempotencyKey
      ) {
        return { duplicate: false, ignored: true, status: row.status };
      }
      if (row.status !== 'paid' && !(row.status === 'failed' && callback.status === 'processing')) {
        row.status = callback.status;
      }
      row.provider_reference ??= callback.reference;
      return { duplicate: false, status: row.status };
    },
  };
}

const configuredEnv = {
  PAYOUT_PROVIDER: 'mtn_momo',
  PAYOUT_MODE: 'sandbox',
  MTN_MOMO_PAYOUT_SANDBOX_URL: 'https://sandbox.example.test/payouts',
  MTN_MOMO_PAYOUT_API_KEY: 'test-api-key',
  MTN_MOMO_PAYOUT_WEBHOOK_SECRET: webhookSecret,
};

async function withServer(repository, env, fetchImpl, callback) {
  const app = express();
  app.use(express.json());
  app.use(createPayoutRouter({ repository, env, fetchImpl }));
  app.use((error, _req, res, _next) => {
    const failure = normalizeApiFailure(error);
    res.status(failure.status).json({ code: failure.code, error: failure.message });
  });
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const address = server.address();
  try {
    await callback(`http://127.0.0.1:${address.port}`);
  } finally {
    await new Promise((resolve, reject) => {
      server.close((error) => error ? reject(error) : resolve());
    });
  }
}

function successFetch(result = { status: 'SUCCESSFUL', reference: 'provider-ref-1' }) {
  return async (_url, options) => {
    assert.equal(options.method, 'POST');
    assert.equal(options.headers.authorization, 'Bearer test-api-key');
    return new Response(JSON.stringify(result), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
}

test('release keeps escrow locked until payment and delivery are both complete', async () => {
  const repository = makeRepository({
    order: { id: orderId, payment_status: 'paid', delivery_status: 'in_transit' },
  });
  let transfers = 0;
  await withServer(repository, configuredEnv, async () => {
    transfers += 1;
  }, async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 409);
    assert.equal((await response.json()).code, 'payout_order_not_releasable');
  });
  assert.equal(repository.calls.claims.length, 0);
  assert.equal(transfers, 0);
});

test('release requires administrator authorization', async () => {
  const repository = makeRepository({ adminAllowed: false });
  await withServer(repository, configuredEnv, successFetch(), async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 403);
    assert.equal((await response.json()).code, 'admin_required');
  });
  assert.equal(repository.calls.claims.length, 0);
});

test('missing provider configuration fails before claiming a payout', async () => {
  const repository = makeRepository();
  await withServer(repository, { PAYOUT_PROVIDER: 'mtn_momo', PAYOUT_MODE: 'sandbox' }, successFetch(), async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 503);
    assert.equal((await response.json()).code, 'payout_provider_not_configured');
  });
  assert.equal(repository.calls.claims.length, 0);
});

test('missing recipient details fail before any payout is claimed', async () => {
  const repository = makeRepository({ recipientPhones: { rider: null } });
  await withServer(repository, configuredEnv, successFetch(), async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 409);
    assert.equal((await response.json()).code, 'payout_recipient_unavailable');
  });
  assert.equal(repository.calls.claims.length, 0);
});

test('zero-net payables close without a provider or recipient phone', async () => {
  const zeroPayout = payout('b4d3e340-3c9b-44af-a160-422ad9818070', 'rider', 'settled');
  zeroPayout.amount_zmw = '0.00';
  zeroPayout.net_amount_zmw = '0.00';
  const repository = makeRepository({
    payouts: [zeroPayout],
    recipientPhones: { rider: null },
  });
  let transfers = 0;
  await withServer(repository, {}, async () => {
    transfers += 1;
    return new Response('{}', { status: 500 });
  }, async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).payouts[0].status, 'paid');
  });
  assert.equal(repository.calls.claims.length, 1);
  assert.equal(repository.calls.claims[0].provider, null);
  assert.equal(transfers, 0);
});

test('release transfers rider and vendor net amounts with stable idempotency keys', async () => {
  const repository = makeRepository({
    payouts: [
      payout('b4d3e340-3c9b-44af-a160-422ad9818070', 'rider', 'settled'),
      payout('c4d3e340-3c9b-44af-a160-422ad9818070', 'vendor', 'queued'),
    ],
  });
  const requests = [];
  const fetchImpl = async (url, options) => {
    requests.push({ url, options, body: JSON.parse(options.body) });
    return new Response(JSON.stringify({
      status: 'SUCCESSFUL',
      reference: `transfer-${requests.length}`,
    }), { status: 200 });
  };
  await withServer(repository, configuredEnv, fetchImpl, async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.deepEqual(body.payouts.map((item) => item.status), ['paid', 'paid']);
  });

  assert.equal(requests.length, 2);
  assert.deepEqual(requests.map((request) => request.body.payeeType), ['rider', 'vendor']);
  assert.ok(requests.every((request) => request.body.amount === 27.6));
  assert.ok(requests.every((request) => request.body.currency === 'ZMW'));
  assert.ok(requests.every((request) =>
    request.options.headers['x-idempotency-key'] === request.body.idempotencyKey,
  ));
  assert.ok(repository.state.every((row) => row.status === 'paid'));
  assert.equal(repository.state[0].disbursement_attempt, 1);
});

test('payout provider and live mode select the matching Airtel endpoint', async () => {
  const repository = makeRepository();
  const expectedEndpoint = 'https://live.example.test/airtel/payouts';
  const env = {
    PAYOUT_PROVIDER: 'airtel_money',
    PAYOUT_MODE: 'live',
    AIRTEL_MONEY_PAYOUT_LIVE_URL: expectedEndpoint,
    AIRTEL_MONEY_PAYOUT_API_KEY: 'test-api-key',
    AIRTEL_MONEY_PAYOUT_WEBHOOK_SECRET: 'airtel-webhook-secret',
  };
  let requestedEndpoint;
  await withServer(repository, env, async (url, options) => {
    requestedEndpoint = url;
    return new Response(JSON.stringify({
      status: 'SUCCESS',
      reference: 'airtel-live-ref',
    }), { status: 200 });
  }, async (baseUrl) => {
    const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
      method: 'POST',
      headers: { authorization: 'Bearer admin-token' },
    });
    assert.equal(response.status, 200);
  });
  assert.equal(requestedEndpoint, expectedEndpoint);
  assert.equal(repository.calls.claims[0].provider, 'airtel_money');
});

test('provider-declared failure is persisted and surfaced to the caller', async () => {
  const repository = makeRepository();
  await withServer(
    repository,
    configuredEnv,
    successFetch({ status: 'DECLINED', reference: 'declined-ref' }),
    async (baseUrl) => {
      const response = await fetch(`${baseUrl}/orders/${orderId}/release`, {
        method: 'POST',
        headers: { authorization: 'Bearer admin-token' },
      });
      assert.equal(response.status, 502);
      const body = await response.json();
      assert.equal(body.code, 'payout_disbursement_failed');
      assert.equal(body.payouts[0].status, 'failed');
    },
  );
  assert.equal(repository.state[0].status, 'failed');
});

test('verified payout callback settles once and rejects invalid signatures', async () => {
  const repository = makeRepository();
  await withServer(
    repository,
    configuredEnv,
    successFetch({ status: 'PENDING', reference: 'pending-ref' }),
    async (baseUrl) => {
      const release = await fetch(`${baseUrl}/orders/${orderId}/release`, {
        method: 'POST',
        headers: { authorization: 'Bearer admin-token' },
      });
      assert.equal(release.status, 202);
      const key = repository.state[0].provider_idempotency_key;
      const callback = {
        eventId: 'mtn-event-1',
        payoutId: repository.state[0].id,
        idempotencyKey: key,
        status: 'SUCCESSFUL',
        reference: 'pending-ref',
      };
      const signature = crypto
        .createHmac('sha256', webhookSecret)
        .update(JSON.stringify(callback))
        .digest('hex');
      const sendCallback = (headerValue) => fetch(
        `${baseUrl}/webhooks/mtn-momo/payouts`,
        {
          method: 'POST',
          headers: {
            'content-type': 'application/json',
            'x-mtn-signature': headerValue,
          },
          body: JSON.stringify(callback),
        },
      );

      const rejected = await sendCallback('invalid-signature');
      assert.equal(rejected.status, 401);
      assert.equal(repository.calls.webhooks.length, 0);

      const accepted = await sendCallback(signature);
      assert.equal(accepted.status, 200);
      assert.equal((await accepted.json()).duplicate, false);
      const duplicate = await sendCallback(signature);
      assert.equal((await duplicate.json()).duplicate, true);
    },
  );
  assert.equal(repository.state[0].status, 'paid');
  assert.equal(repository.state[0].provider_reference, 'pending-ref');
});

test('callback from an earlier failed attempt is acknowledged but ignored', async () => {
  const repository = makeRepository();
  const firstAttempt = await repository.claimPayout(
    repository.state[0].id,
    'mtn_momo',
  );
  const firstIdempotencyKey = firstAttempt.provider_idempotency_key;
  await repository.applyPayoutResult({
    payoutId: firstAttempt.id,
    provider: 'mtn_momo',
    idempotencyKey: firstIdempotencyKey,
    status: 'failed',
    reference: 'failed-attempt',
  });
  const secondAttempt = await repository.claimPayout(
    repository.state[0].id,
    'mtn_momo',
  );
  assert.notEqual(
    secondAttempt.provider_idempotency_key,
    firstIdempotencyKey,
  );

  const result = await repository.processPayoutWebhook({
    provider: 'mtn_momo',
    eventId: 'old-attempt-event',
    payoutId: firstAttempt.id,
    idempotencyKey: firstIdempotencyKey,
    status: 'paid',
    reference: 'stale-ref',
    payload: {},
  });
  assert.equal(result.ignored, true);
  assert.equal(repository.state[0].status, 'processing');
  assert.equal(
    repository.state[0].provider_idempotency_key,
    secondAttempt.provider_idempotency_key,
  );
});
