import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';

class TodaFeederService {
  static const _terminalAssetFiles = [
    'FCIE_TODA.geojson',
    'CRAFSS_TODA.geojson',
    'CHARM_TODA.geojson',
    'BM_TODA.geojson',
    'ACA_TODA.geojson',
    'MH2000_TODA.geojson',
    'MCPAVS_TODA.geojson',
    'MCDP_TODA.geojson',
    'LPS_TODA.geojson',
    'L1_TODA.geojson',
    'KA_TODA.geojson',
    'GHS_TODA.geojson',
    'GATS_TODA.geojson',
    'FEDS_TODA.geojson',
    'PAM_TODA.geojson',
    'TRODDAC.geojson',
    'SSVRM_TODA.geojson',
    'SSDGC_TODA.geojson',
    'SMCHC_TODA.geojson',
    'SAMICO_TODA.geojson',
    'PATODA.geojson',
    'PALIPARAN1_TODA.geojson',
    'WIN_TODA.geojson',
    'WES_TODA.geojson',
    'V1_TODA.geojson',
  ];

  final List<_TodaPoint> _points = [];
  final List<_TodaConnection> _connections = [];
  double terminalSnapRadiusMeters = 350;
  double residentialVicinityMeters = 1200;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    await _loadConnections();
    await _loadPoints();
    _initialized = true;
  }

  Future<void> _loadConnections() async {
    try {
      final content = await rootBundle.loadString(
        'assets/data/dasma_transit_data.json',
      );
      final data = json.decode(content) as Map<String, dynamic>;
      final config = data['tricycle_feeder'];
      if (config is! Map<String, dynamic>) return;
      terminalSnapRadiusMeters =
          (config['terminal_snap_radius_meters'] as num?)?.toDouble() ??
          terminalSnapRadiusMeters;
      residentialVicinityMeters =
          (config['residential_vicinity_meters'] as num?)?.toDouble() ??
          residentialVicinityMeters;
      for (final raw in config['connections'] as List<dynamic>? ?? const []) {
        if (raw is Map<String, dynamic>) {
          _connections.add(_TodaConnection.fromJson(raw));
        }
      }
    } catch (error) {
      debugPrint('Unable to load TODA feeder configuration: $error');
    }
  }

  Future<void> _loadPoints() async {
    for (final fileName in _terminalAssetFiles) {
      try {
        final content = await rootBundle.loadString(
          'assets/toda_routes/$fileName',
        );
        final data = json.decode(content) as Map<String, dynamic>;
        for (final raw in data['features'] as List<dynamic>? ?? const []) {
          if (raw is! Map<String, dynamic>) continue;
          final properties = raw['properties'];
          final geometry = raw['geometry'];
          if (properties is! Map<String, dynamic> ||
              geometry is! Map<String, dynamic>) {
            continue;
          }
          final coordinates = geometry['coordinates'];
          final name = properties['name'];
          if (geometry['type'] == 'Point' &&
              coordinates is List &&
              coordinates.length >= 2 &&
              name is String) {
            _points.add(
              _TodaPoint(
                todaId: _todaId(fileName),
                name: name,
                location: LatLng(
                  (coordinates[1] as num).toDouble(),
                  (coordinates[0] as num).toDouble(),
                ),
              ),
            );
          }
        }
      } catch (error) {
        debugPrint('Unable to load TODA feeder asset "$fileName": $error');
      }
    }
  }

  Future<List<TripOption>> addFeeders(
    LatLng from,
    LatLng to,
    List<TripOption> jeepneyOptions,
  ) async {
    await init();
    if (_connections.isEmpty) return jeepneyOptions;

    final candidates = <TripOption>[...jeepneyOptions];
    for (final option in jeepneyOptions) {
      for (final connection in _connections) {
        final jeepneyLeg = option.legs.cast<TripLeg>().lastWhere(
          (leg) =>
              leg.mode == TransitMode.jeepney &&
              (leg.routeId == connection.jeepneyRouteId ||
                  leg.placard == connection.jeepneyRouteId),
          orElse: () => const TripLeg(
            mode: TransitMode.walk,
            fromName: '',
            toName: '',
            instruction: '',
            path: [],
            distanceKm: 0,
            estimatedTimeMin: 0,
            fare: 0,
          ),
        );
        if (jeepneyLeg.routeId == null && jeepneyLeg.placard == null) continue;

        final transferPoint = _points.where(
          (point) =>
              point.todaId == connection.todaId &&
              point.name == connection.pointName,
        );
        if (transferPoint.isEmpty) continue;
        final point = transferPoint.first;

        final supportsFirst =
            connection.direction == 'first' || connection.direction == 'both';
        final supportsLast =
            connection.direction == 'last' || connection.direction == 'both';

        final originDistance = const Distance().as(
          LengthUnit.Meter,
          from,
          point.location,
        );
        final destinationDistance = const Distance().as(
          LengthUnit.Meter,
          to,
          point.location,
        );
        final originVicinity =
            connection.originVicinityMeters ?? residentialVicinityMeters;
        final destinationVicinity =
            connection.destinationVicinityMeters ?? residentialVicinityMeters;

        final hasFirst =
            supportsFirst &&
            originDistance <= originVicinity &&
            _distanceToLeg(point.location, jeepneyLeg) <=
                terminalSnapRadiusMeters;
        final hasLast =
            supportsLast &&
            destinationDistance <= destinationVicinity &&
            _distanceToLeg(
                  point.location,
                  option.legs
                      .where((leg) => leg.mode == TransitMode.jeepney)
                      .last,
                ) <=
                terminalSnapRadiusMeters;

        if (!hasFirst && !hasLast) continue;
        candidates.add(
          _combineOption(
            option,
            from,
            to,
            connection,
            point,
            hasFirst,
            hasLast,
          ),
        );
      }
    }
    candidates.sort(_compare);
    return _deduplicate(candidates).take(4).toList();
  }

  Future<List<TodaSuggestion>> suggestTerminals(
    LatLng from,
    LatLng to,
    List<TripOption> jeepneyOptions,
  ) async {
    await init();

    final candidates = <TodaSuggestion>[];
    for (final point in _points) {
      var jeepneyDistance = double.infinity;
      String? connectedRouteId;
      String? connectedPlacard;

      for (final option in jeepneyOptions) {
        for (final leg in option.legs) {
          if (leg.mode != TransitMode.jeepney) continue;
          final distance = _distanceToLeg(point.location, leg);
          if (distance < jeepneyDistance) {
            jeepneyDistance = distance;
            connectedRouteId = leg.routeId;
            connectedPlacard = leg.placard;
          }
        }
      }

      final originMeters = const Distance().as(
        LengthUnit.Meter,
        from,
        point.location,
      );
      final destinationMeters = const Distance().as(
        LengthUnit.Meter,
        to,
        point.location,
      );
      final hasNearbyJeepney = jeepneyDistance <= 1000;
      if (!hasNearbyJeepney) continue;

      final originSuitable = originMeters <= residentialVicinityMeters;
      final destinationSuitable =
          destinationMeters <= residentialVicinityMeters;
      if (!originSuitable && !destinationSuitable) continue;

      final role = originSuitable && destinationSuitable
          ? 'First-mile or last-mile'
          : originSuitable
          ? 'First-mile'
          : 'Last-mile';
      final verified = _connections.any(
        (connection) =>
            connection.todaId == point.todaId &&
            connection.pointName == point.name &&
            (connection.jeepneyRouteId == connectedRouteId ||
                connection.jeepneyRouteId == connectedPlacard),
      );
      final distanceToOriginOrDestination = originSuitable
          ? originMeters
          : destinationMeters;
      final score =
          distanceToOriginOrDestination +
          jeepneyDistance +
          (verified ? 0 : residentialVicinityMeters * 0.5);

      candidates.add(
        TodaSuggestion(
          todaId: point.todaId,
          name: '${point.todaId.toUpperCase()} TODA',
          pointName: point.name,
          location: point.location,
          distanceMeters: distanceToOriginOrDestination,
          jeepneyDistanceMeters: jeepneyDistance,
          role: role,
          connectedRouteId: connectedRouteId,
          connectedPlacard: connectedPlacard,
          verified: verified,
          walkingMeters: jeepneyDistance,
          score: score,
        ),
      );
    }

    candidates.sort((a, b) {
      if (a.verified != b.verified) return a.verified ? -1 : 1;
      return a.score.compareTo(b.score);
    });
    return candidates.take(8).toList();
  }

  double _distanceToLeg(LatLng point, TripLeg leg) {
    final path = leg.routePath ?? leg.path;
    if (path.isEmpty) return double.infinity;
    var nearest = double.infinity;
    for (final coordinate in path) {
      final distance = const Distance().as(LengthUnit.Meter, point, coordinate);
      if (distance < nearest) nearest = distance;
    }
    return nearest;
  }

  TripOption _combineOption(
    TripOption base,
    LatLng from,
    LatLng to,
    _TodaConnection connection,
    _TodaPoint point,
    bool hasFirst,
    bool hasLast,
  ) {
    final legs = <TripLeg>[];
    if (hasFirst) {
      final boarding = base.legs
          .where((leg) => leg.mode == TransitMode.jeepney)
          .first;
      final boardingPoint = (boarding.routePath ?? boarding.path)
          .fold<_PointDistance?>(null, (nearest, coordinate) {
            final distance = const Distance().as(
              LengthUnit.Meter,
              point.location,
              coordinate,
            );
            if (nearest == null || distance < nearest.distance) {
              return _PointDistance(coordinate, distance);
            }
            return nearest;
          });
      final boardingLocation = boardingPoint?.point ?? point.location;
      legs.add(
        _tricycleLeg(
          from,
          point.location,
          'Residential origin',
          '${point.name} pickup',
          point,
        ),
      );
      legs.add(
        _walkLeg(
          point.location,
          boardingLocation,
          '${point.name} pickup',
          'Jeepney boarding point',
        ),
      );
    }
    legs.addAll(base.legs);
    if (hasLast) {
      final dropoff = base.legs
          .where((leg) => leg.mode == TransitMode.jeepney)
          .last;
      legs.add(
        _walkLeg(
          (dropoff.paraPoint ?? dropoff.path.last),
          point.location,
          'Jeepney drop-off',
          point.name,
        ),
      );
      legs.add(
        _tricycleLeg(
          point.location,
          to,
          point.name,
          'Residential destination',
          point,
        ),
      );
    }

    final tricycleLegs = legs
        .where((leg) => leg.mode == TransitMode.tricycle)
        .length;
    final transferCount =
        base.transferCount + (hasFirst ? 1 : 0) + (hasLast ? 1 : 0);
    final tricycleTime = legs
        .where((leg) => leg.mode == TransitMode.tricycle)
        .fold<int>(0, (sum, leg) => sum + leg.estimatedTimeMin);
    final walkingTime = legs
        .where((leg) => leg.mode == TransitMode.walk)
        .fold<int>(0, (sum, leg) => sum + leg.estimatedTimeMin);
    final totalTime = base.totalTimeMin + tricycleTime + walkingTime;
    return base.copyWith(
      id: 'TODA_${connection.todaId}_${base.id}',
      legs: legs,
      category: tricycleLegs == 2
          ? 'Tricycle + Jeepney + Tricycle'
          : hasFirst
          ? 'Tricycle + Jeepney'
          : 'Jeepney + Tricycle',
      totalTimeMin: totalTime,
      transferCount: transferCount,
    );
  }

  TripLeg _tricycleLeg(
    LatLng from,
    LatLng to,
    String fromName,
    String toName,
    _TodaPoint point,
  ) {
    final meters = const Distance().as(LengthUnit.Meter, from, to);
    final minutes = (meters / (20 * 1000 / 60)).round();
    return TripLeg(
      mode: TransitMode.tricycle,
      fromName: fromName,
      toName: toName,
      instruction: 'Take ${point.todaId.toUpperCase()} TODA',
      path: [from, to],
      distanceKm: meters / 1000,
      estimatedTimeMin: minutes,
      fare: 0,
      todaId: point.todaId,
      fareAvailable: false,
    );
  }

  TripLeg _walkLeg(LatLng from, LatLng to, String fromName, String toName) {
    final meters = const Distance().as(LengthUnit.Meter, from, to);
    final minutes = (meters / 75).round();
    return TripLeg(
      mode: TransitMode.walk,
      fromName: fromName,
      toName: toName,
      instruction: 'Walk ${meters.round()} m ($minutes min) to $toName',
      path: [from, to],
      distanceKm: meters / 1000,
      estimatedTimeMin: minutes,
      fare: 0,
      isEstimatedStreetPath: true,
    );
  }

  static String _todaId(String fileName) {
    var id = fileName.replaceAll('.geojson', '');
    id = id.replaceAll(RegExp(r'_?TODA$'), '');
    return id.toLowerCase();
  }

  int _compare(TripOption a, TripOption b) {
    final transferCompare = a.transferCount.compareTo(b.transferCount);
    if (transferCompare != 0) return transferCompare;
    final timeCompare = a.totalTimeMin.compareTo(b.totalTimeMin);
    if (timeCompare != 0) return timeCompare;
    return a.totalFare.compareTo(b.totalFare);
  }

  List<TripOption> _deduplicate(List<TripOption> options) {
    final result = <TripOption>[];
    final signatures = <String>{};
    for (final option in options) {
      final signature = option.legs
          .map((leg) => '${leg.mode}:${leg.fromName}:${leg.toName}')
          .join('|');
      if (signatures.add(signature)) result.add(option);
    }
    return result;
  }
}

class _TodaPoint {
  final String todaId;
  final String name;
  final LatLng location;

  const _TodaPoint({
    required this.todaId,
    required this.name,
    required this.location,
  });
}

class _TodaConnection {
  final String todaId;
  final String pointName;
  final String jeepneyRouteId;
  final String direction;
  final double? originVicinityMeters;
  final double? destinationVicinityMeters;

  const _TodaConnection({
    required this.todaId,
    required this.pointName,
    required this.jeepneyRouteId,
    required this.direction,
    this.originVicinityMeters,
    this.destinationVicinityMeters,
  });

  factory _TodaConnection.fromJson(Map<String, dynamic> json) {
    return _TodaConnection(
      todaId: json['toda_id'] as String,
      pointName: json['point_name'] as String,
      jeepneyRouteId: json['jeepney_route_id'] as String,
      direction: json['direction'] as String? ?? 'both',
      originVicinityMeters: (json['origin_vicinity_meters'] as num?)
          ?.toDouble(),
      destinationVicinityMeters: (json['destination_vicinity_meters'] as num?)
          ?.toDouble(),
    );
  }
}

class _PointDistance {
  final LatLng point;
  final double distance;

  const _PointDistance(this.point, this.distance);
}

class TodaSuggestion {
  final String todaId;
  final String name;
  final String pointName;
  final LatLng location;
  final double distanceMeters;
  final double jeepneyDistanceMeters;
  final String role;
  final String? connectedRouteId;
  final String? connectedPlacard;
  final bool verified;
  final double walkingMeters;
  final double score;

  const TodaSuggestion({
    required this.todaId,
    required this.name,
    required this.pointName,
    required this.location,
    required this.distanceMeters,
    required this.jeepneyDistanceMeters,
    required this.role,
    required this.connectedRouteId,
    required this.connectedPlacard,
    required this.verified,
    required this.walkingMeters,
    required this.score,
  });
}
