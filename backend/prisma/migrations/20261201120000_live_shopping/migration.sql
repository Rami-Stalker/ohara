-- «بث مباشر»: live shopping streams, pinned products, comments, reminders.
-- CreateEnum
CREATE TYPE "LiveStreamStatus" AS ENUM ('SCHEDULED', 'LIVE', 'ENDED', 'CANCELLED');

-- CreateTable
CREATE TABLE "live_streams" (
    "id" UUID NOT NULL,
    "seller_id" UUID NOT NULL,
    "title" TEXT NOT NULL,
    "cover_url" TEXT,
    "status" "LiveStreamStatus" NOT NULL DEFAULT 'SCHEDULED',
    "scheduled_at" TIMESTAMP(3),
    "started_at" TIMESTAMP(3),
    "ended_at" TIMESTAMP(3),
    "room" TEXT NOT NULL,
    "coupon_id" UUID,
    "viewers_peak" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "live_streams_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "live_stream_products" (
    "stream_id" UUID NOT NULL,
    "offer_id" UUID NOT NULL,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "pinned_at" TIMESTAMP(3),

    CONSTRAINT "live_stream_products_pkey" PRIMARY KEY ("stream_id","offer_id")
);

-- CreateTable
CREATE TABLE "live_stream_comments" (
    "id" UUID NOT NULL,
    "stream_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "text" TEXT NOT NULL,
    "hidden_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "live_stream_comments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "live_stream_reminders" (
    "stream_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "notified_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "live_stream_reminders_pkey" PRIMARY KEY ("stream_id","user_id")
);

-- CreateIndex
CREATE UNIQUE INDEX "live_streams_room_key" ON "live_streams"("room");

-- CreateIndex
CREATE INDEX "live_streams_status_scheduled_at_idx" ON "live_streams"("status", "scheduled_at");

-- CreateIndex
CREATE INDEX "live_streams_seller_id_status_idx" ON "live_streams"("seller_id", "status");

-- CreateIndex
CREATE INDEX "live_stream_comments_stream_id_created_at_idx" ON "live_stream_comments"("stream_id", "created_at");

-- AddForeignKey
ALTER TABLE "live_streams" ADD CONSTRAINT "live_streams_seller_id_fkey" FOREIGN KEY ("seller_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_streams" ADD CONSTRAINT "live_streams_coupon_id_fkey" FOREIGN KEY ("coupon_id") REFERENCES "coupons"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_products" ADD CONSTRAINT "live_stream_products_stream_id_fkey" FOREIGN KEY ("stream_id") REFERENCES "live_streams"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_products" ADD CONSTRAINT "live_stream_products_offer_id_fkey" FOREIGN KEY ("offer_id") REFERENCES "seller_offers"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_comments" ADD CONSTRAINT "live_stream_comments_stream_id_fkey" FOREIGN KEY ("stream_id") REFERENCES "live_streams"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_comments" ADD CONSTRAINT "live_stream_comments_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_reminders" ADD CONSTRAINT "live_stream_reminders_stream_id_fkey" FOREIGN KEY ("stream_id") REFERENCES "live_streams"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "live_stream_reminders" ADD CONSTRAINT "live_stream_reminders_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

