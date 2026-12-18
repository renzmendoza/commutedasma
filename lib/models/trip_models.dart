import 'package:latlong2/latlong.dart';

import 'transit_models.dart';

enum PassengerFareType { regular, student, senior, pwd }

class FareBreakdown {
  final int totalFare;
  final int regularTotalFare;
  final int discountedTotalFare;
  final PassengerFareType passengerType;
  final List<int> jeepneyLegFares;

  const FareBreakdown({
    required this.totalFare,
    required this.regularTotalFare,
    required this.discountedTotalFare,
    required this.passengerType,
    required this.jeepneyLegFares,
  });

  FareBreakdown copyWith({
    int? totalFare,
    int? regularTotalFare,
    int? discountedTotalFare,
    PassengerFareType? passengerType,
    List<int>? jeepneyLegFares,
  }) {
    return FareBreakdown(
      totalFare: totalFare ?? this.totalFare,
      regularTotalFare: regularTotalFare ?? this.regularTotalFare,
      discountedTotalFare: discountedTotalFare ?? this.discountedTotalFare,
      passengerType: passengerType ?? this.passengerType,
      jeepneyLegFares: jeepneyLegFares ?? this.jeepneyLegFares,
    );
  }
}

class TripLeg {
  final TransitMode mode;
  final String fromName;
  final String toName;
  final String instruction;
  final List<LatLng> path;
  final double distanceKm;
  final int estimatedTimeMin;
  final int fare;
  final String? routeId;
  final String? placard;
  final String? bound;
  final String? origin;
  final String? destination;
  final String? via;
  final bool isModern;
  final List<LatLng>? routePath;
  final int? boardingCoordIndex;
  final int? alightingCoordIndex;
  final double? boardingPosition;
  final double? alightingPosition;
  final LatLng? paraPoint;
  final double? distanceFromRouteMeters;
  final String? paraLabel;
  final String? paraLandmark;
  final bool isEstimatedStreetPath;
  final String? todaId;
  final bool fareAvailable;
  final bool isTricycleFeeder;
  final bool isMappedRoute;

  const TripLeg({
    required this.mode,
    required this.fromName,
    required this.toName,
    required this.instruction,
    required this.path,
    required this.distanceKm,
    required this.estimatedTimeMin,
    required this.fare,
    this.routeId,
    this.placard,
    this.bound,
    this.origin,
    this.destination,
    this.via,
    this.isModern = false,
    this.routePath,
    this.boardingCoordIndex,
    this.alightingCoordIndex,
    this.boardingPosition,
    this.alightingPosition,
    this.paraPoint,
    this.distanceFromRouteMeters,
    this.paraLabel,
    this.paraLandmark,
    this.isEstimatedStreetPath = false,
    this.todaId,
    this.fareAvailable = true,
    this.isTricycleFeeder = false,
    this.isMappedRoute = false,
  });

  TripLeg copyWith({
    String? fromName,
    String? toName,
    String? instruction,
    List<LatLng>? path,
    double? distanceKm,
    int? estimatedTimeMin,
    int? fare,
    String? routeId,
    String? placard,
    String? bound,
    String? origin,
    String? destination,
    String? via,
    bool? isModern,
    List<LatLng>? routePath,
    int? boardingCoordIndex,
    int? alightingCoordIndex,
    double? boardingPosition,
    double? alightingPosition,
    LatLng? paraPoint,
    double? distanceFromRouteMeters,
    String? paraLabel,
    String? paraLandmark,
    bool? isEstimatedStreetPath,
    String? todaId,
    bool? fareAvailable,
    bool? isTricycleFeeder,
    bool? isMappedRoute,
  }) {
    return TripLeg(
      mode: mode,
      fromName: fromName ?? this.fromName,
      toName: toName ?? this.toName,
      instruction: instruction ?? this.instruction,
      path: path ?? this.path,
      distanceKm: distanceKm ?? this.distanceKm,
      estimatedTimeMin: estimatedTimeMin ?? this.estimatedTimeMin,
      fare: fare ?? this.fare,
      routeId: routeId ?? this.routeId,
      placard: placard ?? this.placard,
      bound: bound ?? this.bound,
      origin: origin ?? this.origin,
      destination: destination ?? this.destination,
      via: via ?? this.via,
      isModern: isModern ?? this.isModern,
      routePath: routePath ?? this.routePath,
      boardingCoordIndex: boardingCoordIndex ?? this.boardingCoordIndex,
      alightingCoordIndex: alightingCoordIndex ?? this.alightingCoordIndex,
      boardingPosition: boardingPosition ?? this.boardingPosition,
      alightingPosition: alightingPosition ?? this.alightingPosition,
      paraPoint: paraPoint ?? this.paraPoint,
      distanceFromRouteMeters:
          distanceFromRouteMeters ?? this.distanceFromRouteMeters,
      paraLabel: paraLabel ?? this.paraLabel,
      paraLandmark: paraLandmark ?? this.paraLandmark,
      isEstimatedStreetPath:
          isEstimatedStreetPath ?? this.isEstimatedStreetPath,
      todaId: todaId ?? this.todaId,
      fareAvailable: fareAvailable ?? this.fareAvailable,
      isTricycleFeeder: isTricycleFeeder ?? this.isTricycleFeeder,
      isMappedRoute: isMappedRoute ?? this.isMappedRoute,
    );
  }
}

class TripOption {
  final String id;
  final List<TripLeg> legs;
  final String category;
  final FareBreakdown fareBreakdown;
  final int totalTimeMin;
  final int transferCount;
  final List<String> alternativePlacards;

  const TripOption({
    required this.id,
    required this.legs,
    required this.category,
    required this.fareBreakdown,
    required this.totalTimeMin,
    required this.transferCount,
    this.alternativePlacards = const [],
  });

  int get totalFare => fareBreakdown.totalFare;

  double get totalDistanceKm =>
      legs.fold(0.0, (total, leg) => total + leg.distanceKm);

  double get totalWalkingMeters => legs
      .where((leg) => leg.mode == TransitMode.walk)
      .fold(0.0, (total, leg) => total + leg.distanceKm * 1000);

  double get effortScore {
    final rideMinutes = legs
        .where((leg) => leg.mode == TransitMode.jeepney)
        .fold(0, (total, leg) => total + leg.estimatedTimeMin);
    final walkingMinutes = totalWalkingMeters / 75;
    return rideMinutes +
        walkingMinutes * 1.8 +
        transferCount * 12.0 +
        (transferCount > 1 ? (transferCount - 1) * 8.0 : 0) +
        totalFare * 0.15;
  }

  TripOption copyWith({
    String? id,
    List<TripLeg>? legs,
    String? category,
    FareBreakdown? fareBreakdown,
    int? totalTimeMin,
    int? transferCount,
    List<String>? alternativePlacards,
  }) {
    return TripOption(
      id: id ?? this.id,
      legs: legs ?? this.legs,
      category: category ?? this.category,
      fareBreakdown: fareBreakdown ?? this.fareBreakdown,
      totalTimeMin: totalTimeMin ?? this.totalTimeMin,
      transferCount: transferCount ?? this.transferCount,
      alternativePlacards: alternativePlacards ?? this.alternativePlacards,
    );
  }
}
