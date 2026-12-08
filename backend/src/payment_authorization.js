import { ApiFailure, bearerToken } from './errors.js';

export async function authenticatePaymentUser(authorization, supabase) {
  const token = bearerToken(authorization);
  if (!token) {
    throw new ApiFailure(
      'authentication_required',
      'Sign in before starting a payment.',
      401,
    );
  }

  const { data: authData, error: authError } =
    await supabase.auth.getUser(token);
  const user = authData?.user;
  if (authError || !user) {
    throw new ApiFailure(
      'authentication_required',
      'Your session is invalid. Sign in and try again.',
      401,
    );
  }

  return user;
}

export async function authorizePaymentOrder(user, orderId, supabase) {
  const { data: order, error: orderError } = await supabase
    .from('orders')
    .select('customer_id,order_batch_id')
    .eq('id', orderId)
    .maybeSingle();
  if (orderError) throw orderError;
  if (!order || order.customer_id !== user.id) {
    throw new ApiFailure(
      'order_not_found',
      'The order is unavailable for this account.',
      404,
    );
  }

  if (order.order_batch_id) {
    const { data: batch, error: batchError } = await supabase
      .from('orders')
      .select('customer_id')
      .eq('order_batch_id', order.order_batch_id);
    if (batchError) throw batchError;
    if (
      !Array.isArray(batch) ||
      batch.length === 0 ||
      batch.some((member) => member.customer_id !== user.id)
    ) {
      throw new ApiFailure(
        'order_not_found',
        'The order is unavailable for this account.',
        404,
      );
    }
  }

  return user;
}
