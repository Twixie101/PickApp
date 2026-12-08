import { ApiFailure } from './errors.js';
import { authenticatePaymentUser } from './payment_authorization.js';

const payoutColumns = [
  'id',
  'order_id',
  'payee_type',
  'payee_id',
  'amount_zmw',
  'net_amount_zmw',
  'status',
  'disbursement_provider',
  'provider_reference',
  'provider_idempotency_key',
  'disbursement_attempt',
].join(',');

export function createPayoutRepository(supabase) {
  return {
    async requireAdmin(authorization) {
      const user = await authenticatePaymentUser(authorization, supabase);
      const { data: profile, error } = await supabase
        .from('profiles')
        .select('role')
        .eq('id', user.id)
        .maybeSingle();
      if (error) throw error;
      if (profile?.role !== 'admin') {
        throw new ApiFailure(
          'admin_required',
          'Administrator access is required to release payouts.',
          403,
        );
      }
    },

    async getOrder(orderId) {
      const { data, error } = await supabase
        .from('orders')
        .select('id,payment_status,delivery_status')
        .eq('id', orderId)
        .maybeSingle();
      if (error) throw error;
      return data;
    },

    async getPayouts(orderId) {
      const { data, error } = await supabase
        .from('order_payouts')
        .select(payoutColumns)
        .eq('order_id', orderId)
        .in('payee_type', ['rider', 'vendor'])
        .order('payee_type', { ascending: true });
      if (error) throw error;
      return data ?? [];
    },

    async getRecipientPhone(payout) {
      let profileId = payout.payee_id;
      if (payout.payee_type === 'vendor') {
        const { data: vendor, error: vendorError } = await supabase
          .from('vendors')
          .select('owner_id')
          .eq('id', payout.payee_id)
          .maybeSingle();
        if (vendorError) throw vendorError;
        profileId = vendor?.owner_id;
      } else if (payout.payee_type !== 'rider') {
        throw new ApiFailure(
          'unsupported_payout_recipient',
          'This payout recipient type is not supported.',
          409,
        );
      }
      if (typeof profileId !== 'string') return null;

      const { data: profile, error } = await supabase
        .from('profiles')
        .select('phone')
        .eq('id', profileId)
        .maybeSingle();
      if (error) throw error;
      return profile?.phone ?? null;
    },

    async claimPayout(payoutId, provider) {
      const { data, error } = await supabase.rpc('claim_order_payout', {
        p_payout_id: payoutId,
        p_provider: provider,
      });
      if (error) throw error;
      if (!data || typeof data !== 'object' || Array.isArray(data)) {
        throw new ApiFailure(
          'payout_claim_unavailable',
          'The payout could not be claimed safely. Check its status before retrying.',
          500,
        );
      }
      return data;
    },

    async applyPayoutResult({
      payoutId,
      provider,
      idempotencyKey,
      status,
      reference,
    }) {
      const { data, error } = await supabase.rpc('apply_order_payout_result', {
        p_payout_id: payoutId,
        p_provider: provider,
        p_idempotency_key: idempotencyKey,
        p_status: status,
        p_reference: reference,
      });
      if (error) throw error;
      if (!data || typeof data !== 'object' || Array.isArray(data)) {
        throw new ApiFailure(
          'payout_status_unavailable',
          'The payout response could not be recorded. Check payout status before retrying.',
          500,
        );
      }
      return data;
    },

    async processPayoutWebhook({
      provider,
      eventId,
      payoutId,
      idempotencyKey,
      status,
      reference,
      payload,
    }) {
      const { data, error } = await supabase.rpc(
        'process_order_payout_webhook',
        {
          p_provider: provider,
          p_provider_event_id: eventId,
          p_payout_id: payoutId,
          p_idempotency_key: idempotencyKey,
          p_status: status,
          p_reference: reference,
          p_payload: payload,
        },
      );
      if (error) throw error;
      return data;
    },
  };
}
