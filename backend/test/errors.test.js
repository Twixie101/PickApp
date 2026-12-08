import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ApiFailure,
  bearerToken,
  collectionRequest,
  createRateLimiter,
  normalizeApiFailure,
} from '../src/errors.js';
import {
  authenticatePaymentUser,
  authorizePaymentOrder,
} from '../src/payment_authorization.js';

test('normalizes malformed JSON without exposing parser details', () => {
  const failure = normalizeApiFailure({ type: 'entity.parse.failed', message: 'raw body' });
  assert.equal(failure.status, 400);
  assert.equal(failure.code, 'invalid_json');
  assert.equal(failure.message, 'Request body must be valid JSON.');
});

test('normalizes Supabase permission errors', () => {
  const failure = normalizeApiFailure({ code: '42501', message: 'policy detail' });
  assert.equal(failure.status, 403);
  assert.equal(failure.code, 'permission_denied');
  assert.equal(failure.message, 'The operation is not permitted.');
});

test('normalizes payment provider timeouts with safe recovery guidance', () => {
  const failure = normalizeApiFailure({ name: 'AbortError' });
  assert.equal(failure.status, 504);
  assert.match(failure.message, /Check payment status before retrying/);
});

test('validates collection data and preserves idempotency key', () => {
  const request = collectionRequest('mtn_momo', {
    orderId: '4a62af0d-e8f8-4022-a775-5246dd0bd11a',
    phone: '+260 97 123 4567',
    amount: '288.50',
    idempotencyKey: 'attempt-1',
  });
  assert.deepEqual(request, {
    orderId: '4a62af0d-e8f8-4022-a775-5246dd0bd11a',
    phone: '+260 97 123 4567',
    amount: 288.5,
    idempotencyKey: 'attempt-1',
  });
});

test('rejects invalid collection data with typed safe failures', () => {
  assert.throws(
    () => collectionRequest('mtn_momo', { phone: 'bad', amount: -1 }),
    (error) => error instanceof ApiFailure && error.code === 'invalid_order_id',
  );
});

test('extracts only a well-formed bearer token', () => {
  assert.equal(bearerToken('Bearer header.payload.signature'), 'header.payload.signature');
  assert.equal(bearerToken('Basic credentials'), null);
  assert.equal(bearerToken(undefined), null);
});

test('rate limits repeated requests per key and resets after the window', () => {
  const limit = createRateLimiter({ limit: 2, windowMs: 1000 });

  assert.equal(limit('user-1', 100), 0);
  assert.equal(limit('user-1', 200), 0);
  assert.equal(limit('user-1', 300), 1);
  assert.equal(limit('user-2', 300), 0);
  assert.equal(limit('user-1', 1100), 0);
});

test('payment authorization requires a valid session and customer ownership', async () => {
  const makeClient = ({ user, order, batch, authError, orderError } = {}) => ({
    auth: {
      getUser: async (token) => {
        assert.equal(token, 'valid-token');
        return { data: { user }, error: authError };
      },
    },
    from: (table) => {
      assert.equal(table, 'orders');
      return {
        select: (columns) => {
          assert.ok(['customer_id,order_batch_id', 'customer_id'].includes(columns));
          return {
            eq: (column, orderId) => {
              if (column === 'id') {
                assert.equal(orderId, 'order-1');
                return {
                  maybeSingle: async () => ({
                    data: order,
                    error: orderError,
                  }),
                };
              }
              assert.equal(column, 'order_batch_id');
              assert.equal(orderId, order.order_batch_id);
              return Promise.resolve({ data: batch, error: null });
            },
          };
        },
      };
    },
  });

  await assert.rejects(
    authenticatePaymentUser(undefined, makeClient()),
    (error) => error instanceof ApiFailure && error.status === 401,
  );
  const ownerClient = makeClient({
    user: { id: 'owner' },
    order: { customer_id: 'owner', order_batch_id: 'batch-1' },
    batch: [{ customer_id: 'owner' }, { customer_id: 'owner' }],
  });
  const owner = await authenticatePaymentUser(
    'Bearer valid-token',
    ownerClient,
  );
  await assert.rejects(
    authorizePaymentOrder(
      { id: 'attacker' },
      'order-1',
      makeClient({
        user: { id: 'attacker' },
        order: { customer_id: 'owner', order_batch_id: 'batch-1' },
      }),
    ),
    (error) => error instanceof ApiFailure && error.status === 404,
  );
  await assert.doesNotReject(
    authorizePaymentOrder(
      owner,
      'order-1',
      ownerClient,
    ),
  );
});
