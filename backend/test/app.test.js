import crypto from 'node:crypto';
import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.js';

const orderId = '4a62af0d-e8f8-4022-a775-5246dd0bd11a';
const paymentId = '8d4e1f56-9a3a-4c6f-a58c-85a4d7d4a110';
const mtnWebhookSecret = 'mtn-collection-webhook-secret';
const airtelWebhookSecret = 'airtel-collection-webhook-secret';

function createFakeSupabase({
  user = { id: 'customer-1' },
  order = { customer_id: 'customer-1', order_batch_id: null },
  goodsSubtotal = 185.5,
} = {}) {
  const state = {
    payments: new Map(),
    webhookEvents: new Set(),
    failedCalls: [],
    rpcCalls: [],
    updates: [],
  };

  const supabase = {
    state,
    auth: {
      getUser: async (token) => {
        if (token !== 'valid-customer-token') {
          return { data: { user: null }, error: new Error('Invalid token') };
        }
        return { data: { user }, error: null };
      },
    },
    from: (table) => {
      if (table === 'orders') {
        return {
          select: () => ({
            eq: (_col, id) => ({
              maybeSingle: async () => ({
                data: id === orderId ? order : null,
                error: null,
              }),
            }),
          }),
        };
      }
      if (table === 'payment_transactions') {
        return {
          update: (values) => ({
            eq: async (_col, id) => {
              state.updates.push({ id, values });
              const row = state.payments.get(id);
              if (row) Object.assign(row, values);
              return { error: null };
            },
          }),
        };
      }
      throw new Error(`Unexpected table: ${table}`);
    },
    rpc: async (fn, params) => {
      state.rpcCalls.push({ fn, params });
      if (fn === 'begin_order_payment') {
        const key = `${params.p_provider}:${params.p_idempotency_key}`;
        if (Math.round(Number(params.p_requested_amount_zmw) * 100) !== Math.round(goodsSubtotal * 100)) {
          return {
            data: null,
            error: { message: 'Payment amount does not match the goods total' },
          };
        }
        for (const existing of state.payments.values()) {
          if (`${existing.provider}:${existing.idempotency_key}` === key) {
            return {
              data: {
                payment_id: existing.id,
                order_id: existing.order_id,
                amount_zmw: existing.amount_zmw,
                provider: existing.provider,
                idempotency_key: existing.idempotency_key,
                provider_reference: existing.provider_reference,
                status: existing.status,
              },
              error: null,
            };
          }
        }
        const row = {
          id: paymentId,
          order_id: params.p_order_id,
          amount_zmw: goodsSubtotal,
          provider: params.p_provider,
          idempotency_key: params.p_idempotency_key,
          provider_reference: null,
          status: 'pending',
        };
        state.payments.set(row.id, row);
        return {
          data: {
            payment_id: row.id,
            order_id: row.order_id,
            amount_zmw: row.amount_zmw,
            provider: row.provider,
            idempotency_key: row.idempotency_key,
            provider_reference: null,
            status: row.status,
          },
          error: null,
        };
      }
      if (fn === 'fail_order_payment') {
        state.failedCalls.push(params.p_payment_id);
        const row = state.payments.get(params.p_payment_id);
        if (row) row.status = 'failed';
        return { data: null, error: null };
      }
      if (fn === 'process_payment_webhook') {
        const eventKey = `${params.p_provider}:${params.p_provider_event_id}`;
        if (state.webhookEvents.has(eventKey)) {
          return { data: { received: true, duplicate: true }, error: null };
        }
        state.webhookEvents.add(eventKey);
        return {
          data: { received: true, duplicate: false, status: params.p_status },
          error: null,
        };
      }
      throw new Error(`Unexpected RPC: ${fn}`);
    },
  };

  return supabase;
}

const baseEnv = {
  MTN_MOMO_COLLECTION_URL: 'https://mtn.example.test/collections',
  MTN_MOMO_COLLECTION_API_KEY: 'mtn-collection-secret',
  MTN_MOMO_WEBHOOK_SECRET: mtnWebhookSecret,
  AIRTEL_MONEY_COLLECTION_URL: 'https://airtel.example.test/collections',
  AIRTEL_MONEY_WEBHOOK_SECRET: airtelWebhookSecret,
};

async function withAppServer(options, callback) {
  const logs = [];
  const app = createApp({
    logger: { error: (entry) => logs.push(entry) },
    ...options,
  });
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  const address = server.address();
  try {
    await callback(`http://127.0.0.1:${address.port}`, logs);
  } finally {
    await new Promise((resolve, reject) => {
      server.close((error) => (error ? reject(error) : resolve()));
    });
  }
}

test('GET /health returns 200 OK without x-powered-by header and unknown routes return JSON 404', async () => {
  const supabase = createFakeSupabase();
  await withAppServer({ supabase, env: baseEnv }, async (baseUrl) => {
    const health = await fetch(`${baseUrl}/health`);
    assert.equal(health.status, 200);
    assert.equal(health.headers.get('x-powered-by'), null);
    const body = await health.json();
    assert.equal(body.status, 'ok');
    assert.equal(body.service, 'pickapp-backend');

    const missing = await fetch(`${baseUrl}/does-not-exist`);
    assert.equal(missing.status, 404);
    assert.equal((await missing.json()).code, 'not_found');
  });
});

test('POST /payments/:provider/collect rejects unauthorized and non-owner requests', async () => {
  const supabase = createFakeSupabase({
    order: { customer_id: 'different-customer', order_batch_id: null },
  });
  await withAppServer({ supabase, env: baseEnv }, async (baseUrl) => {
    const payload = {
      orderId,
      phone: '+260971234567',
      amount: 185.5,
      idempotencyKey: 'attempt-unauth-1',
    };

    const unauth = await fetch(`${baseUrl}/payments/mtn_momo/collect`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    });
    assert.equal(unauth.status, 401);

    const nonOwner = await fetch(`${baseUrl}/payments/mtn_momo/collect`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: 'Bearer valid-customer-token',
      },
      body: JSON.stringify(payload),
    });
    assert.equal(nonOwner.status, 404);
    assert.equal((await nonOwner.json()).code, 'order_not_found');
  });
});

test('POST /payments/:provider/collect collects goods-only amount and enforces rate limits', async () => {
  const supabase = createFakeSupabase({ goodsSubtotal: 185.5 });
  const requests = [];
  const fetchImpl = async (url, options) => {
    requests.push({ url, options, body: JSON.parse(options.body) });
    return new Response(JSON.stringify({ status: 'PENDING', reference: 'mtn-ref-1' }), {
      status: 202,
      headers: { 'content-type': 'application/json' },
    });
  };

  await withAppServer({ supabase, env: baseEnv, fetchImpl }, async (baseUrl) => {
    const res = await fetch(`${baseUrl}/payments/mtn_momo/collect`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: 'Bearer valid-customer-token',
      },
      body: JSON.stringify({
        orderId,
        phone: '+260971234567',
        amount: '185.50',
        idempotencyKey: 'attempt-goods-1',
      }),
    });
    assert.equal(res.status, 202);
    const body = await res.json();
    assert.deepEqual(body, {
      paymentId,
      reference: 'mtn-ref-1',
      amount: 185.5,
      status: 'pending',
    });
    assert.equal(requests.length, 1);
    assert.equal(requests[0].url, 'https://mtn.example.test/collections');
    assert.equal(requests[0].options.headers.authorization, 'Bearer mtn-collection-secret');
    assert.equal(requests[0].options.headers['x-idempotency-key'], 'attempt-goods-1');
    assert.equal(requests[0].body.amount, 185.5);
    assert.equal(requests[0].body.currency, 'ZMW');

    for (let i = 2; i <= 5; i++) {
      const okRes = await fetch(`${baseUrl}/payments/mtn_momo/collect`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: 'Bearer valid-customer-token',
        },
        body: JSON.stringify({
          orderId,
          phone: '+260971234567',
          amount: '185.50',
          idempotencyKey: `attempt-goods-${i}`,
        }),
      });
      assert.equal(okRes.status, 202);
    }

    const limited = await fetch(`${baseUrl}/payments/mtn_momo/collect`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        authorization: 'Bearer valid-customer-token',
      },
      body: JSON.stringify({
        orderId,
        phone: '+260971234567',
        amount: '185.50',
        idempotencyKey: 'attempt-goods-6',
      }),
    });
    assert.equal(limited.status, 429);
    assert.ok(Number(limited.headers.get('retry-after')) >= 1);
  });
});

test('POST /payments/:provider/collect handles declined/4xx vs 5xx failures and redacts sensitive fields from logs', async () => {
  const supabaseDeclined = createFakeSupabase({ goodsSubtotal: 100 });
  const secretPhone = '+260979998877';
  const secretToken = 'valid-customer-token';

  await withAppServer(
    {
      supabase: supabaseDeclined,
      env: baseEnv,
      fetchImpl: async () => new Response(JSON.stringify({ status: 'DECLINED' }), { status: 200 }),
    },
    async (baseUrl, logs) => {
      const res = await fetch(`${baseUrl}/payments/airtel_money/collect`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${secretToken}`,
        },
        body: JSON.stringify({
          orderId,
          phone: secretPhone,
          amount: 100,
          idempotencyKey: 'attempt-declined-1',
        }),
      });
      assert.equal(res.status, 402);
      assert.equal((await res.json()).code, 'payment_declined');
      assert.deepEqual(supabaseDeclined.state.failedCalls, [paymentId]);
      assert.equal(logs.length, 1);
      assert.equal(logs[0].includes(secretPhone), false);
      assert.equal(logs[0].includes(secretToken), false);
      assert.equal(logs[0].includes(airtelWebhookSecret), false);
    },
  );

  const supabase4xx = createFakeSupabase({ goodsSubtotal: 100 });
  await withAppServer(
    {
      supabase: supabase4xx,
      env: baseEnv,
      fetchImpl: async () => new Response(JSON.stringify({ error: 'bad msisdn' }), { status: 422 }),
    },
    async (baseUrl) => {
      const res = await fetch(`${baseUrl}/payments/airtel_money/collect`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${secretToken}`,
        },
        body: JSON.stringify({
          orderId,
          phone: secretPhone,
          amount: 100,
          idempotencyKey: 'attempt-422-1',
        }),
      });
      assert.equal(res.status, 422);
      assert.deepEqual(supabase4xx.state.failedCalls, [paymentId]);
    },
  );

  const supabase5xx = createFakeSupabase({ goodsSubtotal: 100 });
  await withAppServer(
    {
      supabase: supabase5xx,
      env: baseEnv,
      fetchImpl: async () => new Response('upstream error', { status: 503 }),
    },
    async (baseUrl) => {
      const res = await fetch(`${baseUrl}/payments/airtel_money/collect`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${secretToken}`,
        },
        body: JSON.stringify({
          orderId,
          phone: secretPhone,
          amount: 100,
          idempotencyKey: 'attempt-503-1',
        }),
      });
      assert.equal(res.status, 502);
      assert.deepEqual(supabase5xx.state.failedCalls, []);
    },
  );
});

test('collection webhooks verify raw-body HMAC signatures and enforce event idempotency', async () => {
  const supabase = createFakeSupabase();
  await withAppServer({ supabase, env: baseEnv }, async (baseUrl) => {
    const payload = {
      eventId: 'evt-100',
      orderId,
      reference: 'mtn-tx-100',
      amount: 185.5,
      status: 'SUCCESSFUL',
    };
    const rawJson = JSON.stringify(payload, null, 2);
    const signature = crypto
      .createHmac('sha256', mtnWebhookSecret)
      .update(rawJson)
      .digest('hex');

    const invalid = await fetch(`${baseUrl}/webhooks/mtn-momo`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-mtn-signature': 'deadbeef',
      },
      body: rawJson,
    });
    assert.equal(invalid.status, 401);

    const first = await fetch(`${baseUrl}/webhooks/mtn-momo`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-mtn-signature': signature,
      },
      body: rawJson,
    });
    assert.equal(first.status, 200);
    assert.deepEqual(await first.json(), {
      received: true,
      duplicate: false,
      status: 'SUCCESS',
    });

    const duplicate = await fetch(`${baseUrl}/webhooks/mtn-momo`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-mtn-signature': signature,
      },
      body: rawJson,
    });
    assert.equal(duplicate.status, 200);
    assert.deepEqual(await duplicate.json(), {
      received: true,
      duplicate: true,
      status: 'SUCCESS',
    });
  });
});
