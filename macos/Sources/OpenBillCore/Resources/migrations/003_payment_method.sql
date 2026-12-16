ALTER TABLE transactions ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT '';
