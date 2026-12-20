-- Letter Proposal Template: section rules (Richard, 2026-12-21).
-- Re-runnable; keyed on the template's uploaded file name and the section keys
-- Focus made from its Heading 1s. Nothing is dropped or deleted.
--   written            : Our understanding of your requirement, Terms and conditions
--   only_when per_shift: Shift rates
--   only_when vehicles : Site mobility
--   only_when setup    : Setup and equipment
--   off by default     : Posts in detail, Shift rates row by row, Pricing line by line, Field reference
WITH t AS (
  SELECT id FROM proposal_templates WHERE docx_name = 'Letter Proposal Template (Focus).docx'
)
UPDATE proposal_template_sections s SET
  written = CASE WHEN s.section_key IN ('w_our_understanding_of_your_requirement','w_terms_and_conditions') THEN true ELSE s.written END,
  only_when = CASE s.section_key
    WHEN 'w_shift_rates' THEN 'per_shift'
    WHEN 'w_site_mobility' THEN 'vehicles'
    WHEN 'w_setup_and_equipment' THEN 'setup'
    ELSE s.only_when END,
  included_default = CASE WHEN s.section_key IN ('w_posts_in_detail','w_shift_rates_row_by_row','w_pricing_line_by_line','w_field_reference') THEN false ELSE s.included_default END
FROM t
WHERE s.template_id = t.id AND s.kind = 'word';
