-- «هدية برابط»: a gift whose recipient writes her own address.
-- CreateEnum
CREATE TYPE "GiftClaimStatus" AS ENUM ('PENDING', 'CLAIMED', 'EXPIRED');

-- CreateTable
CREATE TABLE "gift_claims" (
    "id" UUID NOT NULL,
    "order_id" UUID NOT NULL,
    "token" TEXT NOT NULL,
    "recipient_name" TEXT NOT NULL,
    "recipient_phone" TEXT NOT NULL,
    "status" "GiftClaimStatus" NOT NULL DEFAULT 'PENDING',
    "expires_at" TIMESTAMP(3) NOT NULL,
    "claimed_at" TIMESTAMP(3),
    "reminder_sent_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "gift_claims_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "gift_claims_order_id_key" ON "gift_claims"("order_id");

-- CreateIndex
CREATE UNIQUE INDEX "gift_claims_token_key" ON "gift_claims"("token");

-- CreateIndex
CREATE INDEX "gift_claims_status_expires_at_idx" ON "gift_claims"("status", "expires_at");

-- AddForeignKey
ALTER TABLE "gift_claims" ADD CONSTRAINT "gift_claims_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "orders"("id") ON DELETE CASCADE ON UPDATE CASCADE;

