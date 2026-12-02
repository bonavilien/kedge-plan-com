-- Vérifie la migration 0041 (2.12, les messages Teams) sur une base installée. Tout est annulé à la fin.
-- Usage : sh test/db/teams.sh
\set ON_ERROR_STOP on
set client_min_messages = warning;
begin;
create function pg_temp.check(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'ÉCHEC : %', label; end if; raise notice 'OK %', label; end $$;
create function pg_temp.refus(q text, label text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then raise notice 'OK refusé : %', label; return; end;
  raise exception 'ATTENDU REFUSÉ : %', label;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
\set JU '''41000000-0000-0000-0000-000000000001'''
\set ST '''41000000-0000-0000-0000-000000000002'''
\set LO '''41000000-0000-0000-0000-000000000003'''
\set A1 '''41000000-0000-0000-0000-0000000000a1'''
\set A2 '''41000000-0000-0000-0000-0000000000a2'''
\set A3 '''41000000-0000-0000-0000-0000000000a3'''
insert into auth.users (id, email) values (:JU, 'julien.41@example.com'), (:ST, 'stephane.41@example.com'), (:LO, 'louise.41@example.com') on conflict do nothing;
update public.profiles set admin = false;
update public.profiles set nom = 'Julien', chef = true, admin = true where id = :JU;
update public.profiles set nom = 'Stéphane', svc = 'rs' where id = :ST;
update public.profiles set nom = 'Louise', svc = 'video', teams = false where id = :LO;
select set_config('request.jwt.claim.sub', :JU, true);
insert into public.items (id, kind, t, date, svc, st) values
  (:A1, 'action', 'Story JPO <b>', '2026-12-10', 'rs', 'planifie'),
  (:A2, 'action', 'Post de janvier', '2027-01-30', 'rs', 'planifie'),
  (:A3, 'action', 'Reel déjà diffusé', '2026-12-09', 'rs', 'diffuse');
insert into public.reqs (item, asker, dest, type, quoi, pour, at) values
  (:A1, :JU, 'rs', 'Visuels', 'Les visuels de la JPO', '2026-12-09', '2026-12-07 10:00+01'),
  (:A1, :JU, 'rs', 'Info', 'Pour info seulement', null, '2026-12-07 10:00+01'),
  (:A2, :JU, 'rs', 'Texte', 'Le texte du post', '2026-12-14', '2026-12-10 15:00+01'),
  (:A1, :JU, 'video', 'Rushs', 'Les rushs', '2026-12-09', '2026-12-07 10:00+01');
-- l'heure de la demande est posée par la base : on la remet à la main pour le test
select set_config('request.jwt.claim.sub', '', true);
update public.reqs set at = '2026-12-07 10:00+01';
update public.reqs set at = '2026-12-10 15:00+01' where quoi = 'Le texte du post';
select pg_temp.check((select count(*) = 1 from kplan_private.migrations where name = '0041_messages_teams.sql'), 'installation.sql note 0041 comme fait');
select pg_temp.check((select teams from public.profiles where id = :ST), 'messages Teams activés d''office');

-- le récapitulatif du lundi
create temp table t as select public.teams_texte(:ST, 'lundi', '2026-12-07') as x;
select pg_temp.check((select x like '%Bonjour Stéphane%' from t), 'lundi : bonjour avec le prénom');
select pg_temp.check((select x like '%Demandes à traiter%Les visuels de la JPO%pour le mer. 09/12, de Julien%' from t), 'lundi : la demande, sa date et qui la fait');
select pg_temp.check((select x like '%Le texte du post%' from t), 'lundi : toutes les demandes ouvertes');
select pg_temp.check((select x not like '%Pour info seulement%' from t), 'lundi : pas les pour info');
select pg_temp.check((select x like '%Story JPO &lt;b&gt;%' and x not like '%<b>%</b>%Story JPO <b>%' from t), 'lundi : les titres sont échappés');
select pg_temp.check((select x like '%jeu. 10/12%' from t), 'lundi : les actions des deux semaines');
select pg_temp.check((select (length(x) - length(replace(x, 'Post de janvier', ''))) / 15 = 1 and x not like '%Reel déjà diffusé%' from t), 'lundi : ni action lointaine (seulement sa demande) ni action diffusée');
select pg_temp.check((select x like '%#item=41000000-0000-0000-0000-0000000000a1%' from t), 'lundi : un lien vers chaque fiche');
select pg_temp.check(public.teams_texte(:JU, 'lundi', '2026-12-07') is null, 'lundi : rien à faire, pas de message (ses propres demandes ne comptent pas)');
update public.reqs set pour = '2026-12-04' where quoi = 'Les visuels de la JPO';
select pg_temp.check(public.teams_texte(:ST, 'lundi', '2026-12-07') like '%en retard, pour le 04/12%', 'lundi : une demande en retard le dit');
update public.reqs set pour = '2026-12-09' where quoi = 'Les visuels de la JPO';

-- du mardi au vendredi
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-08') like '%À rendre demain%Les visuels de la JPO%', 'mardi : la veille de l''échéance');
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-08') not like '%Nouvelles demandes%', 'mardi : une demande à rendre demain n''apparaît qu''une fois');
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-09') is null, 'mercredi : rien de neuf, pas de message');
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-11') like '%À rendre lundi%Le texte du post%', 'vendredi : à rendre lundi');
update public.reqs set pour = '2026-12-18' where quoi = 'Le texte du post';
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-11') like '%Nouvelles demandes pour toi%Le texte du post%pour le ven. 18/12%', 'vendredi : la nouvelle demande d''hier');
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-14') is null, 'lundi suivant en mode jour : déjà vue vendredi');
update public.reqs set st = 'recue' where quoi = 'Les visuels de la JPO';
select pg_temp.check(public.teams_texte(:ST, 'jour', '2026-12-08') is null, 'une demande reçue ne relance plus');

-- réglages : l'administrateur seul
select pg_temp.check(public.teams_tournee(true) = 0, 'sans adresse de flux, rien ne part');
set local role authenticated;
select set_config('request.jwt.claim.sub', :ST, true);
select pg_temp.check((select public.teams_etat() ? 'actif' and not (public.teams_etat() ? 'adresse')), 'un service voit seulement si c''est en service');
select pg_temp.refus($$select public.teams_regler('https://exemple.test/flux', true, '', '')$$, 'un service ne règle pas les messages');
select pg_temp.refus($$select public.teams_essai()$$, 'un service n''envoie pas d''essai');
select pg_temp.refus($$select * from public.teams_conf$$, 'l''adresse du flux reste cachée');
update public.profiles set teams = false where id = auth.uid();
select pg_temp.check((select not teams from public.profiles where id = auth.uid()), 'chacun coupe ses messages');
update public.profiles set teams = true where id = auth.uid();
select set_config('request.jwt.claim.sub', :JU, true);
select pg_temp.refus($$select public.teams_regler('http://pas-sur', null, '', '')$$, 'une adresse sans https est refusée');
select pg_temp.refus($$select public.teams_essai()$$, 'pas d''essai sans adresse');
select pg_temp.check((public.teams_regler('https://exemple.test/flux', null, 'https://appli.test/', 'Road to 7th'))->>'actif' = 'true', 'l''administrateur pose l''adresse');
select pg_temp.check((public.teams_regler(null, null, '', ''))->>'adresse' = 'true', 'null garde l''adresse');
select pg_temp.check(public.teams_essai(), 'essai envoyé');
reset role;
select pg_temp.check((select body->>'destinataire' = 'julien.41@example.com' and body->>'message' like '%Road to 7th%' from net.calls order by id desc limit 1), 'l''essai part vers l''administrateur');

-- la tournée
insert into public.reqs (item, asker, dest, type, quoi, pour) values (:A2, :JU, 'rs', 'Photo', 'Une photo neuve', current_date + 10);
insert into public.reqs (item, asker, dest, type, quoi, pour) values (:A2, :JU, 'video', 'Vidéo', 'Une vidéo neuve', current_date + 10);
select set_config('request.jwt.claim.sub', '', true);
update public.reqs set at = now() - interval '1 day' where quoi in ('Une photo neuve', 'Une vidéo neuve');
delete from net.calls;
select pg_temp.check(public.teams_tournee(true) = 0, 'semaine de test : seul l''administrateur reçoit, et il n''a rien');
update public.teams_conf set equipe = true;
select pg_temp.check(public.teams_tournee(true) = 1, 'ouvert à l''équipe : Stéphane reçoit, Louise a coupé');
select pg_temp.check((select count(*) = 1 and min(body->>'destinataire') = 'stephane.41@example.com' from net.calls), 'le message part vers l''adresse de Stéphane');
select pg_temp.check((select min(url) = 'https://exemple.test/flux' from net.calls), 'vers le flux');
select pg_temp.check(public.teams_tournee(true) = 0, 'au plus un message par jour');
select pg_temp.check(public.teams_tournee(false) = 0 or extract(hour from now() at time zone 'Europe/Paris') = 9, 'hors 9 h, la tournée ne fait rien');
select pg_temp.check(public.teams_h('a & <b>') = 'a &amp; &lt;b&gt;', 'échappement');
rollback;
\echo messages Teams : bon
