-- Contrôle des policies du mode chauffeur.
-- Objectif : chaque chauffeur ne voit / ne modifie QUE sa propre ligne,
-- et aucune policy ne s'applique au rôle anon.

-- 1) Toutes les policies du schéma public : rôle concerné + prédicat.
select tablename,
       policyname,
       roles,
       cmd,
       qual,
       with_check
from pg_policies
where schemaname = 'public'
order by tablename, cmd, policyname;

-- 2) Contrôle ciblé : la policy INSERT sur chauffeurs doit vérifier
--    with_check = (id = auth.uid()).
select policyname,
       roles,
       with_check
from pg_policies
where schemaname = 'public'
  and tablename = 'chauffeurs'
  and cmd = 'INSERT';

-- 3) Aucune policy d'ÉCRITURE ne doit cibler anon sur les tables chauffeur.
--    La lecture publique de vehicules_live (carte passager) est voulue :
--    on ne contrôle donc que INSERT / UPDATE / DELETE / ALL.
--    Attendu : 0 ligne.
select tablename, policyname, cmd, roles
from pg_policies
where schemaname = 'public'
  and tablename in ('chauffeurs', 'vehicules_live', 'sessions_service',
                    'activites_chauffeur', 'trajets_historique', 'evaluations')
  and 'anon' = any (roles)
  and cmd in ('INSERT', 'UPDATE', 'DELETE', 'ALL')
order by tablename, cmd, policyname;
