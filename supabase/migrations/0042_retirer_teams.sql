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
