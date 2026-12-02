-- Base KEDGE, 2.12.1 : corrige « UPDATE requires a WHERE clause » quand on enregistre l'adresse du flux Teams.
-- SQL Editor, New query, coller tout, Run. Le coller deux fois ne pose aucun problème.
-- Le résultat affiché en bas doit dire : correctif Teams = true.
begin;
-- 2.12.1 : enregistrer l'adresse du flux Teams échouait (« UPDATE requires a WHERE clause »).
-- Supabase refuse une modification sans condition, même sur une table d'une seule ligne : on ajoute « where id ».
create or replace function public.teams_regler(p_adresse text, p_equipe boolean, p_site text, p_app text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'seul l''administrateur règle les messages Teams' using errcode = '42501'; end if;
  if p_adresse is not null and btrim(p_adresse) <> '' and btrim(p_adresse) !~ '^https://[^ ]+$' then
    raise exception 'l''adresse du flux doit commencer par https://' using errcode = '22023';
  end if;
  insert into public.teams_conf (id) values (true) on conflict do nothing;
  update public.teams_conf set
    adresse = case when p_adresse is null then adresse else nullif(btrim(p_adresse), '') end,
    equipe = coalesce(p_equipe, equipe),
    site = coalesce(nullif(btrim(p_site), ''), site),
    app = coalesce(nullif(btrim(p_app), ''), app),
    modifie_at = now()
  where id;
  return public.teams_etat();
end $$;
revoke execute on function public.teams_regler(text, boolean, text, text) from public, anon;
grant execute on function public.teams_regler(text, boolean, text, text) to authenticated;
insert into kplan_private.migrations (name) values ('0042_teams_correctif.sql') on conflict do nothing;
commit;

select exists (select 1 from kplan_private.migrations where name = '0042_teams_correctif.sql') as "correctif Teams";
