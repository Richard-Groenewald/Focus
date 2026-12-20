-- v7.10.98 — Support item categories and the moves between the three types (Richard 2026-12-20:
-- "in the prod database, create categories, and move all out of service support items that dont belong").
-- Additive and re-runnable: inserts keyed on code / name, updates by code. Nothing is deleted.
-- Run on DEV and PROD (the two hold the same 62 items). After the code or before it — both work.
BEGIN;
SELECT set_config('focus.system', 'support-items-categories-2026-12-20', true);

-- 1. Categories (quote_support_subcategories). Contract: six; Service: five.
INSERT INTO quote_support_subcategories (category, group_name, name, code, display_order, active)
SELECT v.category, v.group_name, v.name, v.code, v.display_order, true
FROM (VALUES
  ('contract', 'Communications',             'Communications',             'ct_communications',        10),
  ('contract', 'Office and Administration',  'Office and Administration',  'ct_office_admin',          20),
  ('contract', 'Site Facilities',            'Site Facilities',            'ct_site_facilities',       30),
  ('contract', 'Health and Safety',          'Health and Safety',          'ct_health_safety',         40),
  ('contract', 'Armoury',                    'Armoury',                    'ct_armoury',               50),
  ('contract', 'Surveillance and Detection', 'Surveillance and Detection', 'ct_surveillance_detection',60),
  ('service',  'Instacom',                   'Instacom',                   'sv_instacom',              10),
  ('service',  'Patrol and Incident Monitoring', 'Patrol and Incident Monitoring', 'sv_patrol_incident_monitoring', 20),
  ('service',  'Communications Services',    'Communications Services',    'sv_communications_services', 30),
  ('service',  'K9 Services',                'K9 Services',                'sv_k9',                    40),
  ('service',  'Screening and Vetting',      'Screening and Vetting',      'sv_screening_vetting',     50)
) AS v(category, group_name, name, code, display_order)
WHERE NOT EXISTS (SELECT 1 FROM quote_support_subcategories s WHERE s.code = v.code);

-- 2. File every contract / service item, moving the misfiled ones between the types.
WITH m(code, category, sub) AS (VALUES
  -- Contract · Communications
  ('base_station_radio_repeater',  'contract', 'ct_communications'),
  ('cell_phone_r100_airtime',      'contract', 'ct_communications'),
  ('vehicle_based_radio_repeater', 'contract', 'ct_communications'),   -- retired below (vehicle-fitted)
  ('vehicle_based_radio_simplex',  'contract', 'ct_communications'),   -- retired below (vehicle-fitted)
  ('site_manager_cellphone',       'contract', 'ct_communications'),   -- OUT of Service: a handset with airtime
  ('site_supervisor_cellphone',    'contract', 'ct_communications'),   -- OUT of Service: a handset with airtime
  -- Contract · Office and Administration
  ('basic_office_equipment',       'contract', 'ct_office_admin'),
  ('basic_stationary_ob_books_etc','contract', 'ct_office_admin'),
  ('laptop_computer_and_office',   'contract', 'ct_office_admin'),
  ('laser_printer_scanner_duty_cycle_1000_pages_per_month', 'contract', 'ct_office_admin'),
  ('print_cartridges_and_paper',   'contract', 'ct_office_admin'),
  -- Contract · Site Facilities
  ('guard_hut',                    'contract', 'ct_site_facilities'),
  ('basic_monthly_cleaning_materials', 'contract', 'ct_site_facilities'),
  -- Contract · Health and Safety
  ('fire_extinguishers_4_5_kg',    'contract', 'ct_health_safety'),
  ('fire_extinguishers_1_kg_vehicle', 'contract', 'ct_health_safety'),  -- retired below (vehicle-fitted)
  ('medical_kit',                  'contract', 'ct_health_safety'),
  ('breathalyzer',                 'contract', 'ct_health_safety'),
  -- Contract · Armoury
  ('site_gun_safe',                'contract', 'ct_armoury'),
  ('bullet_trap',                  'contract', 'ct_armoury'),
  -- Contract · Surveillance and Detection
  ('remote_camera',                'contract', 'ct_surveillance_detection'),
  ('vehicle_licence_scanners',     'contract', 'ct_surveillance_detection'),   -- OUT of Service: a device
  -- Service · Instacom
  ('instacom_access',              'service', 'sv_instacom'),
  ('instacom_clocking',            'service', 'sv_instacom'),
  ('instacom_guard_patrol_lite',   'service', 'sv_instacom'),
  ('instacom_guard_patrol_pro',    'service', 'sv_instacom'),
  ('instacom_mcc_locate',          'service', 'sv_instacom'),
  ('instacom_mcc_push_to_talk',    'service', 'sv_instacom'),
  ('instacom_mcd_2000_1_channel',  'service', 'sv_instacom'),
  ('instacom_mdm_premium_and_support', 'service', 'sv_instacom'),
  ('instacom_online_mem_monthly_sub', 'service', 'sv_instacom'),
  ('instacom_pc_control',          'service', 'sv_instacom'),
  ('instacom_rg360_device_and_cradle', 'service', 'sv_instacom'),
  -- Service · Patrol and Incident Monitoring
  ('utrackit_patrol_monitoring_per_patrol', 'service', 'sv_patrol_incident_monitoring'),
  ('online_intelligence_licence_incident_management', 'service', 'sv_patrol_incident_monitoring'),
  ('incident_management_chase',    'service', 'sv_patrol_incident_monitoring'),
  -- Service · Communications Services
  ('halo_radio',                   'service', 'sv_communications_services'),
  -- Service · K9 Services
  ('dog_s_brought_to_site',        'service', 'sv_k9'),
  ('dog_s_stays_on_site',          'service', 'sv_k9'),
  -- Service · Screening and Vetting
  ('polygraphs',                   'service', 'sv_screening_vetting'),
  -- Contract → Workforce (carried on duty; the empty Communications category was waiting for the radios)
  ('handheld_radio_local_simplex',    'workforce', 'wf_communications'),
  ('handheld_radio_regional_repeater','workforce', 'wf_communications'),
  ('handheld_thermal',                'workforce', 'wf_detection')
)
UPDATE quote_accessories a
   SET category = m.category,
       subcategory_id = (SELECT s.id FROM quote_support_subcategories s WHERE s.code = m.sub)
  FROM m
 WHERE a.code = m.code
   AND (a.category IS DISTINCT FROM m.category
        OR a.subcategory_id IS DISTINCT FROM (SELECT s.id FROM quote_support_subcategories s WHERE s.code = m.sub));

-- 3. The three items now in Workforce get a cost row on the per-duty-position basis with the same
--    figures (costs are never edited; the per-contract row stays on record). Once only.
INSERT INTO quote_accessory_costs (accessory_id, effective_date, cost_basis, acquisition_cost, life_months, monthly_cost, loss_pct_per_year, recovery, note)
SELECT c.accessory_id, CURRENT_DATE, 'per_duty_position', c.acquisition_cost, c.life_months, c.monthly_cost, c.loss_pct_per_year, c.recovery,
       'Moved to Workforce Support Items on ' || CURRENT_DATE || ': same figures, now per duty position'
  FROM quote_accessory_costs c
  JOIN quote_accessories a ON a.id = c.accessory_id
 WHERE a.code IN ('handheld_radio_local_simplex', 'handheld_radio_regional_repeater', 'handheld_thermal')
   AND c.effective_date = (SELECT max(c2.effective_date) FROM quote_accessory_costs c2 WHERE c2.accessory_id = c.accessory_id)
   AND NOT EXISTS (SELECT 1 FROM quote_accessory_costs c3 WHERE c3.accessory_id = c.accessory_id AND c3.cost_basis = 'per_duty_position');

-- 4. Vehicle-fitted items leave the support items (Richard's rule: everything on a vehicle lives under
--    Site Mobility). Retired, not deleted; no quote ticks any of them. Their costs become vehicle extras
--    (a dated row per extra; "Two-way radio (vehicle)" already exists with no cost yet).
UPDATE quote_accessories
   SET retired_date = CURRENT_DATE, active = false
 WHERE code IN ('vehicle_based_radio_simplex', 'vehicle_based_radio_repeater', 'fire_extinguishers_1_kg_vehicle')
   AND retired_date IS NULL;

INSERT INTO quote_vehicle_extras (name, effective_date, acquisition_cost, life_months, monthly_cost, display_order)
SELECT v.name, CURRENT_DATE, v.acq, v.life, v.monthly, v.ord
FROM (VALUES
  ('Two-way radio (vehicle)',           3800.00, 60,   0.00, 3),
  ('Two-way radio, repeater (vehicle)', 4300.00, 60, 130.47, 5),
  ('Fire extinguisher 1 kg (vehicle)',   450.00, 60,  13.00, 6)
) AS v(name, acq, life, monthly, ord)
WHERE NOT EXISTS (SELECT 1 FROM quote_vehicle_extras e WHERE e.name = v.name AND e.effective_date = CURRENT_DATE)
  AND NOT EXISTS (SELECT 1 FROM quote_vehicle_extras e WHERE e.name = v.name AND e.acquisition_cost = v.acq AND e.monthly_cost = v.monthly);

NOTIFY pgrst, 'reload schema';
COMMIT;

-- Check
SELECT a.category, s.group_name, a.name, a.active, a.retired_date
  FROM quote_accessories a LEFT JOIN quote_support_subcategories s ON s.id = a.subcategory_id
 WHERE a.category IN ('contract', 'service') OR s.code IN ('wf_communications', 'wf_detection')
 ORDER BY a.category, s.display_order, a.name;
