import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yandex_maps_mapkit/mapkit.dart' as ymk;

import 'models.dart';

SupabaseClient get sb => Supabase.instance.client;

class RideStatus {
  static const searching = 'searching'; // ищем водителя
  static const accepted = 'accepted'; // водитель принял
  static const onWay = 'on_way'; // в пути
  static const done = 'done'; // завершена
  static const cancelled = 'cancelled'; // отменена
  static const active = [searching, accepted, onWay];
}

class Ride {
  const Ride({
    required this.id,
    required this.passengerId,
    required this.driverId,
    required this.fromLat,
    required this.fromLng,
    required this.fromAddress,
    required this.toLat,
    required this.toLng,
    required this.toAddress,
    required this.seconds,
    required this.meters,
    required this.price,
    required this.passengers,
    required this.status,
  });

  final String id;
  final String passengerId;
  final String? driverId;
  final double fromLat, fromLng, toLat, toLng;
  final String fromAddress, toAddress;
  final int seconds, meters, price, passengers;
  final String status;

  factory Ride.fromMap(Map<String, dynamic> m) => Ride(
        id: m['id'] as String,
        passengerId: m['passenger_id'] as String,
        driverId: m['driver_id'] as String?,
        fromLat: (m['from_lat'] as num).toDouble(),
        fromLng: (m['from_lng'] as num).toDouble(),
        fromAddress: (m['from_address'] as String?) ?? '',
        toLat: (m['to_lat'] as num).toDouble(),
        toLng: (m['to_lng'] as num).toDouble(),
        toAddress: (m['to_address'] as String?) ?? '',
        seconds: (m['seconds'] as num).toInt(),
        meters: (m['meters'] as num).toInt(),
        price: (m['price'] as num).toInt(),
        passengers: (m['passengers'] as num).toInt(),
        status: m['status'] as String,
      );

  ymk.Point get fromPoint => ymk.Point(latitude: fromLat, longitude: fromLng);
  ymk.Point get toPoint => ymk.Point(latitude: toLat, longitude: toLng);
  AppPlace get fromPlace =>
      AppPlace(name: fromAddress, address: '', point: fromPoint);
  AppPlace get toPlace => AppPlace(name: toAddress, address: '', point: toPoint);
}

class MarketStats {
  const MarketStats(this.open, this.drivers);
  final int open; // заказов в поиске
  final int drivers; // водителей в системе
}

class RatingInfo {
  const RatingInfo(this.avg, this.count);
  final double avg;
  final int count;
}

/// Все запросы к Supabase в одном месте.
class RideService {
  static String get _uid => sb.auth.currentUser!.id;

  static Future<void> saveRole(String role) async {
    final u = sb.auth.currentUser!;
    await sb.from('profiles').upsert({
      'id': u.id,
      'name': (u.email ?? '').split('@').first,
      'role': role,
    });
  }

  static Future<String?> profileName(String id) async {
    try {
      final row = await sb.from('profiles').select('name').eq('id', id).maybeSingle();
      return row?['name'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Для цены: сколько заказов ждут и сколько водителей.
  static Future<MarketStats> marketStats() async {
    try {
      final open = await sb.from('rides').select('id').eq('status', RideStatus.searching);
      final drivers = await sb.from('profiles').select('id').eq('role', 'driver');
      return MarketStats(open.length, drivers.length);
    } catch (_) {
      return const MarketStats(0, 1);
    }
  }

  // ---------- пассажир ----------

  static Future<Ride> create({
    required AppPlace from,
    required AppPlace to,
    required RouteResult route,
    required int price,
    required int passengers,
  }) async {
    final row = await sb.from('rides').insert({
      'passenger_id': _uid,
      'from_lat': from.point.latitude,
      'from_lng': from.point.longitude,
      'from_address': from.name,
      'to_lat': to.point.latitude,
      'to_lng': to.point.longitude,
      'to_address': to.name,
      'seconds': route.seconds,
      'meters': route.meters,
      'price': price,
      'passengers': passengers,
    }).select().single();
    return Ride.fromMap(row);
  }

  static Future<Ride?> activeForPassenger() async {
    final rows = await sb
        .from('rides')
        .select()
        .eq('passenger_id', _uid)
        .inFilter('status', RideStatus.active)
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : Ride.fromMap(rows.first);
  }

  static Future<void> addReview({
    required String rideId,
    required String driverId,
    required int rating,
    required String comment,
  }) async {
    await sb.from('reviews').insert({
      'ride_id': rideId,
      'driver_id': driverId,
      'passenger_id': _uid,
      'rating': rating,
      'comment': comment,
    });
  }

  // ---------- водитель ----------

  /// Свободные заказы (водитель обновляет список раз в несколько секунд).
  static Future<List<Ride>> openRides() async {
    final rows = await sb
        .from('rides')
        .select()
        .eq('status', RideStatus.searching)
        .order('created_at');
    return [for (final r in rows) Ride.fromMap(r)];
  }

  static Future<Ride?> activeForDriver() async {
    final rows = await sb
        .from('rides')
        .select()
        .eq('driver_id', _uid)
        .inFilter('status', [RideStatus.accepted, RideStatus.onWay])
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : Ride.fromMap(rows.first);
  }

  /// Взять заказ. Сработает, только если его ещё никто не взял.
  static Future<Ride?> accept(String rideId) async {
    final rows = await sb
        .from('rides')
        .update({'driver_id': _uid, 'status': RideStatus.accepted})
        .eq('id', rideId)
        .eq('status', RideStatus.searching)
        .select();
    return rows.isEmpty ? null : Ride.fromMap(rows.first);
  }

  static Future<RatingInfo> myRating() async {
    try {
      final rows = await sb.from('reviews').select('rating').eq('driver_id', _uid);
      if (rows.isEmpty) return const RatingInfo(0, 0);
      final sum = rows.fold<num>(0, (a, r) => a + (r['rating'] as num));
      return RatingInfo(sum / rows.length, rows.length);
    } catch (_) {
      return const RatingInfo(0, 0);
    }
  }

  // ---------- общее ----------

  static Future<void> setStatus(String rideId, String status) async {
    await sb.from('rides').update({'status': status}).eq('id', rideId);
  }

  /// Следим за одним заказом в реальном времени.
  static Stream<Ride?> watchRide(String rideId) {
    return sb
        .from('rides')
        .stream(primaryKey: ['id'])
        .eq('id', rideId)
        .map((rows) => rows.isEmpty ? null : Ride.fromMap(rows.first));
  }
}
