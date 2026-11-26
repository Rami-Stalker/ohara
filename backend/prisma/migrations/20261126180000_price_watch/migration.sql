-- «سجل السعر» and «نبّهيني إذا نزل السعر».
-- CreateTable
CREATE TABLE "product_price_daily" (
    "product_id" UUID NOT NULL,
    "day" DATE NOT NULL,
    "low_syp" DECIMAL(18,4) NOT NULL,
    "high_syp" DECIMAL(18,4) NOT NULL,
    "last_syp" DECIMAL(18,4) NOT NULL,

    CONSTRAINT "product_price_daily_pkey" PRIMARY KEY ("product_id","day")
);

-- CreateTable
CREATE TABLE "price_alerts" (
    "id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "product_id" UUID NOT NULL,
    "target_syp" DECIMAL(18,4) NOT NULL,
    "triggered_at" TIMESTAMP(3),
    "notified_price_syp" DECIMAL(18,4),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "price_alerts_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "price_alerts_product_id_triggered_at_idx" ON "price_alerts"("product_id", "triggered_at");

-- CreateIndex
CREATE UNIQUE INDEX "price_alerts_user_id_product_id_key" ON "price_alerts"("user_id", "product_id");

-- AddForeignKey
ALTER TABLE "product_price_daily" ADD CONSTRAINT "product_price_daily_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "products"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "price_alerts" ADD CONSTRAINT "price_alerts_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "price_alerts" ADD CONSTRAINT "price_alerts_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "products"("id") ON DELETE CASCADE ON UPDATE CASCADE;

