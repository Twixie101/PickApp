BEGIN;

SELECT plan(4);

SELECT has_trigger(
  'public',
  'products',
  'products_stock_underflow_guard',
  'product stock updates have an underflow guard'
);

CREATE TEMP TABLE product_stock_probe (
  id UUID PRIMARY KEY,
  stock INTEGER NOT NULL
);
CREATE TRIGGER stock_probe_underflow_guard
  BEFORE UPDATE OF stock ON product_stock_probe
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_product_stock_underflow();

INSERT INTO product_stock_probe (id, stock)
VALUES ('00000000-0000-0000-0000-000000000001', 5);
UPDATE product_stock_probe SET stock = stock - 2
WHERE id = '00000000-0000-0000-0000-000000000001';

SELECT is(
  (SELECT stock FROM product_stock_probe
   WHERE id = '00000000-0000-0000-0000-000000000001'),
  3,
  'purchase quantity is subtracted from the base product stock'
);

SELECT throws_ok(
  $$UPDATE product_stock_probe SET stock = stock - 4
    WHERE id = '00000000-0000-0000-0000-000000000001'$$,
  'P0001',
  'Insufficient stock for product 00000000-0000-0000-0000-000000000001',
  'insufficient stock is rejected before underflow'
);

SELECT is(
  (SELECT stock FROM product_stock_probe
   WHERE id = '00000000-0000-0000-0000-000000000001'),
  3,
  'rejected purchase leaves stock unchanged'
);

SELECT * FROM finish();
ROLLBACK;
