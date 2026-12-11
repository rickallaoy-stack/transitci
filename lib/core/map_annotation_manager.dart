import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

class MapAnnotationManager {
  MapAnnotationManager(this.controller);

  static final Map<String, Uint8List> _spriteCache = <String, Uint8List>{};

  final MapLibreMapController controller;
  final Map<String, Symbol> _symbols = {};
  final Map<String, Line> _lines = {};

  Future<void> addImage(String name, Uint8List bytes, {bool sdf = false}) async {
    await controller.addImage(name, bytes, sdf);
  }

  static String _spriteCacheKey(String prefix, Object value, int size) =>
      '$prefix:${value.hashCode}:$size';

  static Future<Uint8List> _cachedSprite(
    String prefix,
    Object value,
    int size,
    Future<Uint8List> Function() generator,
  ) async {
    final key = _spriteCacheKey(prefix, value, size);
    final cached = _spriteCache[key];
    if (cached != null) return cached;
    final generated = await generator();
    _spriteCache[key] = generated;
    return generated;
  }

  Future<void> addColoredCircleImage(String name, Color color, int size) async {
    final bytes = await _cachedSprite(
      'circle',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final paint = Paint()..color = color;
        canvas.drawCircle(Offset(size / 2, size / 2), size * 0.4, paint);
        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addStationArenaImage(String name, Color color, {int size = 96}) async {
    final bytes = await _cachedSprite(
      'arena',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);

        // Halo, anneaux et socle donnent à chaque gare une silhouette de repère de jeu.
        canvas.drawCircle(center, size * .47,
            Paint()..color = color.withValues(alpha: .16));
        canvas.drawCircle(center, size * .39,
            Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = size * .045);
        canvas.drawCircle(center, size * .31,
            Paint()..color = const Color(0xFF17212B)..style = PaintingStyle.fill);
        canvas.drawCircle(center, size * .285,
            Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = size * .025);

        final pedestal = Path()
          ..moveTo(size * .27, size * .68)
          ..lineTo(size * .73, size * .68)
          ..lineTo(size * .64, size * .82)
          ..lineTo(size * .36, size * .82)
          ..close();
        canvas.drawPath(pedestal, Paint()..color = color);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(size / 2, size * .82), width: size * .38, height: size * .09),
          Paint()..color = color.withValues(alpha: .8),
        );
        canvas.drawCircle(center, size * .105, Paint()..color = color);
        canvas.drawCircle(center, size * .055, Paint()..color = Colors.white);

        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  /// Original player marker drawn with Canvas; iconRotate points it to heading.
  Future<void> addExplorerAvatarImage(String name, {int size = 72}) async {
    final bytes = await _cachedSprite(
      'avatar',
      '${name}_$size',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);
        canvas.drawCircle(center.translate(0, size * .035), size * .43,
            Paint()..color = Colors.black.withValues(alpha: .24));
        canvas.drawCircle(center, size * .45,
            Paint()..color = const Color(0x3318AFC0));
        canvas.drawCircle(center, size * .36,
            Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = size * .055);
        canvas.drawCircle(center, size * .30,
            Paint()..color = const Color(0xFF087E8B));
        final headingCone = Path()
          ..moveTo(size * .5, size * .05)
          ..lineTo(size * .68, size * .39)
          ..lineTo(size * .5, size * .34)
          ..lineTo(size * .32, size * .39)
          ..close();
        canvas.drawPath(headingCone, Paint()..color = Colors.white);
        canvas.drawCircle(Offset(size * .5, size * .54), size * .075,
            Paint()..color = Colors.white);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(size * .5, size * .68), width: size * .22, height: size * .19),
            Radius.circular(size * .08),
          ),
          Paint()..color = Colors.white,
        );
        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addNumberImage(String name, int number, Color bg) async {
    const double size = 40;
    final bytes = await _cachedSprite(
      'number',
      '${name}_${number}_${bg.toARGB32()}',
      size.toInt(),
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

        canvas.drawCircle(
          const Offset(size / 2 + 1, size / 2 + 1),
          size * 0.44,
          Paint()..color = Colors.black.withValues(alpha: 0.25),
        );
        canvas.drawCircle(
          const Offset(size / 2, size / 2),
          size * 0.44,
          Paint()..color = bg,
        );
        canvas.drawCircle(
          const Offset(size / 2, size / 2),
          size * 0.30,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );

        final builder = ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: TextAlign.center,
            fontSize: number >= 100 ? 11 : 14,
          ),
        )
          ..pushStyle(ui.TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ))
          ..addText('$number');

        final para = builder.build()
          ..layout(const ui.ParagraphConstraints(width: size));
        canvas.drawParagraph(para, Offset(0, (size - para.height) / 2));

        final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addUserLocationImage(
    String name, {
    Color color = const Color(0xFF00C896),
    int size = 64,
  }) async {
    final bytes = await _cachedSprite(
      'user_loc',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);

        // Halo externe doux
        canvas.drawCircle(
          center,
          size * 0.46,
          Paint()..color = color.withValues(alpha: 0.22),
        );
        // Ombre portée
        canvas.drawCircle(
          center.translate(0, size * 0.03),
          size * 0.30,
          Paint()..color = Colors.black.withValues(alpha: 0.28),
        );
        // Anneau blanc contrastant
        canvas.drawCircle(
          center,
          size * 0.29,
          Paint()..color = Colors.white,
        );
        // Disque central vif
        canvas.drawCircle(
          center,
          size * 0.21,
          Paint()..color = color,
        );
        // Reflet central
        canvas.drawCircle(
          center.translate(-size * 0.04, -size * 0.04),
          size * 0.06,
          Paint()..color = Colors.white.withValues(alpha: 0.55),
        );

        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addPinImage(String name, Color color, {int size = 64}) async {
    final bytes = await _cachedSprite(
      'pin_v2',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final w = size.toDouble();
        final h = (size * 1.32).roundToDouble();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));

        final cx = w / 2;
        final cy = w * 0.46;
        final r = w * 0.38;
        final tipY = h - 3;

        // Ombre au sol sous la pointe
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, tipY - 1),
            width: w * 0.42,
            height: w * 0.14,
          ),
          Paint()..color = Colors.black.withValues(alpha: 0.28),
        );

        // Silhouette goutte (cercle + pointe jusqu'au bas exact du sprite)
        final pinPath = Path()
          ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r))
          ..moveTo(cx - r * 0.78, cy + r * 0.56)
          ..quadraticBezierTo(cx - r * 0.22, tipY - r * 0.35, cx, tipY)
          ..quadraticBezierTo(cx + r * 0.22, tipY - r * 0.35, cx + r * 0.78, cy + r * 0.56)
          ..close();

        // Bordure blanche épaisse pour lisibilité jour & nuit
        canvas.drawPath(
          pinPath,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.10
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(pinPath, Paint()..color = color);

        // Pastille intérieure blanche + point central coloré
        canvas.drawCircle(Offset(cx, cy), r * 0.50, Paint()..color = Colors.white);
        canvas.drawCircle(Offset(cx, cy), r * 0.22, Paint()..color = color);

        final image = await recorder.endRecording().toImage(size, h.toInt());
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<Symbol> addMarker({
    required String id,
    required LatLng position,
    required String imageName,
    double size = 1.0,
    double rotation = 0.0,
    String? anchor,
    bool draggable = false,
  }) async {
    final options = SymbolOptions(
      geometry: position,
      iconImage: imageName,
      iconSize: size,
      iconRotate: rotation,
      iconAnchor: anchor ?? 'center',
      draggable: draggable,
      zIndex: 1,
    );
    final symbol = await controller.addSymbol(options);
    _symbols[id] = symbol;
    return symbol;
  }

  Future<Symbol> addTextMarker({
    required String id,
    required LatLng position,
    required String text,
    double size = 12.0,
    String color = '#000000',
    String? haloColor,
    double? haloWidth,
    Offset? offset,
    String? anchor,
  }) async {
    final options = SymbolOptions(
      geometry: position,
      textField: text,
      textSize: size,
      textColor: color,
      textHaloColor: haloColor,
      textHaloWidth: haloWidth,
      textOffset: offset,
      textAnchor: anchor ?? 'center',
      fontNames: const ['Open Sans Regular'],
      iconImage: '',
      zIndex: 2,
    );
    final symbol = await controller.addSymbol(options);
    _symbols[id] = symbol;
    return symbol;
  }

  Future<Line> addLine({
    required String id,
    required List<LatLng> points,
    String color = '#2196F3',
    double width = 4.0,
    double opacity = 1.0,
    String join = 'round',
  }) async {
    final options = LineOptions(
      geometry: points,
      lineColor: color,
      lineWidth: width,
      lineOpacity: opacity,
      lineBlur: 0,
      lineJoin: join,
    );
    final line = await controller.addLine(options);
    _lines[id] = line;
    return line;
  }

  Future<void> removeMarker(String id) async {
    final symbol = _symbols.remove(id);
    if (symbol != null) {
      await controller.removeSymbol(symbol);
    }
  }

  Future<void> removeLine(String id) async {
    final line = _lines.remove(id);
    if (line != null) {
      await controller.removeLine(line);
    }
  }

  Future<void> clearMarkers() async {
    for (final entry in _symbols.entries.toList()) {
      await controller.removeSymbol(entry.value);
    }
    _symbols.clear();
  }

  Future<void> clearLines() async {
    for (final entry in _lines.entries.toList()) {
      await controller.removeLine(entry.value);
    }
    _lines.clear();
  }

  Future<void> updateMarkerPosition(String id, LatLng position) async {
    final symbol = _symbols[id];
    if (symbol != null) {
      await controller.removeSymbol(symbol);
      _symbols.remove(id);
      final newOptions = symbol.options.copyWith(
        SymbolOptions(geometry: position),
      );
      final newSymbol = await controller.addSymbol(newOptions);
      _symbols[id] = newSymbol;
    }
  }

  Future<void> updateMarkerPose(
    String id, {
    required LatLng position,
    required double bearing,
  }) async {
    final symbol = _symbols[id];
    if (symbol == null) return;
    await controller.updateSymbol(
      symbol,
      SymbolOptions(geometry: position, iconRotate: bearing),
    );
  }

  Future<void> updateMarkerAppearance(
    String id, {
    String? imageName,
    double? size,
    String? text,
    String? textColor,
    double? textSize,
  }) async {
    final symbol = _symbols[id];
    if (symbol == null) return;
    await controller.updateSymbol(
      symbol,
      SymbolOptions(
        iconImage: imageName,
        iconSize: size,
        textField: text,
        textColor: textColor,
        textSize: textSize,
      ),
    );
  }

  Future<Symbol?> getMarker(String id) async => _symbols[id];

  Future<Line?> getLine(String id) async => _lines[id];

  Future<CameraPosition?> getCameraPosition() async {
    return controller.queryCameraPosition();
  }
}
