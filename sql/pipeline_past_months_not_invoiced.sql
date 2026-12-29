-- v7.10.112 (Richard 2026-12-29): the Revenue Pipeline's valuation rule changed in two ways, and
-- take_forecast_snapshot mirrors the page's rule by design (sql/add_forecast_snapshots.sql), so its
-- body changes with it. Nothing else here: no table, no column, no row. Re-runnable; run on DEV and
-- PROD with the release.
--
--   1. THE PAST IS KNOWN. "When a month is in the past, and no actual has been recorded, the value
--      must obviously be zero." A month that has ended (South African time) with no actual recorded
--      counts 0 in the expected figure; its projection stays on the line so the page can say what
--      was expected and not invoiced. Before, a past month without an actual kept its projection.
--   2. ONE STREAM PER DEAL (index.html revStreamPick). The deal's figures come from its fulfilment
--      stream when that stream carries any month figure (the imported contracts), else from its
--      opportunity stream — the same stream the deal page shows and saves. Before, the months of
--      every stream were merged first-non-null, which could mix two streams on one deal. A month's
--      figure is opportunity_revenue, else secured_revenue (the imports wrote both, equal).
--
-- Attributed to Claude Code acting for Richard.
BEGIN;

SELECT set_config('request.headers', json_build_object(
  'x-actor-id', (SELECT id::text FROM people WHERE first_name = 'Claude' AND last_name = 'Code' ORDER BY id LIMIT 1),
  'x-real-actor-id', '1')::text, true);

CREATE OR REPLACE FUNCTION take_forecast_snapshot(
  p_for_month TEXT    DEFAULT NULL,       -- 'YYYY-MM'; NULL = the month just ended (South African time)
  p_actor_id  BIGINT  DEFAULT NULL,
  p_trigger   TEXT    DEFAULT 'manual',
  p_force     BOOLEAN DEFAULT false
) RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_month TEXT := COALESCE(p_for_month,
                    to_char((date_trunc('month', (now() AT TIME ZONE 'Africa/Johannesburg')) - interval '1 month')::date, 'YYYY-MM'));
  v_this  TEXT := to_char((now() AT TIME ZONE 'Africa/Johannesburg')::date, 'YYYY-MM');   -- the running month; every month before it is past
  v_id    BIGINT;
BEGIN
  IF v_month !~ '^[0-9]{4}-[0-9]{2}$' THEN RAISE EXCEPTION 'for_month must be YYYY-MM, got %', v_month; END IF;
  IF p_trigger NOT IN ('cron', 'auto', 'manual') THEN RAISE EXCEPTION 'trigger must be cron, auto or manual'; END IF;

  SELECT id INTO v_id FROM forecast_snapshots WHERE for_month = v_month;
  IF v_id IS NOT NULL THEN
    IF NOT p_force THEN RETURN v_id; END IF;      -- history is frozen: a month is taken once
    DELETE FROM forecast_snapshots WHERE id = v_id;   -- the lines cascade
  END IF;

  INSERT INTO forecast_snapshots (for_month, taken_by, trigger) VALUES (v_month, p_actor_id, p_trigger) RETURNING id INTO v_id;

  INSERT INTO forecast_snapshot_lines (snapshot_id, deal_id, deal_name, org_id, owner_id, region_id, branch_id,
      service_major_id, service_sub_id, stage_id, opportunity_type, probability, secured, month,
      projected_revenue, projected_margin, actual_revenue, actual_margin, expected_revenue, expected_margin)
  SELECT v_id, d.id, d.name, d.org_id, d.owner_id, d.region_id, d.branch_id,
         d.service_major_id, d.service_sub_id, d.stage_id, COALESCE(d.opportunity_type, 'new_business'),
         COALESCE(d.probability, 0), k.secured, m.month,
         m.proj_rev, m.proj_mar, m.act_rev, m.act_mar,
         -- v7.10.112: the actual where recorded; 0 for a month already past; else the weighted projection
         CASE WHEN m.act_rev IS NOT NULL THEN m.act_rev WHEN m.month < v_this THEN 0 ELSE ROUND(COALESCE(m.proj_rev, 0) * k.weight / 100.0, 2) END,
         CASE WHEN m.act_mar IS NOT NULL THEN m.act_mar WHEN m.month < v_this THEN 0 ELSE ROUND(COALESCE(m.proj_mar, 0) * k.weight / 100.0, 2) END
  FROM deals d
  LEFT JOIN stages st ON st.id = d.stage_id
  LEFT JOIN stage_categories sc ON sc.id = st.category_id
  CROSS JOIN LATERAL (
    -- The deal's kind, exactly as index.html reads it (dealIsSecuredStage / RPP.isOpenStage):
    -- secured → 100, open → the probability, closed or unknown stage → 0.
    SELECT (lower(COALESCE(st.name, '')) = 'secured' OR COALESCE(sc.name, '') ILIKE 'fulfilment%') AS secured,
           CASE WHEN lower(COALESCE(st.name, '')) = 'secured' OR COALESCE(sc.name, '') ILIKE 'fulfilment%' THEN 100
                WHEN COALESCE(sc.name, '') ILIKE 'opportunity-open%' THEN COALESCE(d.probability, 0)
                ELSE 0 END AS weight
  ) k
  JOIN (
    -- v7.10.112: ONE stream per deal (index.html revStreamPick): the fulfilment stream when it carries
    -- a figure, else the opportunity stream, else the lowest id. Then one row per month of it.
    WITH sf AS (
      SELECT s.id, s.deal_id, s.stream_type,
             EXISTS (SELECT 1 FROM revenue_stream_months r WHERE r.stream_id = s.id
                       AND (r.opportunity_revenue IS NOT NULL OR r.secured_revenue IS NOT NULL
                            OR r.opportunity_margin IS NOT NULL OR r.secured_margin IS NOT NULL OR r.is_actual_revenue)) AS has_fig
      FROM revenue_streams s
    ), picked AS (
      SELECT DISTINCT ON (deal_id) id, deal_id FROM sf
      ORDER BY deal_id, (stream_type = 'fulfilment' AND has_fig) DESC, (stream_type = 'opportunity') DESC, id
    )
    SELECT p.deal_id, r.month,
      (array_agg(COALESCE(r.opportunity_revenue, r.secured_revenue) ORDER BY r.id) FILTER (WHERE COALESCE(r.opportunity_revenue, r.secured_revenue) IS NOT NULL))[1] AS proj_rev,
      (array_agg(COALESCE(r.opportunity_margin,  r.secured_margin)  ORDER BY r.id) FILTER (WHERE COALESCE(r.opportunity_margin,  r.secured_margin)  IS NOT NULL))[1] AS proj_mar,
      (array_agg(r.actual_revenue ORDER BY r.id) FILTER (WHERE r.is_actual_revenue AND r.actual_revenue IS NOT NULL))[1] AS act_rev,
      (array_agg(r.actual_margin  ORDER BY r.id) FILTER (WHERE r.is_actual_margin  AND r.actual_margin  IS NOT NULL))[1] AS act_mar
    FROM revenue_stream_months r
    JOIN picked p ON p.id = r.stream_id
    WHERE r.month ~ '^[0-9]{4}-[0-9]{2}$'
    GROUP BY p.deal_id, r.month
  ) m ON m.deal_id = d.id
  WHERE m.proj_rev IS NOT NULL OR m.proj_mar IS NOT NULL OR m.act_rev IS NOT NULL OR m.act_mar IS NOT NULL;

  UPDATE forecast_snapshots f SET
    deals            = (SELECT count(DISTINCT deal_id)            FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    lines            = (SELECT count(*)                           FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    horizon_from     = (SELECT min(month)                         FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    horizon_to       = (SELECT max(month)                         FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    expected_revenue = (SELECT COALESCE(sum(expected_revenue), 0) FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    expected_margin  = (SELECT COALESCE(sum(expected_margin), 0)  FROM forecast_snapshot_lines WHERE snapshot_id = v_id),
    -- secured = months still to come on secured deals (a past month with nothing invoiced is 0, not secured)
    secured_revenue  = (SELECT COALESCE(sum(projected_revenue), 0) FROM forecast_snapshot_lines WHERE snapshot_id = v_id AND secured AND actual_revenue IS NULL AND month >= v_this),
    actual_revenue   = (SELECT COALESCE(sum(actual_revenue), 0)   FROM forecast_snapshot_lines WHERE snapshot_id = v_id)
  WHERE f.id = v_id;

  RETURN v_id;
END $$;
GRANT EXECUTE ON FUNCTION take_forecast_snapshot(TEXT, BIGINT, TEXT, BOOLEAN) TO service_role;

COMMIT;
