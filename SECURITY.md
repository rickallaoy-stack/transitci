# Sécurité applicative

## Clés fournisseur

Les clés Gemini (`GEMINI_API_KEY`) et OpenWeather (`OPENWEATHER_API_KEY`) doivent être configurées dans les secrets des Supabase Edge Functions. Elles ne doivent jamais être intégrées dans Flutter, dans un asset, dans une préférence locale ou dans un dépôt Git. Les anciennes clés intégrées au client doivent être révoquées et remplacées.

Déployer les fonctions `gemini-proxy` et `weather-proxy` après avoir configuré ces secrets dans le tableau de bord Supabase. Les fonctions valident les méthodes, les champs, les tailles et les valeurs reçues, puis appliquent une limite de requêtes indicative par adresse IP et instance.

Les limites en mémoire des Edge Functions sont une protection de base et ne constituent pas un quota global distribué. Configurer aussi des plafonds de dépenses et des alertes chez les fournisseurs. Pour une limitation globale, utiliser un stockage partagé ou une passerelle disposant de quotas distribués.

## Authentification chauffeur et RLS

Les écrans chauffeur exigent une session Supabase. Le fichier `supabase/policies.sql` contient des politiques de départ basées sur l'hypothèse que `chauffeurs.id` et chaque `chauffeur_id` correspondent à `auth.uid()`. Vérifier les colonnes et les droits du projet avant de l'exécuter. Les vues statistiques doivent aussi être vérifiées pour éviter qu'une vue `SECURITY DEFINER` ne contourne le RLS.

Scénarios de vérification après application :

- Un visiteur `anon` lit les lignes, les arrêts et les positions nécessaires à la carte, et ne peut ni écrire sur les tables chauffeur ni lire les profils privés.
- Le chauffeur A peut lire et modifier uniquement ses sessions, activités, trajets et position.
- Le chauffeur B ne peut pas lire, modifier ou supprimer les lignes appartenant à A, même en remplaçant `chauffeur_id` dans une requête.
- Les visiteurs peuvent signaler un arrêt en attente ; ils ne peuvent pas le publier comme validé.

## Configuration de l'application

Fournir `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` et `MAPTILER_API_KEY` au build via la configuration locale ou des `--dart-define`. Les clés MapTiler sont visibles dans une application mobile : restreindre leur usage à l'application lorsque le fournisseur le permet et configurer des quotas. Une clé publishable Supabase est publique ; elle ne donne pas à elle seule accès aux données. La sécurité des données dépend notamment des politiques RLS.

Ne jamais intégrer une clé Supabase `service_role` ou une clé secrète dans l'application. Ne pas partager ni enregistrer les valeurs des clés dans les tickets, les journaux ou les messages de revue.

## Rotation après exposition

Révoquer puis remplacer les anciennes clés fournisseur concernées : `GEMINI_API_KEY`, `OPENWEATHER_API_KEY` et `GOOGLE_MAPS_API_KEY`. Examiner les journaux d'usage et les plafonds de facturation du fournisseur. Si la clé `MAPTILER_API_KEY` a été publiée sans restriction, la restreindre ou la remplacer. La clé `SUPABASE_PUBLISHABLE_KEY` est destinée au client et sa présence seule ne remplace pas la mise en place de RLS.

## Signature Android

La signature de production est configurée séparément à partir d'un fichier local `android/key.properties`, ignoré par Git. Copier `android/key.properties.example` vers `android/key.properties`, puis renseigner les chemins et identifiants locaux. Créer le keystore hors du dépôt, par exemple avec `keytool -genkey -v -keystore <chemin-local>/transit-ci-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias <alias-local>`. Conserver le keystore et son mot de passe dans un stockage sécurisé et sauvegardé ; leur perte peut empêcher la publication de mises à jour de l'application. Une build release ne doit jamais être signée avec la clé debug.
