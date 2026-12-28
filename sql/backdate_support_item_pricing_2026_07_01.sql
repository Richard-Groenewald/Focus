-- Backdate support item pricing to 1 July 2026 (Richard 2026-12-28: "backdate all support item pricing
-- to reflect a start date of 1 July 2026"). Focus prices a support item as at the quote's contract start
-- date; 27 items loaded in July–September 2026 carried the load day as their in-use date and first cost
-- date, so a quote starting 1 July 2026 (Welgedacht take-on, quote 24) priced them at nothing.
-- Re-runnable: moves only what is still later than the date and never makes two cost rows share a date.
BEGIN;
SELECT set_config('focus.system', 'backdate_support_item_pricing_2026_07_01', true);

-- 1. The earliest cost row dated after 1 July 2026 on each item moves to 1 July 2026,
--    unless the item already has a row on that date.
WITH first_late AS (
  SELECT DISTINCT ON (c.accessory_id) c.id
  FROM quote_accessory_costs c
  WHERE c.effective_date > DATE '2026-07-01'
    AND NOT EXISTS (SELECT 1 FROM quote_accessory_costs x
                    WHERE x.accessory_id = c.accessory_id AND x.effective_date = DATE '2026-07-01')
  ORDER BY c.accessory_id, c.effective_date
)
UPDATE quote_accessory_costs c SET effective_date = DATE '2026-07-01'
FROM first_late f WHERE c.id = f.id;

-- 2. An item that came into use after 1 July 2026 is in use from 1 July 2026.
UPDATE quote_accessories SET in_use_date = DATE '2026-07-01'
WHERE in_use_date > DATE '2026-07-01';

COMMIT;
