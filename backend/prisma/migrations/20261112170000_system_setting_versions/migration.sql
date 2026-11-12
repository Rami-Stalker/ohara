-- What a setting used to be.
--
-- A setting write replaced its value and kept nothing: the audit line said a
-- change happened (and, for a sensitive one, deliberately not what), but the
-- value it replaced was gone. Putting back a bad change meant remembering it.
CREATE TABLE "system_setting_versions" (
    "id" UUID NOT NULL,
    "setting_key" TEXT NOT NULL,
    "value" JSONB NOT NULL,
    "sensitive" BOOLEAN NOT NULL,
    "changed_by" UUID,
    "restored_from" UUID,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "system_setting_versions_pkey" PRIMARY KEY ("id")
);

CREATE INDEX "system_setting_versions_setting_key_created_at_idx"
    ON "system_setting_versions"("setting_key", "created_at");

-- Today's values are the first version of each.
INSERT INTO "system_setting_versions" ("id", "setting_key", "value", "sensitive", "changed_by", "created_at")
SELECT gen_random_uuid(), "key", "value", "sensitive", "updated_by", "updated_at"
  FROM "system_settings";
