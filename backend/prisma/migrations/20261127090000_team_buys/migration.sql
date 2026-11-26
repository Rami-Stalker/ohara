-- «اشتري مع صديقاتك»: team prices.
-- CreateEnum
CREATE TYPE "TeamBuyStatus" AS ENUM ('OPEN', 'COMPLETE', 'EXPIRED');

-- AlterTable
ALTER TABLE "seller_offers" ADD COLUMN     "team_price" DECIMAL(18,4),
ADD COLUMN     "team_size" INTEGER;

-- CreateTable
CREATE TABLE "team_buys" (
    "id" UUID NOT NULL,
    "offer_id" UUID NOT NULL,
    "leader_id" UUID NOT NULL,
    "code" TEXT NOT NULL,
    "size" INTEGER NOT NULL,
    "status" "TeamBuyStatus" NOT NULL DEFAULT 'OPEN',
    "expires_at" TIMESTAMP(3) NOT NULL,
    "completed_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "team_buys_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "team_buy_members" (
    "id" UUID NOT NULL,
    "team_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "joined_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "used_at" TIMESTAMP(3),
    "order_id" UUID,

    CONSTRAINT "team_buy_members_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "team_buys_code_key" ON "team_buys"("code");

-- CreateIndex
CREATE INDEX "team_buys_offer_id_status_expires_at_idx" ON "team_buys"("offer_id", "status", "expires_at");

-- CreateIndex
CREATE INDEX "team_buys_status_expires_at_idx" ON "team_buys"("status", "expires_at");

-- CreateIndex
CREATE INDEX "team_buy_members_user_id_used_at_idx" ON "team_buy_members"("user_id", "used_at");

-- CreateIndex
CREATE UNIQUE INDEX "team_buy_members_team_id_user_id_key" ON "team_buy_members"("team_id", "user_id");

-- AddForeignKey
ALTER TABLE "team_buys" ADD CONSTRAINT "team_buys_offer_id_fkey" FOREIGN KEY ("offer_id") REFERENCES "seller_offers"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "team_buys" ADD CONSTRAINT "team_buys_leader_id_fkey" FOREIGN KEY ("leader_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "team_buy_members" ADD CONSTRAINT "team_buy_members_team_id_fkey" FOREIGN KEY ("team_id") REFERENCES "team_buys"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "team_buy_members" ADD CONSTRAINT "team_buy_members_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

