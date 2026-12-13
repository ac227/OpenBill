CREATE INDEX IF NOT EXISTS transactions_destination_account_idx ON transactions(destination_account_id);
CREATE INDEX IF NOT EXISTS transactions_category_idx ON transactions(category_id);
CREATE INDEX IF NOT EXISTS transactions_status_occurred_idx ON transactions(status, occurred_at DESC);
CREATE INDEX IF NOT EXISTS exchange_rates_lookup_idx ON exchange_rates(from_currency, to_currency, effective_at DESC);
CREATE INDEX IF NOT EXISTS debt_payments_debt_idx ON debt_payments(debt_id);
CREATE INDEX IF NOT EXISTS budgets_month_idx ON budgets(month);
