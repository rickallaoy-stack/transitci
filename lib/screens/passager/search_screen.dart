// TODO: écran itinéraire fusionné dans home_bottom_panel.dart.
// Cette route n'est plus utilisée et peut être supprimée une fois
// tous les appels à /passager/search remplacés.

import 'package:flutter/material.dart';

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text('Recherche disponible dans le panneau principal.'),
      ),
    );
  }
}
