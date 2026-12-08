-- PickApp Supabase PostgreSQL Schema
-- Enable extensions
CREATE EXTENSION IF NOT EXISTS "postgis";
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Enum types
CREATE TYPE user_role AS ENUM ('customer', 'vendor', 'rider', 'admin');
CREATE TYPE order_status AS ENUM ('PENDING_PAYMENT', 'IN_ESCROW', 'PICKED_UP_VERIFIED', 'DELIVERED_VERIFIED', 'RELEASED_TO_VENDOR', 'DISPUTED', 'CANCELLED');
CREATE TYPE payment_provider AS ENUM ('mtn_momo', 'airtel_money');
CREATE TYPE escrow_status AS ENUM ('PENDING', 'IN_ESCROW', 'RELEASED', 'REFUNDED', 'DISPUTED');
CREATE TYPE verification_type AS ENUM ('pickup', 'dropoff');

-- Profiles linked to Supabase Auth
CREATE TABLE profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT UNIQUE NOT NULL,
  full_name TEXT,
  phone TEXT UNIQUE,
  role user_role NOT NULL DEFAULT 'customer',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Vendors / Boutiques
CREATE TABLE vendors (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  owner_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  zone TEXT NOT NULL CHECK (zone IN ('Central Market', 'Soweto Market', 'Northmead')),
  address TEXT NOT NULL,
  image_url TEXT,
  location GEOGRAPHY(Point, 4326),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Products
CREATE TABLE products (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  vendor_id UUID NOT NULL REFERENCES vendors(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT,
  price NUMERIC(12,2) NOT NULL CHECK (price >= 0),
  image_url TEXT,
  stock INTEGER NOT NULL DEFAULT 0 CHECK (stock >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Orders
CREATE TABLE orders (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  customer_id UUID NOT NULL REFERENCES profiles(id),
  vendor_id UUID NOT NULL REFERENCES vendors(id),
  rider_id UUID REFERENCES profiles(id),
  status order_status NOT NULL DEFAULT 'PENDING_PAYMENT',
  total_amount NUMERIC(12,2) NOT NULL CHECK (total_amount >= 0),
  delivery_address TEXT NOT NULL,
  delivery_location GEOGRAPHY(Point, 4326),
  delivery_otp_hash TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Order items
CREATE TABLE order_items (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES products(id),
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC(12,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Escrow transactions
CREATE TABLE escrow_transactions (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
  payment_provider payment_provider NOT NULL,
  payment_ref TEXT UNIQUE,
  status escrow_status NOT NULL DEFAULT 'PENDING',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  released_at TIMESTAMPTZ,
  metadata JSONB
);

-- Delivery verifications
CREATE TABLE delivery_verifications (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  verification_type verification_type NOT NULL,
  photo_url TEXT NOT NULL,
  gps_lat NUMERIC(10,8) NOT NULL,
  gps_lon NUMERIC(11,8) NOT NULL,
  timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  exif_metadata JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT one_verification_per_type UNIQUE (order_id, verification_type)
);

-- Immutable webhook ledger used for provider idempotency
CREATE TABLE payment_webhook_events (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  provider payment_provider NOT NULL,
  provider_event_id TEXT NOT NULL,
  payload JSONB NOT NULL,
  processed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT unique_provider_event UNIQUE (provider, provider_event_id)
);

-- Indexes
CREATE INDEX idx_vendors_location ON vendors USING GIST (location);
CREATE INDEX idx_orders_customer ON orders(customer_id);
CREATE INDEX idx_orders_vendor ON orders(vendor_id);
CREATE INDEX idx_orders_rider ON orders(rider_id);
CREATE INDEX idx_orders_status ON orders(status);
CREATE INDEX idx_products_vendor ON products(vendor_id);
CREATE INDEX idx_delivery_verifications_order ON delivery_verifications(order_id);
CREATE INDEX idx_escrow_order ON escrow_transactions(order_id);
CREATE INDEX idx_payment_webhook_provider_event
  ON payment_webhook_events(provider, provider_event_id);

-- Row Level Security
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE vendors ENABLE ROW LEVEL SECURITY;
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE escrow_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery_verifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment_webhook_events ENABLE ROW LEVEL SECURITY;

-- Helper function to get current user role
CREATE OR REPLACE FUNCTION current_user_role() RETURNS user_role AS $$
  SELECT role FROM public.profiles WHERE id = auth.uid();
$$ LANGUAGE SQL STABLE SECURITY DEFINER
SET search_path = public;

-- Profiles policies
CREATE POLICY "Users can read own profile" ON profiles FOR SELECT USING (id = auth.uid() OR current_user_role() = 'admin');
CREATE POLICY "Users can update own profile" ON profiles FOR UPDATE USING (id = auth.uid());
CREATE POLICY "Users can create own profile" ON profiles FOR INSERT WITH CHECK (id = auth.uid());

-- Vendors policies
CREATE POLICY "Anyone can read active vendors" ON vendors FOR SELECT USING (is_active = TRUE);
CREATE POLICY "Vendors can manage own" ON vendors FOR ALL USING (owner_id = auth.uid());

-- Products policies
CREATE POLICY "Anyone can read products" ON products FOR SELECT USING (EXISTS (SELECT 1 FROM vendors v WHERE v.id = vendor_id AND v.is_active = TRUE));
CREATE POLICY "Vendors can manage own products" ON products FOR ALL USING (EXISTS (SELECT 1 FROM vendors v WHERE v.id = vendor_id AND v.owner_id = auth.uid()));

-- Orders policies
CREATE POLICY "Customers see own orders" ON orders FOR SELECT USING (customer_id = auth.uid() OR vendor_id IN (SELECT id FROM vendors WHERE owner_id = auth.uid()) OR rider_id = auth.uid());
CREATE POLICY "Customers create orders" ON orders FOR INSERT WITH CHECK (customer_id = auth.uid());
CREATE POLICY "Vendor update orders" ON orders FOR UPDATE USING (vendor_id IN (SELECT id FROM vendors WHERE owner_id = auth.uid()) OR rider_id = auth.uid() OR customer_id = auth.uid());

-- Order items policies
CREATE POLICY "Order participants see items" ON order_items FOR SELECT USING (order_id IN (SELECT id FROM orders WHERE customer_id = auth.uid() OR vendor_id IN (SELECT id FROM vendors WHERE owner_id = auth.uid()) OR rider_id = auth.uid()));
CREATE POLICY "Customers create order items" ON order_items FOR INSERT WITH CHECK (
  EXISTS (
    SELECT 1 FROM orders o
    WHERE o.id = order_id
      AND o.customer_id = auth.uid()
      AND o.status = 'PENDING_PAYMENT'
  )
);

-- Escrow transactions policies
CREATE POLICY "Order participants see escrow" ON escrow_transactions FOR SELECT USING (order_id IN (SELECT id FROM orders WHERE customer_id = auth.uid() OR vendor_id IN (SELECT id FROM vendors WHERE owner_id = auth.uid())));

-- Delivery verifications policies
CREATE POLICY "Order participants see verifications" ON delivery_verifications FOR SELECT USING (order_id IN (SELECT id FROM orders WHERE customer_id = auth.uid() OR rider_id = auth.uid() OR vendor_id IN (SELECT id FROM vendors WHERE owner_id = auth.uid())));
CREATE POLICY "Riders insert verifications" ON delivery_verifications FOR INSERT WITH CHECK (EXISTS (SELECT 1 FROM orders o WHERE o.id = order_id AND o.rider_id = auth.uid()));

-- Updated trigger
CREATE OR REPLACE FUNCTION update_updated_at() RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER profiles_updated_at BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER vendors_updated_at BEFORE UPDATE ON vendors FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER products_updated_at BEFORE UPDATE ON products FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER orders_updated_at BEFORE UPDATE ON orders FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER escrow_transactions_updated_at BEFORE UPDATE ON escrow_transactions FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- Identity fields and roles are immutable for ordinary users.
CREATE OR REPLACE FUNCTION protect_profile_identity() RETURNS TRIGGER AS $$
BEGIN
  IF NEW.id <> OLD.id OR NEW.email <> OLD.email OR NEW.role <> OLD.role THEN
    IF NOT (current_user_role() = 'admin') THEN
      RAISE EXCEPTION 'Profile identity and role cannot be changed';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public;

CREATE TRIGGER profiles_protect_identity BEFORE UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION protect_profile_identity();
