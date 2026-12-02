-- Base KEDGE, version 2.12 : les messages Teams (récapitulatif du lundi, nouvelles demandes, veille d'une échéance).
-- SQL Editor, New query, coller tout, Run.
-- Sans ce fichier, l'appli 2.12 marche quand même : la partie « Messages Teams » des réglages reste cachée.
-- Le coller deux fois ne pose aucun problème.
-- Le résultat affiché en bas doit dire : messages Teams prêts = true.
begin;
-- 2.12.0 : les messages Teams.
-- Personne n'avait activé les notifications du navigateur (relevé du 2 décembre) : les rappels n'arrivaient à personne.
-- L'appli envoie donc, à 9 h (heure de Paris) du lundi au vendredi, au plus un message Teams par personne et par jour :
--   - le lundi, le récapitulatif de la semaine : les demandes qui l'attendent et ses actions des deux semaines à venir ;
--   - du mardi au vendredi, seulement s'il y a quelque chose : les nouvelles demandes datées qui lui sont adressées
--     et les demandes à rendre le lendemain (le vendredi : à rendre lundi). Choix de Julien, 2 décembre.
-- Les rappels J-30/J-15/J-7 et les « pour info » ne partent jamais seuls : ils sont couverts par le récapitulatif du lundi.
-- Le message part par un flux de l'appli Workflows de Teams, créé par l'administrateur avec son compte
-- (déclencheur « Quand une requête webhook Teams est reçue », action « Publier un message dans une conversation » avec le Flow bot).
-- L'appli envoie au flux : {"destinataire": adresse mail du compte, "message": texte en HTML simple}.
-- Tant que « equipe » est faux, seul l'administrateur reçoit les messages (semaine de test).
-- Chacun peut couper ses messages dans Mon profil (profiles.teams).

alter table public.profiles add column if not exists teams boolean not null default true;

create table if not exists public.teams_conf (
  id boolean primary key default true check (id),
  adresse text,                                   -- l'adresse du flux Workflows (secrète : qui l'a peut écrire au nom du Flow bot)
  site text not null default '',                  -- l'adresse de l'appli, pour les liens des messages
  app text not null default 'Plan de com',        -- le nom de l'appli dans les messages
  equipe boolean not null default false,          -- faux : seul l'administrateur reçoit (test)
  modifie_at timestamptz not null default now()
);
alter table public.teams_conf enable row level security;
revoke all on public.teams_conf from anon, authenticated;

-- un message par personne et par jour, au plus
create table if not exists public.teams_envois (
  user_id uuid not null references public.profiles (id) on delete cascade,
  jour date not null,
  quoi text not null,
  at timestamptz not null default now(),
  primary key (user_id, jour)
);
alter table public.teams_envois enable row level security;
revoke all on public.teams_envois from anon, authenticated;

create or replace function public.teams_h(t text) returns text
language sql immutable as $$
  select replace(replace(replace(replace(coalesce(t, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;')
$$;

create or replace function public.teams_jour(d date) returns text
language sql immutable as $$
  select (array['dim.', 'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.'])[extract(dow from d)::int + 1] || ' ' || to_char(d, 'DD/MM')
$$;

-- Le texte du message d'une personne. p_quoi : 'lundi' (récapitulatif) ou 'jour' (nouvelles demandes et veille).
-- Rend null quand il n'y a rien à dire : aucun message ne part.
create or replace function public.teams_texte(p_user uuid, p_quoi text, p_today date default null) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  c record;
  p record;
  today date := coalesce(p_today, (now() at time zone 'Europe/Paris')::date);
  -- les nouvelles demandes : depuis 9 h le jour ouvré précédent
  depuis timestamptz := ((case when extract(isodow from today) = 1 then today - 3 else today - 1 end) + time '09:00') at time zone 'Europe/Paris';
  -- la veille : demain, ou lundi quand on est vendredi
  rendre date := case when extract(isodow from today) = 5 then today + 3 else today + 1 end;
  lien text;
  l_dem text;
  l_act text;
  l_new text;
  l_veille text;
  n_act integer;
  out text;
begin
  select * into c from public.teams_conf;
  select * into p from public.profiles where id = p_user;
  if p.id is null then return null; end if;
  lien := coalesce(c.site, '');
  c.app := coalesce(nullif(c.app, ''), 'Plan de com');

  if p_quoi = 'lundi' then
    -- les demandes datées encore ouvertes qui l'attendent
    select string_agg(format('• <a href="%s#item=%s">%s</a> : %s (%s, de %s)',
             lien, q.item, teams_h(i.t), teams_h(left(coalesce(nullif(btrim(q.quoi), ''), q.type), 140)),
             case when q.pour < today then '<b>en retard, pour le ' || to_char(q.pour, 'DD/MM') || '</b>' else 'pour le ' || teams_jour(q.pour) end,
             teams_h(nom_de(q.asker))), '<br>' order by q.pour, i.t)
      into l_dem
      from public.reqs q join public.items i on i.id = q.item
      where q.st = 'ouverte' and q.dest <> 'moi' and q.pour is not null and i.st <> 'retire'
        and q.asker is distinct from p_user and p_user in (select public.req_dests(q.dest));
    -- ses actions des 14 prochains jours (mêmes personnes que les rappels J-30/J-15/J-7)
    select count(*), string_agg(ligne, '<br>' order by d, t) filter (where rn <= 8)
      into n_act, l_act
      from (select i.date as d, i.t, row_number() over (order by i.date, i.t) as rn,
                   format('• %s : <a href="%s#item=%s">%s</a>', teams_jour(i.date), lien, i.id, teams_h(i.t)) as ligne
              from public.items i
              where i.kind = 'action' and i.st not in ('retire', 'diffuse')
                and (i.flou = '' or i.flou ~ '^\d')
                and i.date between today and today + 13
                and ((i.partner is null and i.svc = p.svc) or (i.partner is not null and p.media)
                     or (i.partner is null and i.svc = 'chef' and p.chef))) x;
    if l_dem is null and l_act is null then return null; end if;
    out := format('<p>Bonjour %s,</p><p>Voici ce qui t''attend cette semaine dans %s.</p>', teams_h(p.nom), teams_h(c.app));
    if l_dem is not null then out := out || '<p><b>Demandes à traiter</b><br>' || l_dem || '</p>'; end if;
    if l_act is not null then
      out := out || '<p><b>Tes actions des deux prochaines semaines</b><br>' || l_act
                 || case when n_act > 8 then format('<br>et %s autres', n_act - 8) else '' end || '</p>';
    end if;
    return out || format('<p><a href="%s">Ouvrir %s</a></p><p><small>Pour ne plus recevoir ces messages : Réglages, puis Mon profil.</small></p>', lien, teams_h(c.app));
  end if;

  -- du mardi au vendredi
  select string_agg(format('• <a href="%s#item=%s">%s</a> : %s (pour le %s, de %s)',
           lien, q.item, teams_h(i.t), teams_h(left(coalesce(nullif(btrim(q.quoi), ''), q.type), 140)),
           teams_jour(q.pour), teams_h(nom_de(q.asker))), '<br>' order by q.at)
    into l_new
    from public.reqs q join public.items i on i.id = q.item
    where q.st = 'ouverte' and q.dest <> 'moi' and q.pour is not null and i.st <> 'retire'
      and q.at >= depuis and q.at < (today + time '09:00') at time zone 'Europe/Paris' and q.pour > rendre
      and q.asker is distinct from p_user and p_user in (select public.req_dests(q.dest));
  select string_agg(format('• <a href="%s#item=%s">%s</a> : %s (de %s)',
           lien, q.item, teams_h(i.t), teams_h(left(coalesce(nullif(btrim(q.quoi), ''), q.type), 140)),
           teams_h(nom_de(q.asker))), '<br>' order by q.pour, i.t)
    into l_veille
    from public.reqs q join public.items i on i.id = q.item
    where q.st = 'ouverte' and q.dest <> 'moi' and q.pour is not null and i.st <> 'retire'
      and q.pour > today and q.pour <= rendre
      and q.asker is distinct from p_user and p_user in (select public.req_dests(q.dest));
  if l_new is null and l_veille is null then return null; end if;
  out := format('<p>Bonjour %s,</p>', teams_h(p.nom));
  if l_new is not null then out := out || '<p><b>Nouvelles demandes pour toi</b><br>' || l_new || '</p>'; end if;
  if l_veille is not null then
    out := out || '<p><b>' || case when rendre - today = 1 then 'À rendre demain' else 'À rendre lundi' end || '</b><br>' || l_veille || '</p>';
  end if;
  return out || format('<p><a href="%s">Ouvrir %s</a></p>', lien, teams_h(c.app));
end $$;
revoke execute on function public.teams_texte(uuid, text, date) from public, anon, authenticated;

create or replace function public.teams_poster(p_mail text, p_message text) returns void
language plpgsql security definer set search_path = public as $$
declare a text;
begin
  select adresse into a from public.teams_conf;
  if a is null or p_mail is null then return; end if;
  perform net.http_post(url := a, body := jsonb_build_object('destinataire', p_mail, 'message', p_message),
                        headers := jsonb_build_object('Content-Type', 'application/json'), timeout_milliseconds := 20000);
end $$;
revoke execute on function public.teams_poster(text, text) from public, anon, authenticated;

-- La tournée : appelée chaque heure du lundi au vendredi, elle n'agit qu'à 9 h, heure de Paris.
create or replace function public.teams_tournee(p_force boolean default false) returns integer
language plpgsql security definer set search_path = public as $$
declare
  c record;
  r record;
  t text;
  maintenant timestamp := now() at time zone 'Europe/Paris';
  today date := maintenant::date;
  quoi text := case when extract(isodow from maintenant) = 1 then 'lundi' else 'jour' end;
  n integer := 0;
begin
  select * into c from public.teams_conf;
  if c.adresse is null then return 0; end if;
  if not p_force and (extract(hour from maintenant) <> 9 or extract(isodow from maintenant) > 5) then return 0; end if;
  for r in
    select p.id, u.email from public.profiles p join auth.users u on u.id = p.id
    where not p.visiteur and p.teams and coalesce(u.email, '') <> ''
      and (c.equipe or p.admin)
      and not exists (select 1 from public.teams_envois e where e.user_id = p.id and e.jour = today)
  loop
    t := public.teams_texte(r.id, quoi, today);
    if t is null then continue; end if;
    insert into public.teams_envois (user_id, jour, quoi) values (r.id, today, quoi) on conflict do nothing;
    if found then perform public.teams_poster(r.email, t); n := n + 1; end if;
  end loop;
  delete from public.teams_envois where jour < today - 60;
  return n;
end $$;
revoke execute on function public.teams_tournee(boolean) from public, anon, authenticated;

-- Ce que l'appli sait des messages Teams : tout le monde voit s'ils sont en service ; l'administrateur voit le reste.
create or replace function public.teams_etat() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('actif', coalesce(c.adresse is not null, false), 'equipe', coalesce(c.equipe, false))
    || case when public.is_admin() then jsonb_build_object('adresse', c.adresse is not null, 'modifie_at', c.modifie_at,
         'envois', (select count(*) from public.teams_envois where jour > current_date - 7)) else '{}'::jsonb end
  from (select 1) x left join public.teams_conf c on true
$$;
revoke execute on function public.teams_etat() from public, anon;
grant execute on function public.teams_etat() to authenticated;

-- L'administrateur règle les messages : adresse du flux (null = la garder, '' = l'effacer), ouverture à l'équipe.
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
    modifie_at = now();
  return public.teams_etat();
end $$;
revoke execute on function public.teams_regler(text, boolean, text, text) from public, anon;
grant execute on function public.teams_regler(text, boolean, text, text) to authenticated;

-- Essai : l'administrateur reçoit tout de suite le récapitulatif du lundi (ou un message court s'il n'a rien à faire).
create or replace function public.teams_essai() returns boolean
language plpgsql security definer set search_path = public as $$
declare m text; t text; c record;
begin
  if not public.is_admin() then raise exception 'seul l''administrateur envoie un essai' using errcode = '42501'; end if;
  select * into c from public.teams_conf;
  if c.adresse is null then raise exception 'colle d''abord l''adresse du flux' using errcode = '22023'; end if;
  select email into m from auth.users where id = auth.uid();
  t := public.teams_texte(auth.uid(), 'lundi');
  perform public.teams_poster(m, coalesce(t, format('<p>Bonjour,</p><p>Le lien entre %s et Teams fonctionne. Tu n''as rien à faire cette semaine, donc le récapitulatif du lundi serait vide.</p>', teams_h(c.app))));
  return true;
end $$;
revoke execute on function public.teams_essai() from public, anon;
grant execute on function public.teams_essai() to authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('teams-tournee') where exists (select 1 from cron.job where jobname = 'teams-tournee');
    perform cron.schedule('teams-tournee', '2 * * * 1-5', 'select public.teams_tournee()');
  end if;
end $$;
insert into kplan_private.migrations (name) values ('0041_messages_teams.sql') on conflict do nothing;
commit;

select exists (select 1 from pg_proc where proname = 'teams_tournee') as "messages Teams prêts";
