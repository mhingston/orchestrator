-- record-effect-reconciliation.sql
--
-- Coordinator-only. Marks an effect in `applying` as
-- `reconciliation-required`. Called when the coordinator is unsure
-- whether the effect landed (e.g. crash between apply and observe).
-- The next session surfaces the row in
-- `effects_requiring_reconciliation` and refuses to retry
-- automatically.
--
-- Parameters:
--   :effect_id     TEXT
--   :reason_json   TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'reconciliation-required',
    failure_detail = :reason_json
WHERE effect_id = :effect_id AND status = 'applying';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-effect-reconciliation', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;