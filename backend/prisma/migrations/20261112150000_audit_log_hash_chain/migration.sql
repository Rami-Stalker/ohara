-- A tamper-evident audit trail.
--
-- The audit log is the record an incident review reads, and nothing stopped a
-- line in it from being edited or removed afterwards: a bad migration, a
-- careless script, or someone covering their tracks left no sign. Every line
-- is now linked to the one before it by a SHA-256 hash, computed by the
-- database itself so that every writer — `AuditService`, the admin request
-- interceptor, the shop activity trail, the broadcast audit — is covered
-- without one of them having to remember.
--
-- What this proves and what it does not: an edit, an insertion out of order,
-- or the removal of a line from the middle all break the chain and are found
-- by `GET /admin/audit-logs/verify`. Someone with the database owner's
-- password can switch the triggers off and rewrite the whole chain; that is
-- why the verifier reports the head hash, which can be written down outside
-- the database and compared later.

ALTER TABLE "audit_logs"
    ADD COLUMN "chain_seq" BIGINT,
    ADD COLUMN "actor_ref" TEXT,
    ADD COLUMN "prev_hash" TEXT,
    ADD COLUMN "row_hash" TEXT;

CREATE SEQUENCE "audit_logs_chain_seq";

CREATE TABLE "audit_log_pruned" (
    "chain_seq" BIGINT NOT NULL,
    "row_hash" TEXT NOT NULL,
    "severity" "AuditSeverity" NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL,
    "pruned_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "audit_log_pruned_pkey" PRIMARY KEY ("chain_seq")
);

-- One line's hash: the previous hash and every field that says what happened.
-- The unit separator keeps fields from running into each other, and chr(1)
-- stands for NULL so that a missing value and an empty one hash differently.
-- `actor_ref`, not `actor_id`: the foreign key may be nulled when an account
-- is deleted, and that must not read as tampering.
CREATE FUNCTION "audit_row_hash"(prev TEXT, r "audit_logs") RETURNS TEXT
LANGUAGE sql IMMUTABLE AS $$
  SELECT encode(sha256(convert_to(concat_ws(chr(31),
    coalesce(prev, chr(1)),
    r."id"::text,
    r."chain_seq"::text,
    coalesce(r."actor_ref", chr(1)),
    r."action",
    r."category",
    r."outcome",
    r."severity"::text,
    coalesce(r."target_type", chr(1)),
    coalesce(r."target_id", chr(1)),
    coalesce(r."ip_address", chr(1)),
    coalesce(r."user_agent", chr(1)),
    coalesce(r."metadata"::text, chr(1)),
    to_char(r."created_at", 'YYYY-MM-DD"T"HH24:MI:SS.MS')
  ), 'UTF8')), 'hex')
$$;

-- Existing lines, chained in the order they were written.
DO $$
DECLARE
  r "audit_logs";
  last TEXT := NULL;
BEGIN
  FOR r IN SELECT * FROM "audit_logs" ORDER BY "created_at", "id" LOOP
    r."chain_seq" := nextval('"audit_logs_chain_seq"');
    r."actor_ref" := r."actor_id"::text;
    r."created_at" := date_trunc('milliseconds', r."created_at");
    r."prev_hash" := last;
    r."row_hash" := "audit_row_hash"(last, r);
    UPDATE "audit_logs" SET
      "chain_seq" = r."chain_seq",
      "actor_ref" = r."actor_ref",
      "created_at" = r."created_at",
      "prev_hash" = r."prev_hash",
      "row_hash" = r."row_hash"
    WHERE "id" = r."id";
    last := r."row_hash";
  END LOOP;
END $$;

CREATE UNIQUE INDEX "audit_logs_chain_seq_key" ON "audit_logs"("chain_seq");

-- New lines. One at a time across the whole table — an advisory lock held to
-- the end of the writing transaction — so two lines written in the same
-- instant cannot both claim the same predecessor.
CREATE FUNCTION "audit_logs_chain"() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  last TEXT;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('audit_logs_chain'));
  NEW."chain_seq" := nextval('"audit_logs_chain_seq"');
  NEW."actor_ref" := NEW."actor_id"::text;
  -- Stored at the precision it is hashed at, so the two always agree.
  NEW."created_at" := date_trunc('milliseconds', NEW."created_at");
  SELECT t."row_hash" INTO last FROM (
    (SELECT "chain_seq", "row_hash" FROM "audit_logs"
       WHERE "chain_seq" IS NOT NULL ORDER BY "chain_seq" DESC LIMIT 1)
    UNION ALL
    (SELECT "chain_seq", "row_hash" FROM "audit_log_pruned"
       ORDER BY "chain_seq" DESC LIMIT 1)
  ) t ORDER BY t."chain_seq" DESC LIMIT 1;
  NEW."prev_hash" := last;
  NEW."row_hash" := "audit_row_hash"(last, NEW);
  RETURN NEW;
END $$;

CREATE TRIGGER "audit_logs_chain"
  BEFORE INSERT ON "audit_logs"
  FOR EACH ROW EXECUTE FUNCTION "audit_logs_chain"();

-- Append-only. The single change allowed is the foreign key letting go of an
-- actor whose account was deleted (`ON DELETE SET NULL`); the hash covers
-- `actor_ref`, which keeps the id.
CREATE FUNCTION "audit_logs_append_only"() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW."actor_id" IS NULL
     AND (to_jsonb(NEW) - 'actor_id') = (to_jsonb(OLD) - 'actor_id') THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'audit_logs is append-only: a line cannot be changed'
    USING ERRCODE = 'insufficient_privilege';
END $$;

CREATE TRIGGER "audit_logs_append_only"
  BEFORE UPDATE ON "audit_logs"
  FOR EACH ROW EXECUTE FUNCTION "audit_logs_append_only"();

-- A removed line leaves its hash. The verifier accepts a removal that the
-- retention policy explains (routine INFO lines over 400 days old) and
-- reports any other.
CREATE FUNCTION "audit_logs_prune"() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF OLD."chain_seq" IS NOT NULL THEN
    INSERT INTO "audit_log_pruned" ("chain_seq", "row_hash", "severity", "created_at", "pruned_at")
    VALUES (OLD."chain_seq", OLD."row_hash", OLD."severity", OLD."created_at", CURRENT_TIMESTAMP)
    ON CONFLICT ("chain_seq") DO NOTHING;
  END IF;
  RETURN OLD;
END $$;

CREATE TRIGGER "audit_logs_prune"
  BEFORE DELETE ON "audit_logs"
  FOR EACH ROW EXECUTE FUNCTION "audit_logs_prune"();

-- The tombstones are part of the evidence; they do not change either.
CREATE FUNCTION "audit_log_pruned_frozen"() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'audit_log_pruned is append-only'
    USING ERRCODE = 'insufficient_privilege';
END $$;

CREATE TRIGGER "audit_log_pruned_frozen"
  BEFORE UPDATE OR DELETE ON "audit_log_pruned"
  FOR EACH ROW EXECUTE FUNCTION "audit_log_pruned_frozen"();
