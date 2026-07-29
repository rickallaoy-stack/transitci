import 'dart:convert';

class PassengerProfile {
  final String id;
  final String nom;
  final String telephone;
  final String? email;
  final String? avatarUrl;
  final int trajetsTotal;
  final int favorisCount;
  final DateTime? derniereConnexion;

  const PassengerProfile({
    required this.id,
    required this.nom,
    required this.telephone,
    this.email,
    this.avatarUrl,
    this.trajetsTotal = 0,
    this.favorisCount = 0,
    this.derniereConnexion,
  });

  factory PassengerProfile.fromJson(Map<String, dynamic> json) {
    return PassengerProfile(
      id: json['id']?.toString() ?? '',
      nom: json['nom']?.toString() ?? '',
      telephone: json['telephone']?.toString() ?? '',
      email: json['email']?.toString(),
      avatarUrl: json['avatar_url']?.toString(),
      trajetsTotal: json['trajets_total'] is int
          ? json['trajets_total'] as int
          : int.tryParse(json['trajets_total']?.toString() ?? '') ?? 0,
      favorisCount: json['favoris_count'] is int
          ? json['favoris_count'] as int
          : int.tryParse(json['favoris_count']?.toString() ?? '') ?? 0,
      derniereConnexion: json['derniere_connexion'] != null
          ? DateTime.tryParse(json['derniere_connexion'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'telephone': telephone,
        'email': email,
        'avatar_url': avatarUrl,
        'trajets_total': trajetsTotal,
        'favoris_count': favorisCount,
        'derniere_connexion': derniereConnexion?.toIso8601String(),
      };

  String get initiales {
    final parts = nom.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return nom.isNotEmpty ? nom.substring(0, 1).toUpperCase() : '?';
  }
}
