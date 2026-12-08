Role: Act as a Senior Full-Stack Mobile Architect and Principal Engineer specializing in Flutter, Node.js, Supabase/PostgreSQL, and African fintech integrations.

Project Overview: Build the foundational codebase and architecture for PickApp, a hyperlocal, on-demand delivery marketplace connecting central market vendors and independent boutiques in Lusaka (specifically targeting Lusaka's Central Marketing Area, Soweto Market, and Northmead) with local customers.

Core Tech Stack:

Frontend (Mobile): Flutter & Dart (Cross-platform Android/iOS, clean state management using Riverpod or BLoC, minimalist and high-contrast UI).

Backend & Database: Node.js (Express/Fastify) + Supabase (PostgreSQL, PostGIS for geolocation, Supabase Auth, Realtime subscriptions, and Storage).

Payments & Escrow: Mobile Money API integration supporting MTN MoMo and Airtel Money with an automated escrow holding state.

Core User Roles & Workflows:

Customer App Flow:

Browse vendors/boutiques by zone (Central Market, Soweto, Northmead) or search specific items.

Place an order and fund the transaction via MTN MoMo or Airtel Money (funds are held in escrow, not released immediately to the vendor).

Track live rider status and view pickup/drop-off verification proofs.

Confirm delivery via a 4-digit OTP or manual confirmation to trigger escrow payout.

Vendor / Boutique Flow:

Receive real-time order notifications.

Accept/reject orders and mark items as "Ready for Pickup."

Hand over package to the assigned rider.

Rider / Courier Flow:

Accept nearby delivery jobs based on PostGIS proximity queries.

Mandatory Verification Step: Capture and upload a geo-tagged photo (with embedded GPS coordinates and timestamp metadata) at both the vendor pickup point and the customer drop-off point before state transitions are permitted.

Technical Deliverables Needed:

Database Schema (PostgreSQL / Supabase): Write the complete SQL migration script including tables for users (with role-based access control for customer, vendor, rider), vendors, products, orders, escrow_transactions, and delivery_verifications (storing image URLs, EXIF/GPS coordinates, and timestamps). Include Row-Level Security (RLS) policies.

Escrow & Payment State Machine (Node.js): Design the API endpoints and webhook handlers for MTN MoMo and Airtel Money collections and disbursements. Clearly define order states (PENDING_PAYMENT, IN_ESCROW, PICKED_UP_VERIFIED, DELIVERED_VERIFIED, RELEASED_TO_VENDOR, DISPUTED).

Flutter Project Structure & Key Screens: Generate a clean, feature-first folder structure and write the Dart code for:

The Geo-Tagged Photo Verification Camera Widget (using camera, geolocator, and image packages to burn or attach GPS coordinates and timestamps before uploading to Supabase Storage).

The Mobile Money Checkout & Escrow Status Screen.

Constraints & Standards:

Optimize image compression for mobile data efficiency on local networks.

Ensure strict idempotency on all payment and escrow release webhooks to prevent double-payouts.

Provide modular, well-documented, production-ready code without placeholder logic for core state transitions.

## Customer-to-rider delivery implementation

The Flutter customer catalog reads active-vendor products and keeps cart state
locally until checkout. `create_customer_orders` creates vendor-specific order
rows atomically, records them under one `order_batch_id`, decrements stock, and
reserves the customer-selected available rider. Rider acceptance and delivery
progress are separate from the existing payment `status`; `delivery_status`
follows `pending -> accepted -> picking_up -> in_transit -> delivered`.

Rider presence and order/chat updates are published through Supabase Realtime.
The rider app updates its location through an injectable `LocationSource`.
Tracking uses OpenStreetMap tiles and a direct rider-to-destination line as an
approximate route; destination coordinates are optional and can be added from
the cart. The order chat stores text and private verification-photo object paths
with GPS coordinates and `captured_at`. A pickup photo is required before
transit, and a drop-off photo before delivery completion.

Apply `supabase/migrations/002_delivery_tracking_chat.sql` after the initial
schema migration. The migration adds the delivery and chat tables, Realtime
publication entries, Storage policies, and participant-specific RLS.
