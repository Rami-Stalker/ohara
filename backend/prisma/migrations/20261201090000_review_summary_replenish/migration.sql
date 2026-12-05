-- «ملخص المراجعات» cache and replenishment reminders.
-- AlterTable
ALTER TABLE "order_items" ADD COLUMN     "replenish_reminded_at" TIMESTAMP(3);

-- CreateTable
CREATE TABLE "review_summaries" (
    "product_id" UUID NOT NULL,
    "summary" TEXT NOT NULL,
    "source" TEXT NOT NULL DEFAULT 'rules',
    "digest" JSONB NOT NULL,
    "reviews_count" INTEGER NOT NULL,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "review_summaries_pkey" PRIMARY KEY ("product_id")
);

-- AddForeignKey
ALTER TABLE "review_summaries" ADD CONSTRAINT "review_summaries_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "products"("id") ON DELETE CASCADE ON UPDATE CASCADE;

