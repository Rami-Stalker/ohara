-- «المقرّبات» and interactive story stickers (poll, question box, countdown).
-- CreateEnum
CREATE TYPE "StoryStickerKind" AS ENUM ('POLL', 'QUESTION', 'COUNTDOWN');

-- AlterEnum
ALTER TYPE "CommerceContentVisibility" ADD VALUE 'CLOSE_FRIENDS';

-- CreateTable
CREATE TABLE "close_friends" (
    "owner_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "close_friends_pkey" PRIMARY KEY ("owner_id","friend_id")
);

-- CreateTable
CREATE TABLE "story_sticker_responses" (
    "id" UUID NOT NULL,
    "content_id" UUID NOT NULL,
    "sticker_id" TEXT NOT NULL,
    "user_id" UUID NOT NULL,
    "kind" "StoryStickerKind" NOT NULL,
    "option_index" INTEGER,
    "text" TEXT,
    "notified_at" TIMESTAMP(3),
    "remind_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "story_sticker_responses_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "close_friends_friend_id_idx" ON "close_friends"("friend_id");

-- CreateIndex
CREATE INDEX "story_sticker_responses_content_id_sticker_id_idx" ON "story_sticker_responses"("content_id", "sticker_id");

-- CreateIndex
CREATE INDEX "story_sticker_responses_kind_remind_at_notified_at_idx" ON "story_sticker_responses"("kind", "remind_at", "notified_at");

-- CreateIndex
CREATE UNIQUE INDEX "story_sticker_responses_content_id_sticker_id_user_id_key" ON "story_sticker_responses"("content_id", "sticker_id", "user_id");

-- AddForeignKey
ALTER TABLE "close_friends" ADD CONSTRAINT "close_friends_owner_id_fkey" FOREIGN KEY ("owner_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "close_friends" ADD CONSTRAINT "close_friends_friend_id_fkey" FOREIGN KEY ("friend_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "story_sticker_responses" ADD CONSTRAINT "story_sticker_responses_content_id_fkey" FOREIGN KEY ("content_id") REFERENCES "commerce_contents"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "story_sticker_responses" ADD CONSTRAINT "story_sticker_responses_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

