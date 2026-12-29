-- v7.10.111 one-time clean-up — turn "Same address as organisation" on where it is plainly true.
-- Needs sql/add_site_address_from_org.sql first. Reviewed by Richard before it runs (the preview
-- query at the bottom lists the rows it touches). Additive: only sets the flag; the trigger then
-- copies the organisation's address onto the site (filling blank sites, correcting near-equal ones).
--
-- Rule (group A of the reviewed list — Richard chose it 2026-12-29): the organisation HAS an address, and the
-- site is an ACTIVE site whose organisation has exactly ONE active site, where the site's address is
-- blank or the same as the organisation's once spaces, punctuation and case are ignored (first 12
-- letters of the street line — "Welgedacht Estates" vs "Welgedacht Estate"), plus the PRIMARY site of
-- a multi-site organisation whose address is the organisation's letter for letter.
-- Left alone: a site whose name says it is another place (Exxaro's Matla Coal Mine), Sunset Links (the organisation
-- address is the word "later"), every non-primary
-- site of a multi-site client, and any site that already has an address different from the organisation's.

begin;

create temp table _sites_follow as
with s as (
  select s.id, s.name, s.organisation_id, s.is_primary,
         regexp_replace(lower(coalesce(s.physical_line1,'') || coalesce(s.physical_line2,'') || coalesce(s.physical_line3,'') || coalesce(s.physical_line4,'')), '[^a-z0-9]', '', 'g') as s_norm,
         regexp_replace(lower(coalesce(o.physical_line1,'') || coalesce(o.physical_line2,'') || coalesce(o.physical_line3,'') || coalesce(o.physical_line4,'')), '[^a-z0-9]', '', 'g') as o_norm,
         count(*) over (partition by s.organisation_id) as n_sites
  from sites s join organisations o on o.id = s.organisation_id
  where s.active and not s.address_from_org
)
select id, name, organisation_id, n_sites,
       case when s_norm = '' then 'blank site address' when s_norm = o_norm then 'same address' else 'near-same address' end as why
from s
where name not ilike '%Matla Coal%'   -- a site that is another place than the organisation's address
  and o_norm <> 'later'                  -- Sunset Links HOA's organisation address reads "later" — nothing to copy
  and o_norm <> ''                       -- GROUP A only (Richard 2026-12-29 "a"): the organisation has an address to copy;
                                         -- the 58 one-site organisations where BOTH are blank are left as they are
  and ((n_sites = 1 and (s_norm = '' or s_norm = o_norm or (length(s_norm) >= 12 and left(s_norm, 12) = left(o_norm, 12))))
    or (n_sites > 1 and is_primary and s_norm <> '' and s_norm = o_norm));

update sites set address_from_org = true where id in (select id from _sites_follow);

-- preview / result
select f.id, f.name, o.name as organisation, f.n_sites, f.why,
       concat_ws(', ', s.physical_line1, s.physical_line2, s.physical_line3, s.physical_line4, s.physical_code, s.province) as address_now
from _sites_follow f join sites s on s.id = f.id join organisations o on o.id = f.organisation_id
order by o.name;

commit;
