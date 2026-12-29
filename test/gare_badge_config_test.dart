import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/core/map_annotation_manager.dart';
import 'package:transit_ci/core/theme/explorer_theme.dart';

void main() {
  group('Table de configuration des badges de gares', () {
    test('résout les modes actifs SOTRA, Gbaka et Woro-Woro (y compris alias)', () {
      expect(
        MapAnnotationManager.resolveModeBadgeConfig('sotra').key,
        'sotra',
      );
      expect(
        MapAnnotationManager.resolveModeBadgeConfig('gbaka').key,
        'gbaka',
      );
      expect(
        MapAnnotationManager.resolveModeBadgeConfig('woroWoro').key,
        'woroWoro',
      );
      expect(
        MapAnnotationManager.resolveModeBadgeConfig('woro_woro').key,
        'woroWoro',
      );

      expect(
        MapAnnotationManager.badgeImageIdForMode('sotra'),
        'badge_sotra',
      );
      expect(
        MapAnnotationManager.badgeImageIdForMode('gbaka', isTerminus: true),
        'badge_gbaka_terminus',
      );
      expect(
        MapAnnotationManager.badgeImageIdForMode('woroWoro'),
        'badge_woroWoro',
      );
    });

    test('déclare metro et bateau_bus comme prévus mais inactifs → badge neutre', () {
      final metro = MapAnnotationManager.transportModeBadges['metro'];
      final bateau = MapAnnotationManager.transportModeBadges['bateau_bus'];

      expect(metro, isNotNull);
      expect(metro!.planned, isTrue);
      expect(metro.active, isFalse);
      expect(metro.drawIcon, isNull);

      expect(bateau, isNotNull);
      expect(bateau!.planned, isTrue);
      expect(bateau.active, isFalse);
      expect(bateau.drawIcon, isNull);

      expect(
        MapAnnotationManager.resolveModeBadgeConfig('metro').key,
        MapAnnotationManager.neutralBadgeKey,
      );
      expect(
        MapAnnotationManager.resolveModeBadgeConfig('bateau_bus').key,
        MapAnnotationManager.neutralBadgeKey,
      );
      expect(
        MapAnnotationManager.badgeImageIdForMode('metro'),
        'badge_neutral',
      );
      expect(
        MapAnnotationManager.badgeImageIdForMode('bateau_bus', isTerminus: true),
        'badge_neutral_terminus',
      );
    });

    test('résout les alias woroWoro / woro_woro / warren vers Woro-Woro', () {
      for (final alias in const ['woroWoro', 'woro_woro', 'warren']) {
        expect(
          MapAnnotationManager.resolveModeBadgeConfig(alias).key,
          'woroWoro',
          reason: 'alias=$alias doit résoudre vers Woro-Woro',
        );
        expect(
          MapAnnotationManager.badgeImageIdForMode(alias),
          'badge_woroWoro',
        );
        expect(
          MapAnnotationManager.badgeImageIdForMode(alias, isTerminus: true),
          'badge_woroWoro_terminus',
        );
      }
    });

    test('un mode absent de la table (dont yango) retombe sur le badge neutre', () {
      expect(MapAnnotationManager.transportModeBadges.containsKey('yango'), isFalse);

      for (final unknown in ['yango', 'tramway', 'cable_car', '', null]) {
        expect(
          MapAnnotationManager.resolveModeBadgeConfig(unknown).key,
          MapAnnotationManager.neutralBadgeKey,
          reason: 'mode=$unknown doit retomber sur le badge neutre',
        );
        expect(
          MapAnnotationManager.badgeImageIdForMode(unknown),
          'badge_neutral',
        );
        expect(
          MapAnnotationManager.badgeImageIdForMode(unknown, isTerminus: true),
          'badge_neutral_terminus',
        );
      }
    });

    test('résout les statuts communautaires vérifié et en attente', () {
      expect(
        MapAnnotationManager.badgeImageIdForMode(
          'sotra',
          communityStatus: 'valide',
        ),
        MapAnnotationManager.communityVerifiedImageId,
      );
      expect(
        MapAnnotationManager.badgeImageIdForMode(
          'sotra',
          communityStatus: 'en_attente',
        ),
        MapAnnotationManager.communityPendingImageId,
      );
    });

    test('sélectionne la densité 2x ou 3x selon le DPR écran', () {
      expect(MapAnnotationManager.badgePixelRatioFor(1.0), 2);
      expect(MapAnnotationManager.badgePixelRatioFor(2.0), 2);
      expect(MapAnnotationManager.badgePixelRatioFor(2.5), 3);
      expect(MapAnnotationManager.badgePixelRatioFor(3.0), 3);
    });

    testWidgets('génère les 10 sprites PNG au Canvas (2x et 3x, normal et économe)', (tester) async {
      await tester.runAsync(() async {
        final sw = Stopwatch()..start();
        var count = 0;
        for (final config in MapAnnotationManager.activeRenderableModeConfigs) {
          final std = await MapAnnotationManager.renderModeBadgeBytes(
            mode: config.key,
            ambience: ExplorerAmbience.day,
            pixelRatio: 2,
          );
          final hub = await MapAnnotationManager.renderModeBadgeBytes(
            mode: config.key,
            isTerminus: true,
            ambience: ExplorerAmbience.day,
            pixelRatio: 2,
          );
          expect(std.length, greaterThan(100));
          expect(hub.length, greaterThan(100));
          // En-tête PNG valide : 0x89 50 4E 47
          expect(std.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
          expect(hub.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
          count += 2;
        }
        final verified = await MapAnnotationManager.renderCommunityBadgeBytes(
          status: CommunityBadgeStatus.verified,
          ambience: ExplorerAmbience.night,
          economical: true,
          pixelRatio: 3,
        );
        final pending = await MapAnnotationManager.renderCommunityBadgeBytes(
          status: CommunityBadgeStatus.pending,
          ambience: ExplorerAmbience.twilight,
          pixelRatio: 3,
        );
        expect(verified.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        expect(pending.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        count += 2;
        sw.stop();

        expect(count, 10);
        // Second passage (cache mémoire) quasi instantané.
        final swCache = Stopwatch()..start();
        final cached = await MapAnnotationManager.renderModeBadgeBytes(
          mode: 'sotra',
          ambience: ExplorerAmbience.day,
          pixelRatio: 2,
        );
        swCache.stop();
        debugPrint(
          '⏱️ Benchmark Canvas : $count sprites générés à froid en '
          '${sw.elapsedMilliseconds} ms (cache: ${swCache.elapsedMicroseconds} µs)',
        );
        expect(cached.length, greaterThan(100));
        expect(swCache.elapsedMilliseconds, lessThanOrEqualTo(sw.elapsedMilliseconds + 5));
      });
    });
  });
}
