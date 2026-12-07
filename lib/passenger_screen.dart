import 'dart:async';

import 'package:flutter/material.dart'; 
import 'package:yandex_maps_mapkit/mapkit.dart' as ymk;

import 'config.dart';
import 'models.dart';
import 'pricing.dart';
import 'ride_map.dart';
import 'ride_service.dart';
import 'routing.dart';
import 'search.dart';

class PassengerScreen extends StatefulWidget {
  const PassengerScreen({super.key});

  @override
  State<PassengerScreen> createState() => _PassengerScreenState();
}

class _PassengerScreenState extends State<PassengerScreen> {
  final _map = RideMapController();
  final _routing = RoutingService();
  final _search = SearchService();
  final _toCtrl = TextEditingController();

  ymk.Point? _me;
  AppPlace? _from;
  AppPlace? _to;
  RouteResult? _route;
  PriceInfo? _price;
  MarketStats _stats = const MarketStats(0, 1);
  int _passengers = 1;
  bool _busy = false;
  String? _error;
  int _token = 0;

  Ride? _ride;
  String? _driverName;
  StreamSubscription<Ride?>? _sub;
  bool _reviewShown = false;

  @override
  void initState() {
    super.initState();
    _map.onTap = _onMapTap;
    _map.onReady = _init;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _search.dispose();
    _routing.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // ---------- старт ----------

  Future<void> _init() async {
    final p = await getMyLocation(_toast);
    if (p != null && mounted) {
      _me = p;
      _map.showUser(true);
      _map.move(p);
      _from = AppPlace(name: 'Моё местоположение', address: '', point: p);
      _search.reverse(
        p,
        onResult: (name) {
          if (name == null || !mounted || _ride != null) return;
          setState(() => _from = AppPlace(name: name, address: '', point: p));
          _map.draw(from: _from, to: _to, route: _route);
        },
        onError: (_) {},
      );
    }
    await _restore();
  }

  /// Если уже есть незавершённый заказ — показываем его.
  Future<void> _restore() async {
    try {
      final r = await RideService.activeForPassenger();
      if (r == null || !mounted) return;
      setState(() {
        _ride = r;
        _from = r.fromPlace;
        _to = r.toPlace;
      });
      _watch(r.id);
      _loadDriverName(r);
      _calcRoute(forRide: true);
    } catch (_) {}
  }

  // ---------- выбор точки назначения ----------

  void _onMapTap(ymk.Point p) {
    if (!mounted || _ride != null) return;
    final coords =
        '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';
    setState(() => _to = AppPlace(name: 'Определяем адрес…', address: coords, point: p));
    _search.reverse(
      p,
      onResult: (name) {
        if (!mounted || _ride != null) return;
        setState(() => _to = AppPlace(name: name ?? 'Точка на карте', address: '', point: p));
        _calcRoute();
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _to = AppPlace(name: 'Точка на карте', address: '', point: p));
        _calcRoute();
      },
    );
  }

  void _onSubmit(String text) {
    final t = text.trim();
    if (t.isEmpty || _ride != null) return;
    FocusScope.of(context).unfocus();
    _search.resolve(
      t,
      _me ?? ymk.Point(latitude: 55.751244, longitude: 37.618423),
      onResult: (place) {
        if (!mounted) return;
        if (place == null) {
          _toast('Ничего не найдено');
          return;
        }
        setState(() => _to = place);
        _calcRoute();
      },
      onError: (e) => _toast('Ошибка поиска: $e'),
    );
  }

  // ---------- маршрут и цена ----------

  Future<void> _calcRoute({bool forRide = false}) async {
    final from = _from, to = _to;
    if (from == null || to == null) return;
    final token = ++_token;
    setState(() {
      _busy = true;
      _error = null;
      _route = null;
      _price = null;
    });
    _map.draw(from: from, to: to);
    try {
      final routes = await _routing.drive(from.point, to.point);
      final stats = forRide ? _stats : await RideService.marketStats();
      if (!mounted || token != _token) return;
      final r = routes.first;
      setState(() {
        _busy = false;
        _route = r;
        _stats = stats;
        _price = _priceFor(r);
      });
      _map.draw(from: from, to: to, route: r, fit: true);
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  PriceInfo _priceFor(RouteResult r) => calcPrice(
        meters: r.meters,
        seconds: r.seconds,
        passengers: _passengers,
        openRides: _stats.open,
        drivers: _stats.drivers,
      );

  void _setPassengers(int n) {
    final r = _route;
    setState(() {
      _passengers = n;
      if (r != null) _price = _priceFor(r);
    });
  }

  // ---------- заказ ----------

  Future<void> _order() async {
    final from = _from, to = _to, route = _route, price = _price;
    if (from == null || to == null || route == null || price == null) return;
    setState(() => _busy = true);
    try {
      final ride = await RideService.create(
        from: from,
        to: to,
        route: route,
        price: price.total,
        passengers: _passengers,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ride = ride;
        _driverName = null;
        _reviewShown = false;
      });
      _watch(ride.id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('Не удалось создать заказ: $e');
    }
  }

  void _watch(String id) {
    _sub?.cancel();
    _sub = RideService.watchRide(id).listen(_onRide, onError: (_) {});
  }

  Future<void> _loadDriverName(Ride r) async {
    final id = r.driverId;
    if (id == null || _driverName != null) return;
    final name = await RideService.profileName(id);
    if (mounted) setState(() => _driverName = name ?? 'Водитель');
  }

  void _onRide(Ride? r) {
    if (r == null || !mounted) return;
    setState(() => _ride = r);
    _loadDriverName(r);
    if (r.status == RideStatus.done) {
      _askReview(r);
    } else if (r.status == RideStatus.cancelled) {
      _toast('Заказ отменён');
      _reset();
    }
  }

  Future<void> _cancel() async {
    final r = _ride;
    if (r == null) return;
    try {
      await RideService.setStatus(r.id, RideStatus.cancelled);
      _reset();
    } catch (e) {
      _toast('Не удалось отменить: $e');
    }
  }

  void _reset() {
    _sub?.cancel();
    _token++;
    if (!mounted) return;
    setState(() {
      _ride = null;
      _driverName = null;
      _to = null;
      _route = null;
      _price = null;
      _error = null;
      _passengers = 1;
      _toCtrl.clear();
    });
    _map.draw(from: _from);
  }

  // ---------- отзыв ----------

  Future<void> _askReview(Ride r) async {
    if (_reviewShown) return;
    _reviewShown = true;
    var rating = 5;
    final ctrl = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Поездка завершена'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${r.price} ₽', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Оцените поездку'),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: () => setS(() => rating = i),
                      icon: Icon(i <= rating ? Icons.star : Icons.star_border,
                          color: Colors.amber, size: 32),
                    ),
                ],
              ),
              TextField(
                controller: ctrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'Комментарий (необязательно)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Пропустить')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Отправить')),
          ],
        ),
      ),
    );
    final driverId = r.driverId;
    if (send == true && driverId != null) {
      try {
        await RideService.addReview(
          rideId: r.id,
          driverId: driverId,
          rating: rating,
          comment: ctrl.text.trim(),
        );
        _toast('Спасибо за отзыв!');
      } catch (_) {
        _toast('Не удалось отправить отзыв');
      }
    }
    _reset();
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
            right: 12,
            child: _ride == null ? _searchBar(scheme) : _backButton(scheme),
          ),
          Positioned(
            right: 12,
            top: top + 76,
            child: FloatingActionButton.small(
              heroTag: 'pass_me',
              tooltip: 'Где я',
              onPressed: () async {
                final p = await getMyLocation(_toast);
                if (p != null) {
                  _me = p;
                  _map.showUser(true);
                  _map.move(p);
                }
              },
              child: const Icon(Icons.my_location),
            ),
          ),
          Align(alignment: Alignment.bottomCenter, child: _panel(scheme)),
        ],
      ),
    );
  }

  Widget _backButton(ColorScheme scheme) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FloatingActionButton.small(
        heroTag: 'pass_back',
        onPressed: () => Navigator.of(context).pop(),
        child: const Icon(Icons.arrow_back),
      ),
    );
  }

  Widget _searchBar(ColorScheme scheme) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: scheme.surface,
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: TextField(
              controller: _toCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: _onSubmit,
              decoration: const InputDecoration(
                hintText: 'Куда едем? (или нажмите на карту)',
                border: InputBorder.none,
              ),
            ),
          ),
          IconButton(
            onPressed: () => _onSubmit(_toCtrl.text),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
    );
  }

  Widget _panel(ColorScheme scheme) {
    Widget? child;
    if (_ride != null) {
      child = _ridePanel(scheme, _ride!);
    } else if (_to != null) {
      child = _orderPanel(scheme);
    }
    if (child == null) return const SizedBox.shrink();
    return Material(
      elevation: 12,
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), child: child),
      ),
    );
  }

  Widget _orderPanel(ColorScheme scheme) {
    final r = _route;
    final p = _price;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.place, color: Color(0xFFE53935)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_to?.name ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            IconButton(
              onPressed: () {
                _token++;
                setState(() {
                  _to = null;
                  _route = null;
                  _price = null;
                  _error = null;
                  _busy = false;
                  _toCtrl.clear();
                });
                _map.draw(from: _from);
              },
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (_busy && r == null) const LinearProgressIndicator(),
        if (_error != null)
          Text(_error!, style: TextStyle(color: scheme.error)),
        if (r != null && p != null) ...[
          const SizedBox(height: 6),
          Text(
            '${formatDuration(r.seconds)} · ${formatDistance(r.meters)}',
            style: const TextStyle(fontSize: 16),
          ),
          Text(
            '${p.trafficText} · ${p.demandText}${p.night ? ' · ночной тариф' : ''}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          Text(
            'Бензин ≈ ${p.fuel.round()} ₽ входит в цену',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Пассажиров:'),
              IconButton(
                onPressed: _passengers > 1 ? () => _setPassengers(_passengers - 1) : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$_passengers', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              IconButton(
                onPressed: _passengers < 4 ? () => _setPassengers(_passengers + 1) : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _order,
              child: Text('Заказать такси · ${p.total} ₽'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _ridePanel(ColorScheme scheme, Ride r) {
    String title;
    switch (r.status) {
      case RideStatus.accepted:
        title = '${_driverName ?? 'Водитель'} принял заказ и скоро будет';
        break;
      case RideStatus.onWay:
        title = 'Вы в пути';
        break;
      default:
        title = 'Ищем водителя…';
    }
    final canCancel = r.status == RideStatus.searching || r.status == RideStatus.accepted;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        if (r.status == RideStatus.searching) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 8),
        Text('${r.fromAddress}  →  ${r.toAddress}',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        Text(
          '${formatDuration(r.seconds)} · ${formatDistance(r.meters)} · ${r.passengers} пасс. · ${r.price} ₽',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        if (canCancel) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(onPressed: _cancel, child: const Text('Отменить заказ')),
          ),
        ],
      ],
    );
  }
}
