CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS settings (
    key text PRIMARY KEY,
    value text NOT NULL
);
INSERT INTO settings (key, value) VALUES
    ('base_currency', 'CNY'),
    ('locale', 'zh-CN')
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS accounts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    type text NOT NULL CHECK (type IN ('cash','bank','ewallet','u_card','virtual_card','other')),
    currency char(3) NOT NULL,
    initial_balance numeric(20,6) NOT NULL DEFAULT 0,
    color text NOT NULL DEFAULT '#38bdf8',
    archived boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('income','expense')),
    icon text NOT NULL DEFAULT 'circle',
    built_in boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(name, kind)
);
INSERT INTO categories (name, kind, icon, built_in) VALUES
    ('工资', 'income', 'wallet', true), ('其他收入', 'income', 'plus', true),
    ('餐饮', 'expense', 'utensils', true), ('交通', 'expense', 'car', true),
    ('购物', 'expense', 'shopping-bag', true), ('住房', 'expense', 'house', true),
    ('手续费与损耗', 'expense', 'percent', true), ('其他支出', 'expense', 'circle', true)
ON CONFLICT (name, kind) DO NOTHING;

CREATE TABLE IF NOT EXISTS transactions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind text NOT NULL CHECK (kind IN ('income','expense','transfer')),
    status text NOT NULL DEFAULT 'confirmed' CHECK (status IN ('pending','confirmed')),
    account_id uuid NOT NULL REFERENCES accounts(id),
    destination_account_id uuid REFERENCES accounts(id),
    category_id uuid REFERENCES categories(id),
    amount numeric(20,6) NOT NULL CHECK (amount >= 0),
    destination_amount numeric(20,6),
    currency char(3) NOT NULL,
    destination_currency char(3),
    exchange_rate numeric(24,10),
    occurred_at timestamptz NOT NULL,
    note text NOT NULL DEFAULT '',
    receipt_path text,
    linked_transaction_id uuid REFERENCES transactions(id) ON DELETE SET NULL,
    recurring_rule_id uuid,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((kind = 'transfer' AND destination_account_id IS NOT NULL AND destination_amount IS NOT NULL) OR kind <> 'transfer')
);
CREATE INDEX IF NOT EXISTS transactions_occurred_at_idx ON transactions(occurred_at DESC);
CREATE INDEX IF NOT EXISTS transactions_account_idx ON transactions(account_id);

CREATE TABLE IF NOT EXISTS exchange_rates (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    from_currency char(3) NOT NULL,
    to_currency char(3) NOT NULL,
    rate numeric(24,10) NOT NULL CHECK (rate > 0),
    effective_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS budgets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    category_id uuid REFERENCES categories(id) ON DELETE CASCADE,
    month date NOT NULL,
    amount numeric(20,6) NOT NULL CHECK (amount > 0),
    currency char(3) NOT NULL,
    UNIQUE NULLS NOT DISTINCT (category_id, month)
);

CREATE TABLE IF NOT EXISTS debts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind text NOT NULL CHECK (kind IN ('borrowed','lent')),
    counterparty text NOT NULL,
    amount numeric(20,6) NOT NULL CHECK (amount > 0),
    currency char(3) NOT NULL,
    occurred_at date NOT NULL,
    due_at date,
    note text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS debt_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    debt_id uuid NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
    amount numeric(20,6) NOT NULL CHECK (amount > 0),
    paid_at date NOT NULL,
    note text NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS recurring_rules (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('income','expense')),
    account_id uuid NOT NULL REFERENCES accounts(id),
    category_id uuid REFERENCES categories(id),
    amount numeric(20,6) NOT NULL CHECK (amount > 0),
    currency char(3) NOT NULL,
    frequency text NOT NULL CHECK (frequency IN ('daily','weekly','monthly','quarterly','yearly')),
    next_due date NOT NULL,
    note text NOT NULL DEFAULT '',
    enabled boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE transactions DROP CONSTRAINT IF EXISTS transactions_recurring_rule_id_fkey;
ALTER TABLE transactions ADD CONSTRAINT transactions_recurring_rule_id_fkey
    FOREIGN KEY (recurring_rule_id) REFERENCES recurring_rules(id) ON DELETE SET NULL;
