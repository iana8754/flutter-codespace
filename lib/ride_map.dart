import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:yandex_maps_mapkit/image.dart' as ymimg;
import 'package:yandex_maps_mapkit/mapkit.dart' as ymk;
import 'package:yandex_maps_mapkit/mapkit_factory.dart';
import 'package:yandex_maps_mapkit/yandex_map.dart';

import 'config.dart';
import 'map_icons.dart';
import 'models.dart';

const _blue = Color(0xFF2F80ED);
const _red = Color(0xFFE53935);

/// Моё местоположение (с запросом разрешения). null — если не вышло.
Future<ymk.Point?> getMyLocation(void Function(String) toast) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      toast('Включите геолокацию на телефоне');
      return null;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      toast('Нет доступа к геолокации');
      return null;
    }
    final pos = await Geolocator.getCurrentPosition();
    return ymk.Point(latitude: pos.latitude, longitude: pos.longitude);
  } catch (_) {
    toast('Не удалось определить местоположение');
    return null;
  }
}

final class _MapInput implements ymk.MapInputListener {
  _MapInput(this.onTap);
  final void Function(ymk.Point) onTap;

  @override
  void onMapTap(ymk.Map map, ymk.Point point) => onTap(point);

  @override
  void onMapLongTap(ymk.Map map, ymk.Point point) => onTap(point);
}

/// Управляет картой: маршрут, маркеры, камера. Один на экран.
/// MapKit хранит слабые ссылки, поэтому всё лежит в полях.
class RideMapController {
  ymk.MapWindow? _window;
  ymk.TrafficLayer? _traffic;
  ymk.UserLocationLayer? _user;
  ymk.MapObjectCollection? _routeLayer;
  ymk.MapObjectCollection? _markerLayer;
  _MapInput? _input;
  ymimg.ImageProvider? _iconFrom;
  ymimg.ImageProvider? _iconTo;
  String _fromText = '';
  String _toText = '';

  /// Нажатие на карту.
  void Function(ymk.Point)? onTap;

  /// Карта готова.
  VoidCallback? onReady;

  /// Размер экрана (ставит RideMap) — нужен для подбора масштаба.
  Size screen = Size.zero;

  Future<void> attach(ymk.MapWindow w) async {
    _window = w;
    _traffic = mapkit.createTrafficLayer(w)..setTrafficVisible(true);
    _user = mapkit.createUserLocationLayer(w)..setVisible(false);
    _routeLayer = w.map.mapObjects.addCollection();
    _markerLayer = w.map.mapObjects.addCollection();
    _input = _MapInput((p) => onTap?.call(p));
    w.map.addInputListener(_input!);
    onReady?.call();
  }

  void showUser(bool v) => _user?.setVisible(v);

  void move(ymk.Point p, {double zoom = 15.0}) {
    _window?.map.move(ymk.CameraPosition(p, zoom: zoom, azimuth: 0.0, tilt: 0.0));
  }

  /// Перерисовать всё: маршрут (если есть) и маркеры «откуда/куда».
  Future<void> draw({
    AppPlace? from,
    AppPlace? to,
    RouteResult? route,
    bool fit = false,
  }) async {
    final layer = _routeLayer;
    final markers = _markerLayer;
    if (layer == null || markers == null) return;

    try {
      if (to != null && _toText != to.name) {
        final bytes = await makeLabelIcon(text: to.name, color: _red);
        _iconTo = ymimg.ImageProvider.fromImageProvider(MemoryImage(bytes));
        _toText = to.name;
      }
      if (from != null && _fromText != from.name) {
        final bytes = await makeLabelIcon(text: from.name, color: _blue);
        _iconFrom = ymimg.ImageProvider.fromImageProvider(MemoryImage(bytes));
        _fromText = from.name;
      }
    } catch (_) {}

    try {
      layer.clear();
      markers.clear();

      if (route != null) {
        for (final seg in route.segments) {
          if (seg.polyline.points.length < 2) continue;
          layer.addPolylineWithGeometry(seg.polyline)
            ..strokeWidth = seg.width
            ..setStrokeColor(seg.color)
            ..outlineWidth = 2.5
            ..outlineColor = Colors.white;
        }
      }
      if (from != null && _iconFrom != null) {
        markers.addPlacemark()
          ..geometry = from.point
          ..setIcon(_iconFrom!);
      }
      if (to != null && _iconTo != null) {
        markers.addPlacemark()
          ..geometry = to.point
          ..setIcon(_iconTo!);
      }

      if (fit) {
        if (route != null) {
          _fit(route.points);
        } else {
          _fit([if (from != null) from.point, if (to != null) to.point]);
        }
      }
    } catch (_) {}
  }

  double _log2(double x) => math.log(x) / math.ln2;

  /// Масштаб так, чтобы маршрут был виден над нижней панелью.
  void _fit(List<ymk.Point> pts) {
    final w = _window;
    if (w == null || pts.isEmpty || screen == Size.zero) return;
    var minLat = pts.first.latitude, maxLat = minLat;
    var minLon = pts.first.longitude, maxLon = minLon;
    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }
    final midLat = (minLat + maxLat) / 2;
    final midLon = (minLon + maxLon) / 2;
    final latSpan = math.max(maxLat - minLat, 0.0015);
    final lonSpan = math.max(maxLon - minLon, 0.0015);
    final cosLat = math.cos(midLat * math.pi / 180).abs().clamp(0.2, 1.0).toDouble();
    final zLon = _log2(360 * screen.width / (256 * lonSpan * 1.6));
    final zLat = _log2(360 * screen.height * 0.4 * cosLat / (256 * latSpan * 1.6));
    final zoom = math.min(zLon, zLat).clamp(3.0, 17.0).toDouble();
    final latVisible = 360 * screen.height * cosLat / (256 * math.pow(2, zoom));
    final centerLat = midLat - latVisible * 0.2;
    if (zoom.isNaN || centerLat.isNaN || midLon.isNaN) return;
    w.map.move(ymk.CameraPosition(
      ymk.Point(latitude: centerLat, longitude: midLon),
      zoom: zoom,
      azimuth: 0.0,
      tilt: 0.0,
    ));
  }
}

/// Виджет карты. Сам включает/выключает MapKit при сворачивании приложения.
class RideMap extends StatefulWidget {
  const RideMap({super.key, required this.controller});
  final RideMapController controller;

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kMapkitKey.isNotEmpty) mapkit.onStart();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (kMapkitKey.isNotEmpty) mapkit.onStop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (kMapkitKey.isEmpty) return;
    if (state == AppLifecycleState.resumed) mapkit.onStart();
    if (state == AppLifecycleState.paused) mapkit.onStop();
  }

  @override
  Widget build(BuildContext context) {
    widget.controller.screen = MediaQuery.sizeOf(context);
    return YandexMap(onMapCreated: widget.controller.attach);
  }
}
