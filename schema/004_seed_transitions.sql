-- 004_seed_transitions.sql
--
-- Seed the allowed-transition tables. Insert a row here to add a new
-- legal transition; the triggers in 003_triggers.sql will accept it
-- automatically.

-- Tasks ---------------------------------------------------------------------

INSERT INTO allowed_task_transitions (from_status, to_status) VALUES
    ('ready',          'active'),
    ('ready',          'cancelled'),
    ('active',         'verifying'),
    ('active',         'blocked'),
    ('active',         'needs-decision'),
    ('active',         'completed'),
    ('active',         'failed'),
    ('active',         'cancelled'),
    ('verifying',      'active'),
    ('verifying',      'completed'),
    ('verifying',      'failed'),
    ('verifying',      'needs-decision'),
    ('blocked',        'ready'),
    ('blocked',        'cancelled'),
    ('needs-decision', 'ready'),
    ('needs-decision', 'failed'),
    ('needs-decision', 'cancelled');

-- Attempts -----------------------------------------------------------------

INSERT INTO allowed_attempt_transitions (from_status, to_status) VALUES
    ('created',          'running'),
    ('running',          'succeeded'),
    ('running',          'failed'),
    ('running',          'blocked'),
    ('running',          'needs-decision'),
    ('running',          'needs-escalation'),
    ('running',          'interrupted'),
    ('running',          'cancelled');

-- Effects ------------------------------------------------------------------

INSERT INTO allowed_effect_transitions (from_status, to_status) VALUES
    ('proposed',                'approved'),
    ('proposed',                'rejected'),
    ('approved',                'applying'),
    ('applying',                'applied'),
    ('applying',                'failed'),
    ('applying',                'reconciliation-required'),
    ('applied',                 'observed'),
    ('reconciliation-required', 'observed'),
    ('reconciliation-required', 'failed'),
    ('reconciliation-required', 'needs-decision');

-- Escalations --------------------------------------------------------------

INSERT INTO allowed_escalation_transitions (from_status, to_status) VALUES
    ('pending',        'approved'),
    ('pending',        'modified'),
    ('pending',        'rejected'),
    ('pending',        'needs-operator');

-- Decisions ----------------------------------------------------------------

INSERT INTO allowed_decision_transitions (from_status, to_status) VALUES
    ('open',     'resolved'),
    ('open',     'cancelled');

-- Sessions -----------------------------------------------------------------

INSERT INTO allowed_session_transitions (from_status, to_status) VALUES
    ('active',      'closed'),
    ('active',      'interrupted');

-- Record that the transition seeds were applied as schema version 4.
INSERT INTO schema_migrations (version, applied_at)
VALUES (4, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));