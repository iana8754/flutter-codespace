import 'dart:math' as math;

/// Расчёт цены. Всё считается на телефоне, формулу легко менять.
///
/// Цена = (подача + бензин + километры + минуты) * спрос * ночь + доплата за людей
///  - бензин: 8 л/100 км * 60 руб/л = 4,8 руб/км (округлили до 5)
///  - минуты: берём время С УЧЁТОМ ПРОБОК из Яндекса, поэтому пробки уже дороже
///  - спрос: заказов в поиске / водителей. Больше заказов, чем машин — дороже (до x1,6)
///  - ночь (23:00–06:00): x1,2
///  - каждый пассажир сверх первого: +30 руб
class PriceInfo {
  const PriceInfo({
    required this.total,
    required this.base,
    required this.fuel,
    required this.distance,
    required this.time,
    required this.passengersExtra,
    required this.surge,
    required this.night,
    required this.trafficFactor,
  });

  final int total;
  final double base;
  final double fuel;
  final double distance;
  final double time;
  final double passengersExtra;
  final double surge;
  final bool night;
  final double trafficFactor;

  String get trafficText {
    if (trafficFactor < 1.15) return 'дороги свободны';
    if (trafficFactor < 1.4) return 'небольшие пробки';
    return 'сильные пробки';
  }

  String get demandText {
    if (surge <= 1.0) return 'обычный спрос';
    return 'высокий спрос ×${surge.toStringAsFixed(1).replaceAll('.', ',')}';
  }
}

PriceInfo calcPrice({
  required int meters,
  required int seconds,
  required int passengers,
  required int openRides,
  required int drivers,
  DateTime? now,
}) {
  const base = 100.0;
  const fuelPerKm = 5.0;
  const perKm = 12.0;
  const perMin = 5.0;
  const extraPassenger = 30.0;
  const minPrice = 150;

  final km = meters / 1000.0;
  final min = seconds / 60.0;
  final fuel = km * fuelPerKm;
  final distance = km * perKm;
  final time = min * perMin;

  // Во сколько раз едем дольше, чем без пробок (свободно ~40 км/ч по городу).
  final freeSeconds = meters / (40 / 3.6);
  final traffic =
      freeSeconds <= 0 ? 1.0 : (seconds / freeSeconds).clamp(1.0, 3.0).toDouble();

  // Спрос: сколько заказов приходится на одну машину.
  final ratio = (openRides + 1) / math.max(drivers, 1);
  final surge = ratio <= 1 ? 1.0 : math.min(1.6, 1 + (ratio - 1) * 0.2);

  final hour = (now ?? DateTime.now()).hour;
  final night = hour >= 23 || hour < 6;

  final extra = (passengers - 1) * extraPassenger;
  var total = (base + fuel + distance + time) * surge * (night ? 1.2 : 1.0) + extra;
  total = (total / 10).round() * 10.0;

  return PriceInfo(
    total: math.max(minPrice, total.toInt()),
    base: base,
    fuel: fuel,
    distance: distance,
    time: time,
    passengersExtra: extra,
    surge: surge,
    night: night,
    trafficFactor: traffic,
  );
}
