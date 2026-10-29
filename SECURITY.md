# Sécurité applicative

## Clés fournisseur

Les clés Gemini (`GEMINI_API_KEY`) et OpenWeather (`OPENWEATHER_API_KEY`) doivent être configurées dans les secrets des Supabase Edge Functions. Elles ne doivent jamais être intégrées dans Flutter, dans un asset, dans une préférence locale ou dans un dépôt Git. Les anciennes clés intégrées au client doivent être révoquées et remplacées.

Déployer les fonctions `gemini-proxy` et `weather-proxy` après avoir configuré ces secrets dans le tableau de bord Supabase. Les fonctions valident les méthodes, les champs, les tailles et les valeurs reçues, puis appliquent une limite de requêtes indicative par adresse IP et instance.

Les limites en mémoire des Edge Functions sont une protection de base et ne constituent pas un quota global distribué. Configurer aussi des plafonds de dépenses et des alertes chez les fournisseurs. Pour une limitation globale, utiliser un stockage partagé ou une passerelle disposant de quotas distribués.

## Configuration de l'application

Fournir `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` et `MAPTILER_API_KEY` au build via la configuration locale ou des `--dart-define`. Les clés MapTiler sont visibles dans une application mobile : restreindre leur usage à l'application lorsque le fournisseur le permet et configurer des quotas. Une clé publishable Supabase est publique ; elle ne donne pas à elle seule accès aux données. La sécurité des données dépend notamment des politiques RLS.

Ne jamais intégrer une clé Supabase `service_role` ou une clé secrète dans l'application. Ne pas partager ni enregistrer les valeurs des clés dans les tickets, les journaux ou les messages de revue.

## Rotation après exposition

Révoquer puis remplacer les anciennes clés fournisseur concernées : `GEMINI_API_KEY` et `OPENWEATHER_API_KEY`. Examiner les journaux d'usage et les plafonds de facturation du fournisseur. Si la clé `MAPTILER_API_KEY` a été publiée sans restriction, la restreindre ou la remplacer. La clé `SUPABASE_PUBLISHABLE_KEY` est destinée au client et sa présence seule ne remplace pas la mise en place de RLS.

## Signature Android

La signature de production est configurée séparément à partir d'un fichier local `android/key.properties`, ignoré par Git. Copier `android/key.properties.example` vers `android/key.properties`, puis renseigner les chemins et identifiants locaux. Créer le keystore hors du dépôt, par exemple avec `keytool -genkey -v -keystore <chemin-local>/transit-ci-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias <alias-local>`. Conserver le keystore et son mot de passe dans un stockage sécurisé et sauvegardé ; leur perte peut empêcher la publication de mises à jour de l'application. Une build release ne doit jamais être signée avec la clé debug.
