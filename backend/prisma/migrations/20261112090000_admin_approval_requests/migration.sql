-- Two-person approval for dangerous administrative actions.
--
-- Granting a staff role, marking commission paid and changing a sensitive
-- setting each took effect the moment one person pressed a button. A request
-- now waits here for a second person who holds the same permission.
CREATE TYPE "ApprovalStatus" AS ENUM ('PENDING', 'APPROVED', 'REJECTED', 'CANCELLED', 'EXPIRED');

CREATE TABLE "admin_approval_requests" (
    "id" UUID NOT NULL,
    "action" TEXT NOT NULL,
    "permission" TEXT NOT NULL,
    "target_id" TEXT,
    "payload" JSONB NOT NULL,
    "summary" TEXT NOT NULL,
    "reason" TEXT,
    "status" "ApprovalStatus" NOT NULL DEFAULT 'PENDING',
    "requested_by" UUID NOT NULL,
    "decided_by" UUID,
    "decision_note" TEXT,
    "decided_at" TIMESTAMP(3),
    "expires_at" TIMESTAMP(3) NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "admin_approval_requests_pkey" PRIMARY KEY ("id"),
    -- The rule the whole table exists for, held by the database as well as
    -- the service: nobody approves their own request.
    CONSTRAINT "admin_approval_requests_two_people"
        CHECK ("decided_by" IS NULL OR "decided_by" <> "requested_by" OR "status" = 'CANCELLED')
);

CREATE INDEX "admin_approval_requests_status_created_at_idx" ON "admin_approval_requests"("status", "created_at");
CREATE INDEX "admin_approval_requests_requested_by_idx" ON "admin_approval_requests"("requested_by");

-- One open request per action and target: asking twice is one question.
CREATE UNIQUE INDEX "admin_approval_requests_one_open"
    ON "admin_approval_requests"("action", "target_id")
    WHERE "status" = 'PENDING';

ALTER TABLE "admin_approval_requests" ADD CONSTRAINT "admin_approval_requests_requested_by_fkey"
    FOREIGN KEY ("requested_by") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "admin_approval_requests" ADD CONSTRAINT "admin_approval_requests_decided_by_fkey"
    FOREIGN KEY ("decided_by") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;
