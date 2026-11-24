-- The nightly trend roll-up reads one whole day of analytics events across
-- every type; no existing index starts with occurred_at. BRIN suits an
-- append-only timestamp and stays a few pages however large the table grows.

-- CreateIndex
CREATE INDEX "analytics_events_occurred_at_idx" ON "analytics_events" USING BRIN ("occurred_at");

