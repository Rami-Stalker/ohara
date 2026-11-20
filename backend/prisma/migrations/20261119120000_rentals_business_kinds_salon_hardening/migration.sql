-- «تأجير الفساتين والأزياء», business kinds, and salon hardening.
--
--  1. `users.business_kind` — which workspace a seller account opens: a
--     boutique, a salon, or a rental shop. Chooses the experience, never the
--     permissions.
--  2. The rental tables. See docs/RENTALS.md for the one invariant (a piece is
--     never lent twice for the same day) and why no money moves through them.
--  3. Salons: `min_price_syp` so «الأرخص أولاً» sorts on an index, and the
--     columns an atomic reschedule records.
--  4. RBAC rows for `rental:manage` / `rental:book`, and — catching up a gap —
--     for `salon:manage` / `appointment:book`, which were added to the code and
--     never to a database seeded before them. `resolvePermissions` lets a
--     present-but-stale table override the code, so without these rows a
--     salon owner on such a database is refused her own workspace.

-- CreateEnum
CREATE TYPE "BusinessKind" AS ENUM ('STORE', 'SALON', 'RENTAL');

-- CreateEnum
CREATE TYPE "RentalShopStatus" AS ENUM ('DRAFT', 'ACTIVE', 'SUSPENDED');

-- CreateEnum
CREATE TYPE "RentalCategory" AS ENUM ('WEDDING_DRESS', 'EVENING_DRESS', 'ENGAGEMENT_DRESS', 'TRADITIONAL', 'ABAYA', 'KIDS', 'ACCESSORIES', 'JEWELRY', 'BAGS', 'SHOES', 'OTHER');

-- CreateEnum
CREATE TYPE "RentalFulfilment" AS ENUM ('PICKUP', 'DELIVERY');

-- CreateEnum
CREATE TYPE "RentalBookingStatus" AS ENUM ('REQUESTED', 'CONFIRMED', 'PICKED_UP', 'RETURNED', 'COMPLETED', 'CANCELLED', 'DECLINED', 'NO_SHOW');

-- CreateEnum
CREATE TYPE "RentalActor" AS ENUM ('CUSTOMER', 'SHOP', 'SYSTEM');

-- AlterEnum
ALTER TYPE "NotificationType" ADD VALUE 'rental';

-- AlterTable
ALTER TABLE "appointments" ADD COLUMN     "reschedule_count" INTEGER NOT NULL DEFAULT 0,
ADD COLUMN     "rescheduled_at" TIMESTAMP(3),
ADD COLUMN     "rescheduled_by" "AppointmentActor";

-- AlterTable
ALTER TABLE "salons" ADD COLUMN     "min_price_syp" DECIMAL(18,4);

-- AlterTable
ALTER TABLE "users" ADD COLUMN     "business_kind" "BusinessKind" NOT NULL DEFAULT 'STORE';

-- CreateTable
CREATE TABLE "rental_shops" (
    "id" UUID NOT NULL,
    "owner_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "tagline" TEXT,
    "about" TEXT,
    "status" "RentalShopStatus" NOT NULL DEFAULT 'DRAFT',
    "governorate" TEXT NOT NULL,
    "city" TEXT NOT NULL,
    "district" TEXT,
    "address_line" TEXT NOT NULL,
    "landmark" TEXT,
    "latitude" DOUBLE PRECISION,
    "longitude" DOUBLE PRECISION,
    "phone" TEXT,
    "whatsapp" TEXT,
    "logo_url" TEXT,
    "cover_url" TEXT,
    "closed_weekdays" INTEGER[] DEFAULT ARRAY[5]::INTEGER[],
    "opens_at" VARCHAR(5) NOT NULL DEFAULT '10:00',
    "closes_at" VARCHAR(5) NOT NULL DEFAULT '21:00',
    "lead_days" INTEGER NOT NULL DEFAULT 1,
    "horizon_days" INTEGER NOT NULL DEFAULT 180,
    "min_rental_days" INTEGER NOT NULL DEFAULT 1,
    "max_rental_days" INTEGER NOT NULL DEFAULT 7,
    "cleaning_buffer_days" INTEGER NOT NULL DEFAULT 1,
    "cancellation_hours" INTEGER NOT NULL DEFAULT 48,
    "instant_booking" BOOLEAN NOT NULL DEFAULT false,
    "delivers" BOOLEAN NOT NULL DEFAULT false,
    "delivery_fee" DECIMAL(18,4),
    "offers_alterations" BOOLEAN NOT NULL DEFAULT false,
    "rental_terms" TEXT,
    "currency" "Currency" NOT NULL DEFAULT 'SYP',
    "rating" DOUBLE PRECISION NOT NULL DEFAULT 0,
    "reviews_count" INTEGER NOT NULL DEFAULT 0,
    "bookings_count" INTEGER NOT NULL DEFAULT 0,
    "items_count" INTEGER NOT NULL DEFAULT 0,
    "min_price_syp" DECIMAL(18,4),
    "is_featured" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "rental_shops_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_shop_media" (
    "id" UUID NOT NULL,
    "shop_id" UUID NOT NULL,
    "url" TEXT NOT NULL,
    "type" "MediaType" NOT NULL DEFAULT 'image',
    "blur_hash" TEXT,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "rental_shop_media_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_closures" (
    "id" UUID NOT NULL,
    "shop_id" UUID NOT NULL,
    "date" DATE NOT NULL,
    "reason" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "rental_closures_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_items" (
    "id" UUID NOT NULL,
    "shop_id" UUID NOT NULL,
    "title" TEXT NOT NULL,
    "description" TEXT,
    "category" "RentalCategory" NOT NULL DEFAULT 'OTHER',
    "color" TEXT,
    "designer" TEXT,
    "material" TEXT,
    "includes" TEXT,
    "price" DECIMAL(18,4) NOT NULL,
    "base_period_days" INTEGER NOT NULL DEFAULT 3,
    "extra_day_price" DECIMAL(18,4),
    "deposit" DECIMAL(18,4) NOT NULL DEFAULT 0,
    "late_fee_per_day" DECIMAL(18,4),
    "retail_value" DECIMAL(18,4),
    "currency" "Currency" NOT NULL DEFAULT 'SYP',
    "price_syp" DECIMAL(18,4),
    "size_notes" TEXT,
    "care_notes" TEXT,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "rating" DOUBLE PRECISION NOT NULL DEFAULT 0,
    "reviews_count" INTEGER NOT NULL DEFAULT 0,
    "bookings_count" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "rental_items_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_item_media" (
    "id" UUID NOT NULL,
    "item_id" UUID NOT NULL,
    "url" TEXT NOT NULL,
    "type" "MediaType" NOT NULL DEFAULT 'image',
    "blur_hash" TEXT,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "rental_item_media_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_item_variants" (
    "id" UUID NOT NULL,
    "item_id" UUID NOT NULL,
    "size" VARCHAR(24) NOT NULL,
    "quantity" INTEGER NOT NULL DEFAULT 1,
    "bust_cm" INTEGER,
    "waist_cm" INTEGER,
    "hips_cm" INTEGER,
    "length_cm" INTEGER,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "rental_item_variants_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_bookings" (
    "id" UUID NOT NULL,
    "reference" VARCHAR(16) NOT NULL,
    "shop_id" UUID NOT NULL,
    "customer_id" UUID NOT NULL,
    "item_id" UUID NOT NULL,
    "variant_id" UUID NOT NULL,
    "status" "RentalBookingStatus" NOT NULL DEFAULT 'REQUESTED',
    "start_date" DATE NOT NULL,
    "end_date" DATE NOT NULL,
    "blocked_until" DATE NOT NULL,
    "item_title" TEXT NOT NULL,
    "size" VARCHAR(24) NOT NULL,
    "rental_days" INTEGER NOT NULL,
    "rental_price" DECIMAL(18,4) NOT NULL,
    "deposit" DECIMAL(18,4) NOT NULL,
    "delivery_fee" DECIMAL(18,4) NOT NULL DEFAULT 0,
    "late_fee_per_day" DECIMAL(18,4),
    "currency" "Currency" NOT NULL DEFAULT 'SYP',
    "fulfilment" "RentalFulfilment" NOT NULL DEFAULT 'PICKUP',
    "address_id" UUID,
    "customer_note" TEXT,
    "shop_note" TEXT,
    "confirmed_at" TIMESTAMP(3),
    "picked_up_at" TIMESTAMP(3),
    "returned_at" TIMESTAMP(3),
    "completed_at" TIMESTAMP(3),
    "cancelled_at" TIMESTAMP(3),
    "cancelled_by" "RentalActor",
    "cancellation_reason" TEXT,
    "cancelled_late" BOOLEAN NOT NULL DEFAULT false,
    "late_days" INTEGER NOT NULL DEFAULT 0,
    "late_fee" DECIMAL(18,4) NOT NULL DEFAULT 0,
    "deposit_deduction" DECIMAL(18,4) NOT NULL DEFAULT 0,
    "deduction_reason" TEXT,
    "rescheduled_at" TIMESTAMP(3),
    "rescheduled_by" "RentalActor",
    "reschedule_count" INTEGER NOT NULL DEFAULT 0,
    "pickup_reminder_sent_at" TIMESTAMP(3),
    "return_reminder_sent_at" TIMESTAMP(3),
    "overdue_notified_on" DATE,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "rental_bookings_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "rental_reviews" (
    "id" UUID NOT NULL,
    "booking_id" UUID NOT NULL,
    "shop_id" UUID NOT NULL,
    "item_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "rating" INTEGER NOT NULL,
    "fit" VARCHAR(8),
    "body" TEXT,
    "status" "ReviewStatus" NOT NULL DEFAULT 'APPROVED',
    "shop_reply" TEXT,
    "shop_replied_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "rental_reviews_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "rental_shops_slug_key" ON "rental_shops"("slug");

-- CreateIndex
CREATE INDEX "rental_shops_status_governorate_city_idx" ON "rental_shops"("status", "governorate", "city");

-- CreateIndex
CREATE INDEX "rental_shops_status_rating_idx" ON "rental_shops"("status", "rating");

-- CreateIndex
CREATE INDEX "rental_shops_status_min_price_syp_idx" ON "rental_shops"("status", "min_price_syp");

-- CreateIndex
CREATE INDEX "rental_shops_owner_id_idx" ON "rental_shops"("owner_id");

-- CreateIndex
CREATE INDEX "rental_shop_media_shop_id_sort_order_idx" ON "rental_shop_media"("shop_id", "sort_order");

-- CreateIndex
CREATE UNIQUE INDEX "rental_closures_shop_id_date_key" ON "rental_closures"("shop_id", "date");

-- CreateIndex
CREATE INDEX "rental_items_shop_id_is_active_sort_order_idx" ON "rental_items"("shop_id", "is_active", "sort_order");

-- CreateIndex
CREATE INDEX "rental_items_category_is_active_idx" ON "rental_items"("category", "is_active");

-- CreateIndex
CREATE INDEX "rental_items_is_active_price_syp_idx" ON "rental_items"("is_active", "price_syp");

-- CreateIndex
CREATE INDEX "rental_item_media_item_id_sort_order_idx" ON "rental_item_media"("item_id", "sort_order");

-- CreateIndex
CREATE UNIQUE INDEX "rental_item_variants_item_id_size_key" ON "rental_item_variants"("item_id", "size");

-- CreateIndex
CREATE UNIQUE INDEX "rental_bookings_reference_key" ON "rental_bookings"("reference");

-- CreateIndex
CREATE INDEX "rental_bookings_variant_id_start_date_blocked_until_idx" ON "rental_bookings"("variant_id", "start_date", "blocked_until");

-- CreateIndex
CREATE INDEX "rental_bookings_shop_id_status_start_date_idx" ON "rental_bookings"("shop_id", "status", "start_date");

-- CreateIndex
CREATE INDEX "rental_bookings_customer_id_start_date_idx" ON "rental_bookings"("customer_id", "start_date" DESC);

-- CreateIndex
CREATE INDEX "rental_bookings_status_start_date_idx" ON "rental_bookings"("status", "start_date");

-- CreateIndex
CREATE INDEX "rental_bookings_status_end_date_idx" ON "rental_bookings"("status", "end_date");

-- CreateIndex
CREATE INDEX "rental_bookings_item_id_idx" ON "rental_bookings"("item_id");

-- CreateIndex
CREATE INDEX "rental_bookings_address_id_idx" ON "rental_bookings"("address_id");

-- CreateIndex
CREATE UNIQUE INDEX "rental_reviews_booking_id_key" ON "rental_reviews"("booking_id");

-- CreateIndex
CREATE INDEX "rental_reviews_shop_id_status_created_at_idx" ON "rental_reviews"("shop_id", "status", "created_at" DESC);

-- CreateIndex
CREATE INDEX "rental_reviews_item_id_status_idx" ON "rental_reviews"("item_id", "status");

-- CreateIndex
CREATE INDEX "rental_reviews_user_id_idx" ON "rental_reviews"("user_id");

-- CreateIndex
CREATE INDEX "salons_status_min_price_syp_idx" ON "salons"("status", "min_price_syp");

-- AddForeignKey
ALTER TABLE "rental_shops" ADD CONSTRAINT "rental_shops_owner_id_fkey" FOREIGN KEY ("owner_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_shop_media" ADD CONSTRAINT "rental_shop_media_shop_id_fkey" FOREIGN KEY ("shop_id") REFERENCES "rental_shops"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_closures" ADD CONSTRAINT "rental_closures_shop_id_fkey" FOREIGN KEY ("shop_id") REFERENCES "rental_shops"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_items" ADD CONSTRAINT "rental_items_shop_id_fkey" FOREIGN KEY ("shop_id") REFERENCES "rental_shops"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_item_media" ADD CONSTRAINT "rental_item_media_item_id_fkey" FOREIGN KEY ("item_id") REFERENCES "rental_items"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_item_variants" ADD CONSTRAINT "rental_item_variants_item_id_fkey" FOREIGN KEY ("item_id") REFERENCES "rental_items"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_bookings" ADD CONSTRAINT "rental_bookings_shop_id_fkey" FOREIGN KEY ("shop_id") REFERENCES "rental_shops"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_bookings" ADD CONSTRAINT "rental_bookings_customer_id_fkey" FOREIGN KEY ("customer_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_bookings" ADD CONSTRAINT "rental_bookings_item_id_fkey" FOREIGN KEY ("item_id") REFERENCES "rental_items"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_bookings" ADD CONSTRAINT "rental_bookings_variant_id_fkey" FOREIGN KEY ("variant_id") REFERENCES "rental_item_variants"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_bookings" ADD CONSTRAINT "rental_bookings_address_id_fkey" FOREIGN KEY ("address_id") REFERENCES "addresses"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_reviews" ADD CONSTRAINT "rental_reviews_booking_id_fkey" FOREIGN KEY ("booking_id") REFERENCES "rental_bookings"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_reviews" ADD CONSTRAINT "rental_reviews_shop_id_fkey" FOREIGN KEY ("shop_id") REFERENCES "rental_shops"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_reviews" ADD CONSTRAINT "rental_reviews_item_id_fkey" FOREIGN KEY ("item_id") REFERENCES "rental_items"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "rental_reviews" ADD CONSTRAINT "rental_reviews_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;


-- ── Backfills ───────────────────────────────────────────────────────────────

-- The cheapest live service per salon, as `refreshServicesCount` keeps it.
UPDATE "salons" s
   SET "min_price_syp" = sub.min_price
  FROM (
    SELECT "salon_id", MIN("price_syp") AS min_price
      FROM "salon_services"
     WHERE "is_active"
     GROUP BY "salon_id"
  ) sub
 WHERE sub."salon_id" = s."id";

-- A seller who runs a salon and lists nothing is a salon, and should open on
-- her calendar rather than on an empty catalogue.
UPDATE "users" u
   SET "business_kind" = 'SALON'
 WHERE u."role" = 'SELLER'
   AND EXISTS (SELECT 1 FROM "salons" s WHERE s."owner_id" = u."id")
   AND NOT EXISTS (SELECT 1 FROM "seller_offers" o WHERE o."seller_id" = u."id");

-- ── Permissions ─────────────────────────────────────────────────────────────

INSERT INTO "permissions" ("id", "key", "description", "created_at")
SELECT gen_random_uuid(), key, NULL, now()
FROM (VALUES
  ('salon:manage'),
  ('appointment:book'),
  ('rental:manage'),
  ('rental:book')
) AS t(key)
ON CONFLICT ("key") DO NOTHING;

-- Mirrors `rolePermissions` in `src/common/role-permissions.ts`.
INSERT INTO "role_permissions" ("id", "role_id", "permission_id")
SELECT gen_random_uuid(), r."id", p."id"
FROM (VALUES
  ('SELLER',           'salon:manage'),
  ('SELLER',           'appointment:book'),
  ('SELLER',           'rental:manage'),
  ('SELLER',           'rental:book'),
  ('CUSTOMER',         'appointment:book'),
  ('CUSTOMER',         'rental:book'),
  ('ADMIN',            'salon:manage'),
  ('ADMIN',            'appointment:book'),
  ('ADMIN',            'rental:manage'),
  ('ADMIN',            'rental:book'),
  ('OPERATIONS_ADMIN', 'salon:manage'),
  ('OPERATIONS_ADMIN', 'rental:manage'),
  ('SUPER_ADMIN',      'salon:manage'),
  ('SUPER_ADMIN',      'appointment:book'),
  ('SUPER_ADMIN',      'rental:manage'),
  ('SUPER_ADMIN',      'rental:book')
) AS grant_list(role_name, permission_key)
JOIN "roles" r       ON r."name" = grant_list.role_name
JOIN "permissions" p ON p."key"  = grant_list.permission_key
WHERE NOT EXISTS (
  SELECT 1 FROM "role_permissions" rp
   WHERE rp."role_id" = r."id" AND rp."permission_id" = p."id"
);
