-- «الصالونات والجمال»: sort the directory by price, and freeze a home visit's
-- travel fee on the appointment the way its price already is.

ALTER TABLE "salons" ADD COLUMN "price_from_syp" DECIMAL(18,4);

ALTER TABLE "appointments" ADD COLUMN "travel_fee" DECIMAL(18,4),
ADD COLUMN "travel_fee_currency" "Currency";

-- Backfill from the live menus, so existing salons sort correctly at once.
UPDATE "salons" s
SET "price_from_syp" = sub.min_price
FROM (
    SELECT "salon_id", MIN("price_syp") AS min_price
    FROM "salon_services"
    WHERE "is_active" = true
    GROUP BY "salon_id"
) sub
WHERE sub."salon_id" = s."id";

-- Existing home visits keep the fee their salon charges today: the closest
-- truthful figure available, and better than showing none.
UPDATE "appointments" a
SET "travel_fee" = s."home_service_fee",
    "travel_fee_currency" = s."currency"
FROM "salons" s
WHERE a."salon_id" = s."id"
  AND a."at_home" = true
  AND s."home_service_fee" IS NOT NULL
  AND s."home_service_fee" > 0;

CREATE INDEX "salons_status_price_from_syp_idx" ON "salons"("status", "price_from_syp");
