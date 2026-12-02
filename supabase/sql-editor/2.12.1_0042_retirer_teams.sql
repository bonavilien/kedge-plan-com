-- Base KEDGE, 2.12.1 : retire les messages Teams (arrête l'envoi de 9 h et efface ce que le script 2.12_0041 avait ajouté).
-- SQL Editor, New query, coller tout, Run. Le coller deux fois ne pose aucun problème.
-- Le résultat affiché en bas doit dire : messages Teams retirés = true.
begin;
-- 2.12.1 : les messages Teams sont retirés (choix de Julien, 2 décembre) : chez KEDGE, le flux Power Automate
-- refuse les appels qui ne viennent pas d'un compte connecté. On arrête l'envoi et on efface tout ce que 0041 avait ajouté.
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('teams-tournee') where exists (select 1 from cron.job where jobname = 'teams-tournee');
  end if;
end $$;
drop function if exists public.teams_essai();
drop function if exists public.teams_regler(text, boolean, text, text);
drop function if exists public.teams_etat();
drop function if exists public.teams_tournee(boolean);
drop function if exists public.teams_poster(text, text);
drop function if exists public.teams_texte(uuid, text, date);
drop function if exists public.teams_jour(date);
drop function if exists public.teams_h(text);
drop table if exists public.teams_envois;
drop table if exists public.teams_conf;
alter table public.profiles drop column if exists teams;
insert into kplan_private.migrations (name) values ('0042_retirer_teams.sql') on conflict do nothing;
commit;

select not exists (select 1 from pg_proc where proname like 'teams\_%') as "messages Teams retirés";
