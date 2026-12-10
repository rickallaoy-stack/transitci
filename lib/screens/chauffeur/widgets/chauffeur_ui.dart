import 'package:flutter/material.dart';

import '../chauffeur_theme.dart';

/// Conteneur de page avec largeur maximale et marges cohérentes.
///
/// Sur téléphone, il occupe toute la largeur. Sur desktop/tablette, il
/// centre le contenu pour éviter des lignes de texte trop longues.
class ChauffeurContent extends StatelessWidget {
  const ChauffeurContent({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(ChauffeurTheme.gapL),
    this.maxWidth = ChauffeurTheme.maxContentWidth,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Scaffold des onglets racine : l'AppBar n'affiche jamais de flèche retour.
class ChauffeurRootScaffold extends StatelessWidget {
  const ChauffeurRootScaffold({
    super.key,
    required this.title,
    required this.body,
    this.floatingActionButton,
  });

  final String title;
  final Widget body;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(top: false, child: body),
      floatingActionButton: floatingActionButton,
    );
  }
}

/// Carte standard du parcours chauffeur.
///
/// La couleur, le rayon et la bordure viennent du thème ; seules les
/// variantes sémantiques (fond atténué, sans bordure) sont exposées.
class ChauffeurCard extends StatelessWidget {
  const ChauffeurCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(ChauffeurTheme.gapL),
    this.color,
    this.border = true,
    this.radius = ChauffeurTheme.radiusCard,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final bool border;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: border
            ? const BorderSide(color: ChauffeurTheme.border)
            : BorderSide.none,
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onTap == null) return card;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: card,
    );
  }
}

/// Bandeau d'en-tête des écrans d'authentification et de complétion.
class ChauffeurHeader extends StatelessWidget {
  const ChauffeurHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.leading,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onHeader = theme.colorScheme.onPrimary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXxl,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [ChauffeurTheme.orangeDeep, ChauffeurTheme.orangeDeepest],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        children: [
          if (leading != null)
            Align(alignment: Alignment.topLeft, child: leading)
          else
            const SizedBox(height: ChauffeurTheme.gapS),
          const SizedBox(height: ChauffeurTheme.gapM),
          Container(
            width: ChauffeurTheme.iconBadgeSize,
            height: ChauffeurTheme.iconBadgeSize,
            decoration: BoxDecoration(
              color: onHeader.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(ChauffeurTheme.radiusIcon),
            ),
            child: Icon(icon, color: onHeader, size: 32),
          ),
          const SizedBox(height: ChauffeurTheme.gapL),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(color: onHeader),
          ),
          const SizedBox(height: ChauffeurTheme.gapS),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: onHeader),
          ),
        ],
      ),
    );
  }
}

/// Champ de formulaire : libellé au-dessus, saisie dans un champ thémé.
class ChauffeurField extends StatelessWidget {
  const ChauffeurField({
    super.key,
    required this.label,
    required this.controller,
    required this.icon,
    this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.suffix,
    this.textInputAction,
    this.onChanged,
    this.enabled = true,
    this.autofillHints,
    this.helperText,
    this.errorText,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;
  final String? hint;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final Iterable<String>? autofillHints;
  final String? helperText;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: ChauffeurTheme.gapS),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          obscureText: obscureText,
          textInputAction: textInputAction,
          onChanged: onChanged,
          enabled: enabled,
          autofillHints: autofillHints,
          style: theme.textTheme.bodyMedium,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: Icon(icon),
            suffixIcon: suffix,
            helperText: helperText,
            errorText: errorText,
          ),
        ),
      ],
    );
  }
}

/// Liste déroulante avec le même libellé au-dessus que [ChauffeurField].
class ChauffeurDropdownField<T> extends StatelessWidget {
  const ChauffeurDropdownField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final IconData icon;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: ChauffeurTheme.gapS),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
          style: theme.textTheme.bodyMedium,
          dropdownColor: theme.colorScheme.surface,
          decoration: InputDecoration(prefixIcon: Icon(icon)),
        ),
      ],
    );
  }
}

/// État vide ou d'erreur homogène.
class ChauffeurEmptyState extends StatelessWidget {
  const ChauffeurEmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ChauffeurTheme.gapL,
        vertical: ChauffeurTheme.gapXxl,
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: ChauffeurTheme.textTertiary),
          const SizedBox(height: ChauffeurTheme.gapS),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: ChauffeurTheme.gapS),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Bouton principal pleine largeur, avec état de chargement.
class ChauffeurPrimaryButton extends StatelessWidget {
  const ChauffeurPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        child: loading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.onPrimary,
                ),
              )
            : Text(label),
      ),
    );
  }
}

/// Petite étiquette (type de véhicule, « Bientôt »…).
class ChauffeurTag extends StatelessWidget {
  const ChauffeurTag({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ChauffeurTheme.gapS,
        vertical: ChauffeurTheme.gapXs,
      ),
      decoration: BoxDecoration(
        color: ChauffeurTheme.orangeTint,
        borderRadius: BorderRadius.circular(ChauffeurTheme.radiusPill),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: ChauffeurTheme.orangeText,
        ),
      ),
    );
  }
}

/// Section titrée contenant une carte d'options.
class ChauffeurSection extends StatelessWidget {
  const ChauffeurSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: ChauffeurTheme.gapXs,
            bottom: ChauffeurTheme.gapS,
          ),
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        ChauffeurCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Ligne d'option d'une [ChauffeurSection].
class ChauffeurOption extends StatelessWidget {
  const ChauffeurOption({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;

    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ChauffeurTheme.gapL,
        vertical: 14,
      ),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: ChauffeurTheme.gapM),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodyMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: ChauffeurTheme.gapXs),
                  Text(subtitle!, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
          if (enabled)
            const Icon(
              Icons.chevron_right,
              size: 18,
              color: ChauffeurTheme.textTertiary,
            ),
        ],
      ),
    );

    if (!enabled) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
