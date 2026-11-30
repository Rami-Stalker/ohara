-- Fixed LOGIN codes for named, existing accounts (closed-test testers, the
-- store reviewer). Only the peppered digest is stored; every row has an end.
CREATE TABLE "fixed_login_codes" (
    "user_id" UUID NOT NULL,
    "code_hash" TEXT NOT NULL,
    "enabled" BOOLEAN NOT NULL DEFAULT true,
    "expires_at" TIMESTAMP(3) NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "fixed_login_codes_pkey" PRIMARY KEY ("user_id")
);

ALTER TABLE "fixed_login_codes" ADD CONSTRAINT "fixed_login_codes_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Reached only through the API, never through Supabase's public REST roles.
ALTER TABLE "fixed_login_codes" ENABLE ROW LEVEL SECURITY;
