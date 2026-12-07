import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:yandex_maps_mapkit/mapkit.dart' as ymk;

import 'config.dart';
import 'models.dart';
import 'ride_map.dart';
import 'ride_service.dart';
import 'routing.dart';

class DriverScreen extends StatefulWidget {
  const DriverScreen({super.key});

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  final _map = RideMapController();
  final _routing = RoutingService();

  ymk.Point? _me;
  Timer? _poll;
  List<Ride> _open = [];
  String? _previewId;
  Ride? _active;
  StreamSubscription<Ride?>? _sub;
  bool _busy = false;
  RatingInfo _rating = const RatingInfo(0, 0);

  @override
  void initState() {
    super.initState();
    _map.onReady = _init;
  }

  @override
  void dispose() {
    _poll?.cancel();
    _sub?.cancel();
    _routing.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _init() async {
    final p = await getMyLocation(_toast);
    if (p != null && mounted) {
      _me = p;
      _map.showUser(true);
      _map.move(p);
    }
    final rating = await RideService.myRating();
    if (mounted) setState(() => _rating = rating);
    try {
      final a = await RideService.activeForDriver();
      if (a != null) {
        _setActive(a);
        return;
      }
    } catch (_) {}
    _startPolling();
  }

  // ---------- список заказов ----------

  void _startPolling() {
    _poll?.cancel();
    _loadOpen();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _loadOpen());
  }

  Future<void> _loadOpen() async {
    try {
      final list = await RideService.openRides();
      if (!mounted || _active != null) return;
      setState(() => _open = list);
    } catch (_) {}
  }

  void _preview(Ride r) {
    setState(() => _previewId = r.id);
    _map.draw(from: r.fromPlace, to: r.toPlace, fit: true);
  }

  Future<void> _accept(Ride r) async {
    setState(() => _busy = true);
    try {
      final taken = await RideService.accept(r.id);
      if (!mounted) return;
      setState(() => _busy = false);
      if (taken == null) {
        _toast('Этот заказ уже взял другой водитель');
        _loadOpen();
        return;
      }
      _setActive(taken);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('Не удалось принять заказ: $e');
    }
  }

  // ---------- активный заказ ----------

  void _setActive(Ride r) {
    _poll?.cancel();
    _sub?.cancel();
    setState(() {
      _active = r;
      _open = [];
      _previewId = null;
    });
    _sub = RideService.watchRide(r.id).listen(_onRide, onError: (_) {});
    _showRoute(r);
  }

  Future<void> _showRoute(Ride r) async {
    _map.draw(from: r.fromPlace, to: r.toPlace, fit: true);
    try {
      final routes = await _routing.drive(r.fromPoint, r.toPoint);
      if (!mounted || _active?.id != r.id) return;
      _map.draw(from: r.fromPlace, to: r.toPlace, route: routes.first, fit: true);
    } catch (_) {}
  }

  void _onRide(Ride? r) {
    if (r == null || !mounted) return;
    if (r.status == RideStatus.cancelled) {
      _toast('Пассажир отменил заказ');
      _finish();
    } else if (r.status == RideStatus.done) {
      _finish();
    } else {
      setState(() => _active = r);
    }
  }

  void _finish() {
    _sub?.cancel();
    if (!mounted) return;
    setState(() {
      _active = null;
      _previewId = null;
    });
    _map.draw();
    _startPolling();
  }

  Future<void> _go() async {
    final a = _active;
    if (a == null) return;
    setState(() => _busy = true);
    try {
      await RideService.setStatus(a.id, RideStatus.onWay);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _active = Ride(
          id: a.id, passengerId: a.passengerId, driverId: a.driverId,
          fromLat: a.fromLat, fromLng: a.fromLng, fromAddress: a.fromAddress,
          toLat: a.toLat, toLng: a.toLng, toAddress: a.toAddress,
          seconds: a.seconds, meters: a.meters, price: a.price,
          passengers: a.passengers, status: RideStatus.onWay,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('Ошибка: $e');
    }
  }

  Future<void> _complete() async {
    final a = _active;
    if (a == null) return;
    setState(() => _busy = true);
    try {
      await RideService.setStatus(a.id, RideStatus.done);
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('Поездка завершена: +${a.price} ₽');
      _finish();
      final rating = await RideService.myRating();
      if (mounted) setState(() => _rating = rating);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('Ошибка: $e');
    }
  }

  // ======================= UI =======================

  @override
  Widget build(BuildContext context) {
    if (kMapkitKey.isEmpty) {
      return const Scaffold(body: Center(child: Text('Не задан ключ MapKit')));
    }
    final top = MediaQuery.of(context).padding.top;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          RideMap(controller: _map),
          Positioned(
            top: top + 12,
            left: 12,
            child: FloatingActionButton.small(
              heroTag: 'drv_back',
              onPressed: () => Navigator.of(context).pop(),
              child: const Icon(Icons.arrow_back),
            ),
          ),
          Positioned(
            top: top + 12,
            right: 12,
            child: Chip(
              avatar: const Icon(Icons.star, color: Colors.amber, size: 18),
              label: Text(_rating.count == 0
                  ? 'Нет отзывов'
                  : '${_rating.avg.toStringAsFixed(1).replaceAll('.', ',')} (${_rating.count})'),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _active != null ? _activePanel(scheme, _active!) : _listPanel(scheme),
          ),
        ],
      ),
    );
  }

  Widget _listPanel(ColorScheme scheme) {
    final h = MediaQuery.of(context).size.height * 0.42;
    return Material(
      elevation: 12,
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SizedBox(
        height: h,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(
                _open.isEmpty ? 'Заказов пока нет…' : 'Заказы (${_open.length})',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: _open.isEmpty
                  ? const Center(child: Text('Ждём новые заказы, список обновляется сам'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      itemCount: _open.length,
                      itemBuilder: (_, i) => _rideCard(scheme, _open[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rideCard(ColorScheme scheme, Ride r) {
    final selected = r.id == _previewId;
    String? toClient;
    final me = _me;
    if (me != null) {
      final d = Geolocator.distanceBetween(
          me.latitude, me.longitude, r.fromLat, r.fromLng);
      toClient = 'Клиент в ${formatDistance(d.round())}';
    }
    return Card(
      color: selected ? scheme.primaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _preview(r),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${r.fromAddress}  →  ${r.toAddress}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                '${formatDuration(r.seconds)} · ${formatDistance(r.meters)} · ${r.passengers} пасс.'
                '${toClient != null ? ' · $toClient' : ''}',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('${r.price} ₽',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  FilledButton(
                    onPressed: _busy ? null : () => _accept(r),
                    child: const Text('Принять'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _activePanel(ColorScheme scheme, Ride r) {
    final onWay = r.status == RideStatus.onWay;
    return Material(
      elevation: 12,
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                onWay ? 'Вы в пути' : 'Заявка выбрана',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.trip_origin, size: 18, color: Color(0xFF2F80ED)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(r.fromAddress)),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.place, size: 18, color: Color(0xFFE53935)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(r.toAddress)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${formatDuration(r.seconds)} · ${formatDistance(r.meters)} · ${r.passengers} пасс. · ${r.price} ₽',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: onWay
                    ? FilledButton.icon(
                        onPressed: _busy ? null : _complete,
                        icon: const Icon(Icons.flag),
                        label: const Text('Завершить'),
                      )
                    : FilledButton.icon(
                        onPressed: _busy ? null : _go,
                        icon: const Icon(Icons.navigation),
                        label: const Text('В путь'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
