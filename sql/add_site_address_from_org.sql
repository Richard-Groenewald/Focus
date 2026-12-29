-- v7.10.111 — a site that is the same place as its organisation follows the organisation's address.
--
-- Richard (2026-12-29): "for welgedacht, and other contracts, there is significant differences between the
-- site and the organisation details, even though it is the same place. how could i effectively guard
-- against this?"  The guard: store the address once. sites.address_from_org = true means the site's
-- physical address IS the organisation's — the database copies it on every write of the site and
-- re-copies it to every following site whenever the organisation's address changes. The site keeps
-- its own copy of the columns, so every reader (Contract tab, Word proposals, exports) works unchanged.
--
-- Additive and re-runnable; no DROP / DELETE / TRUNCATE. Run on DEV and PROD.

begin;

alter table sites add column if not exists address_from_org boolean not null default false;
comment on column sites.address_from_org is 'true = the physical address is the organisation''s and follows it (trigger-kept copy)';

-- 1) A following site takes the organisation's address on insert and on every update.
create or replace function trg_site_address_from_org() returns trigger
language plpgsql as $$
declare o record;
begin
  if new.address_from_org and new.organisation_id is not null then
    select physical_line1, physical_line2, physical_line3, physical_line4, physical_code, province, country
      into o from organisations where id = new.organisation_id;
    if found then
      new.physical_line1 := o.physical_line1;
      new.physical_line2 := o.physical_line2;
      new.physical_line3 := o.physical_line3;
      new.physical_line4 := o.physical_line4;
      new.physical_code  := o.physical_code;
      new.province       := o.province;
      new.country        := o.country;
    end if;
  end if;
  return new;
end $$;

do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'sites_address_from_org' and tgrelid = 'public.sites'::regclass) then
    create trigger sites_address_from_org
      before insert or update on sites
      for each row execute function trg_site_address_from_org();
  end if;
end $$;

-- 2) An organisation's address change moves every site that follows it.
create or replace function trg_org_address_to_sites() returns trigger
language plpgsql as $$
begin
  update sites set
    physical_line1 = new.physical_line1,
    physical_line2 = new.physical_line2,
    physical_line3 = new.physical_line3,
    physical_line4 = new.physical_line4,
    physical_code  = new.physical_code,
    province       = new.province,
    country        = new.country,
    updated_at     = now()
  where organisation_id = new.id and address_from_org
    and (physical_line1 is distinct from new.physical_line1 or physical_line2 is distinct from new.physical_line2
      or physical_line3 is distinct from new.physical_line3 or physical_line4 is distinct from new.physical_line4
      or physical_code is distinct from new.physical_code or province is distinct from new.province
      or country is distinct from new.country);
  return new;
end $$;

do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'organisations_address_to_sites' and tgrelid = 'public.organisations'::regclass) then
    create trigger organisations_address_to_sites
      after update of physical_line1, physical_line2, physical_line3, physical_line4, physical_code, province, country on organisations
      for each row
      when (old.physical_line1 is distinct from new.physical_line1 or old.physical_line2 is distinct from new.physical_line2
         or old.physical_line3 is distinct from new.physical_line3 or old.physical_line4 is distinct from new.physical_line4
         or old.physical_code is distinct from new.physical_code or old.province is distinct from new.province
         or old.country is distinct from new.country)
      execute function trg_org_address_to_sites();
  end if;
end $$;

notify pgrst, 'reload schema';

commit;
