-- When a seller was last told a listing is about to run out, so the daily
-- forecast tells her once every few days rather than every morning.
ALTER TABLE "seller_offers" ADD COLUMN "stock_alerted_at" TIMESTAMP(3);
