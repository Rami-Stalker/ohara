-- When a seller was told a parcel is due to be prepared (or late), so the
-- hourly check tells her once per parcel rather than every hour.
ALTER TABLE "seller_orders" ADD COLUMN "prep_alerted_at" TIMESTAMP(3);
