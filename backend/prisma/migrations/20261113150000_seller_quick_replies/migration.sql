-- Saved replies a shop inserts into a chat composer.
CREATE TABLE "seller_quick_replies" (
    "id" UUID NOT NULL,
    "seller_id" UUID NOT NULL,
    "title" TEXT NOT NULL,
    "body" TEXT NOT NULL,
    "usage_count" INTEGER NOT NULL DEFAULT 0,
    "last_used_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "seller_quick_replies_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "seller_quick_replies_seller_id_usage_count_idx" ON "seller_quick_replies"("seller_id", "usage_count");

ALTER TABLE "seller_quick_replies" ADD CONSTRAINT "seller_quick_replies_seller_id_fkey" FOREIGN KEY ("seller_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
