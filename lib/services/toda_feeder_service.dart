import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';
import 'route_geometry.dart';
import 'walking_route_service.dart';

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

  static const _minimumTerminalHopMeters = 300.0;
  static const _maximumTerminalHopMeters = 3500.0;
  static const _minimumUsefulWalkMeters = 300.0;
  static const _mappedRouteSnapMeters = 50.0;

  final WalkingRouteService _walkingRouteService;
  final AssetBundle _assetBundle;
  final List<_TodaPoint> _points = [];
  final List<_TodaLine> _lines = [];
  final List<_TodaConnection> _connections = [];
  final Set<String> _allowedTodaPairs = {};

  double terminalSnapRadiusMeters = 350;
  double originTerminalRadiusMeters = 500;
  double residentialVicinityMeters = 1200;
  double tricycleBaseFare = 20;
  double tricycleBaseDistanceKm = 1;
  double tricycleSucceedingRatePerKm = 5;
  Future<void>? _initialization;

  TodaFeederService({
    WalkingRouteService? walkingRouteService,
    AssetBundle? assetBundle,
  }) : _walkingRouteService =
           walkingRouteService ?? WalkingRouteService.shared,
       _assetBundle = assetBundle ?? rootBundle;

  Future<void> init() => _initialization ??= _loadData();

  Future<void> _loadData() async {
    await _loadConfiguration();
    await _loadTerminals();
  }

  Future<void> _loadConfiguration() async {
    try {
      final content = await _assetBundle.loadString(
        'assets/data/dasma_transit_data.json',
      );
      final data = json.decode(content) as Map<String, dynamic>;
      final config = data['tricycle_feeder'];
      if (config is Map<String, dynamic>) {
        terminalSnapRadiusMeters =
            (config['terminal_snap_radius_meters'] as num?)?.toDouble() ??
            terminalSnapRadiusMeters;
        originTerminalRadiusMeters =
            (config['origin_terminal_radius_meters'] as num?)?.toDouble() ??
            originTerminalRadiusMeters;
        residentialVicinityMeters =
            (config['residential_vicinity_meters'] as num?)?.toDouble() ??
            residentialVicinityMeters;
        for (final raw in config['connections'] as List<dynamic>? ?? const []) {
          if (raw is Map<String, dynamic>) {
            _connections.add(_TodaConnection.fromJson(raw));
          }
        }
        for (final raw
            in config['allowed_toda_pairs'] as List<dynamic>? ?? const []) {
          if (raw is List &&
              raw.length >= 2 &&
              raw[0] is String &&
              raw[1] is String) {
            _allowedTodaPairs.add(_pairKey(raw[0] as String, raw[1] as String));
          }
        }
      }

      final fareRules = data['fare_rules'];
      final tricycleFare = fareRules is Map<String, dynamic>
          ? fareRules['tricycle']
          : null;
      if (tricycleFare is Map<String, dynamic>) {
        tricycleBaseFare =
            (tricycleFare['base_fare'] as num?)?.toDouble() ?? tricycleBaseFare;
        tricycleBaseDistanceKm =
            (tricycleFare['base_distance'] as num?)?.toDouble() ??
            tricycleBaseDistanceKm;
        tricycleSucceedingRatePerKm =
            (tricycleFare['per_km'] as num?)?.toDouble() ??
            tricycleSucceedingRatePerKm;
      }
    } catch (error) {
      debugPrint('Unable to load TODA feeder configuration: $error');
    }
  }

  Future<void> _loadTerminals() async {
    for (final fileName in _terminalAssetFiles) {
      try {
        final content = await _assetBundle.loadString(
          'assets/toda_terminal_points/$fileName',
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
          final todaId =
              (properties['toda_id'] as String?) ?? _todaId(fileName);
          final coordinates = geometry['coordinates'];
          if (geometry['type'] == 'Point' &&
              coordinates is List &&
              coordinates.length >= 2 &&
              coordinates[0] is num &&
              coordinates[1] is num &&
              properties['name'] is String) {
            _points.add(
              _TodaPoint(
                todaId: todaId.toLowerCase(),
                name: properties['name'] as String,
                location: LatLng(
                  (coordinates[1] as num).toDouble(),
                  (coordinates[0] as num).toDouble(),
                ),
              ),
            );
          } else if (geometry['type'] == 'LineString' && coordinates is List) {
            final path = _decodePath(coordinates);
            if (path.length >= 2) {
              _lines.add(_TodaLine(todaId: todaId.toLowerCase(), path: path));
            }
          } else if (geometry['type'] == 'MultiLineString' &&
              coordinates is List) {
            for (final rawLine in coordinates) {
              if (rawLine is! List) continue;
              final path = _decodePath(rawLine);
              if (path.length >= 2) {
                _lines.add(_TodaLine(todaId: todaId.toLowerCase(), path: path));
              }
            }
          }
        }
      } catch (error) {
        debugPrint('Unable to load TODA feeder asset "$fileName": $error');
      }
    }
  }

  List<LatLng> _decodePath(List<dynamic> coordinates) {
    final points = <LatLng>[];
    for (final coordinate in coordinates) {
      if (coordinate is! List ||
          coordinate.length < 2 ||
          coordinate[0] is! num ||
          coordinate[1] is! num) {
        return const [];
      }
      points.add(
        LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        ),
      );
    }
    return points;
  }

  Future<List<TripOption>> addFeeders(
    LatLng from,
    LatLng to,
    List<TripOption> jeepneyOptions, {
    double? destinationMaxVicinityMeters,
  }) async {
    await init();
    final vicinity = destinationMaxVicinityMeters ?? residentialVicinityMeters;
    final candidates = <TripOption>[...jeepneyOptions];
    final integratedOptions = <Future<TripOption>>[];

    for (final option in jeepneyOptions.where(
      (option) => option.legs.any((leg) => leg.mode == TransitMode.jeepney),
    )) {
      final firstCandidates = _firstMileCandidates(from, option);
      final lastCandidates = _lastMileCandidates(to, option, vicinity);
      for (final first in <_TodaPoint?>[null, ...firstCandidates]) {
        for (final last in <_TodaPoint?>[null, ...lastCandidates]) {
          if (first == null && last == null) continue;
          integratedOptions.add(
            _integrateWithJeepney(from, to, option, first, last),
          );
        }
      }
    }
    candidates.addAll(await Future.wait(integratedOptions));

    candidates.addAll(
      await _terminalHopOptions(
        from,
        to,
        vicinity,
        jeepneyOptions.firstOrNull?.fareBreakdown.passengerType ??
            PassengerFareType.regular,
      ),
    );
    candidates.sort(_compare);
    return _selectOptions(_deduplicate(candidates));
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
      if (jeepneyDistance > 1000) continue;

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

  List<_TodaPoint> _firstMileCandidates(LatLng from, TripOption option) {
    final rideIndex = option.legs.indexWhere(
      (leg) => leg.mode == TransitMode.jeepney,
    );
    if (rideIndex < 0) return const [];
    final initialWalk = _originWalkIndex(option, rideIndex);
    if (initialWalk >= 0 &&
        option.legs[initialWalk].distanceKm * 1000 < _minimumUsefulWalkMeters) {
      return const [];
    }
    final boardingPoint = option.legs[rideIndex].path.firstOrNull;
    if (boardingPoint == null) return const [];

    final candidates = <({_TodaPoint point, double score})>[];
    for (final point in _points) {
      final originMeters = _distanceBetween(from, point.location);
      final boardingMeters = _distanceBetween(point.location, boardingPoint);
      if (originMeters > originTerminalRadiusMeters ||
          boardingMeters > terminalSnapRadiusMeters) {
        continue;
      }
      candidates.add((point: point, score: originMeters + boardingMeters));
    }
    candidates.sort((a, b) => a.score.compareTo(b.score));
    return candidates.take(2).map((candidate) => candidate.point).toList();
  }

  List<_TodaPoint> _lastMileCandidates(
    LatLng to,
    TripOption option,
    double vicinity,
  ) {
    final rideIndex = option.legs.lastIndexWhere(
      (leg) => leg.mode == TransitMode.jeepney,
    );
    if (rideIndex < 0) return const [];
    final finalWalk = _destinationWalkIndex(option, rideIndex);
    if (finalWalk >= 0 &&
        option.legs[finalWalk].distanceKm * 1000 < _minimumUsefulWalkMeters) {
      return const [];
    }
    final ride = option.legs[rideIndex];
    final alightingPoint = ride.paraPoint ?? ride.path.lastOrNull;
    if (alightingPoint == null) return const [];

    final candidates = <({_TodaPoint point, double score})>[];
    for (final point in _points) {
      final destinationMeters = _distanceBetween(to, point.location);
      final alightingMeters = _distanceBetween(point.location, alightingPoint);
      if (destinationMeters > vicinity ||
          alightingMeters > terminalSnapRadiusMeters) {
        continue;
      }
      candidates.add((
        point: point,
        score: destinationMeters + alightingMeters,
      ));
    }
    candidates.sort((a, b) => a.score.compareTo(b.score));
    return candidates.take(2).map((candidate) => candidate.point).toList();
  }

  Future<TripOption> _integrateWithJeepney(
    LatLng from,
    LatLng to,
    TripOption base,
    _TodaPoint? firstTerminal,
    _TodaPoint? lastTerminal,
  ) async {
    final legs = [...base.legs];
    final firstRideIndex = legs.indexWhere(
      (leg) => leg.mode == TransitMode.jeepney,
    );
    final initialWalkIndex = _originWalkIndex(base, firstRideIndex);
    final finalRideIndex = base.legs.lastIndexWhere(
      (leg) => leg.mode == TransitMode.jeepney,
    );
    final finalWalkIndex = _destinationWalkIndex(base, finalRideIndex);
    var firstFeederTime = 0;
    var lastFeederTime = 0;
    var firstFeederFare = 0;
    var lastFeederFare = 0;

    if (firstTerminal != null) {
      final boardingPoint = base.legs[firstRideIndex].path.first;
      final feeder = await _createTricycleLeg(
        from,
        firstTerminal.location,
        boardingPoint,
        'Origin',
        '${base.legs[firstRideIndex].placard ?? 'Jeepney'} boarding point',
        firstTerminal,
        isFeeder: true,
        feederInstruction:
            'Tricycle Feeder from your origin via ${firstTerminal.name} '
            'to the ${base.legs[firstRideIndex].placard ?? 'jeepney'} '
            'boarding point',
      );
      if (initialWalkIndex >= 0) {
        legs.removeAt(initialWalkIndex);
      }
      final rideIndexAfterRemoval = legs.indexWhere(
        (leg) => leg.mode == TransitMode.jeepney,
      );
      legs.insert(rideIndexAfterRemoval, feeder);
      firstFeederTime = feeder.estimatedTimeMin;
      firstFeederFare = feeder.fare;
    }

    if (lastTerminal != null) {
      final ride = base.legs[finalRideIndex];
      final feeder = await _createTricycleLeg(
        ride.paraPoint ?? ride.path.last,
        lastTerminal.location,
        to,
        ride.toName,
        'Destination',
        lastTerminal,
        isFeeder: true,
        feederInstruction:
            'Tricycle Feeder from the jeepney drop-off via '
            '${lastTerminal.name} to your destination',
      );
      if (finalWalkIndex >= 0) {
        legs.removeWhere((leg) => identical(leg, base.legs[finalWalkIndex]));
      }
      final rideIndexAfterRemoval = legs.lastIndexWhere(
        (leg) => leg.mode == TransitMode.jeepney,
      );
      legs.insert(rideIndexAfterRemoval + 1, feeder);
      lastFeederTime = feeder.estimatedTimeMin;
      lastFeederFare = feeder.fare;
    }

    final removedWalkTime =
        (firstTerminal != null && initialWalkIndex >= 0
            ? base.legs[initialWalkIndex].estimatedTimeMin
            : 0) +
        (lastTerminal != null && finalWalkIndex >= 0
            ? base.legs[finalWalkIndex].estimatedTimeMin
            : 0);
    final addedTransfers =
        (firstTerminal == null ? 0 : 1) + (lastTerminal == null ? 0 : 1);
    final addedFare = firstFeederFare + lastFeederFare;
    final fareBreakdown = base.fareBreakdown.copyWith(
      totalFare: base.totalFare + addedFare,
      regularTotalFare: base.fareBreakdown.regularTotalFare + addedFare,
      discountedTotalFare: base.fareBreakdown.discountedTotalFare + addedFare,
    );
    final routeModes = <TransitMode>[];
    for (final leg in legs) {
      if (leg.mode == TransitMode.walk) continue;
      if (routeModes.isEmpty || routeModes.last != leg.mode) {
        routeModes.add(leg.mode);
      }
    }
    final category = routeModes
        .map((mode) => mode == TransitMode.tricycle ? 'Tricycle' : 'Jeepney')
        .join(' + ');

    return base.copyWith(
      id:
          '${base.id}_TODA_${firstTerminal?.todaId ?? 'none'}_'
          '${lastTerminal?.todaId ?? 'none'}_'
          '${firstTerminal?.name ?? 'none'}_${lastTerminal?.name ?? 'none'}',
      legs: legs,
      category: category,
      fareBreakdown: fareBreakdown,
      totalTimeMin:
          base.totalTimeMin -
          removedWalkTime +
          firstFeederTime +
          lastFeederTime +
          addedTransfers * 6,
      transferCount: base.transferCount + addedTransfers,
    );
  }

  Future<List<TripOption>> _terminalHopOptions(
    LatLng from,
    LatLng to,
    double vicinity,
    PassengerFareType passengerType,
  ) async {
    final origins =
        _points
            .map(
              (point) => (
                point: point,
                distance: _distanceBetween(from, point.location),
              ),
            )
            .where((entry) => entry.distance <= originTerminalRadiusMeters)
            .toList()
          ..sort((a, b) => a.distance.compareTo(b.distance));
    final destinations =
        _points
            .map(
              (point) => (
                point: point,
                distance: _distanceBetween(to, point.location),
              ),
            )
            .where((entry) => entry.distance <= vicinity)
            .toList()
          ..sort((a, b) => a.distance.compareTo(b.distance));

    final pairs =
        <({_TodaPoint origin, _TodaPoint destination, double score})>[];
    for (final origin in origins.take(5)) {
      for (final destination in destinations.take(8)) {
        if (origin.point.location == destination.point.location ||
            !_canConnectToda(origin.point.todaId, destination.point.todaId)) {
          continue;
        }
        final hopMeters = _distanceBetween(
          origin.point.location,
          destination.point.location,
        );
        if (hopMeters < _minimumTerminalHopMeters ||
            hopMeters > _maximumTerminalHopMeters) {
          continue;
        }
        pairs.add((
          origin: origin.point,
          destination: destination.point,
          score: origin.distance + destination.distance + hopMeters,
        ));
      }
    }
    pairs.sort((a, b) => a.score.compareTo(b.score));

    final options = <TripOption>[];
    for (final pair in pairs.take(3)) {
      options.add(
        await _buildTerminalHopOption(
          from,
          to,
          pair.origin,
          pair.destination,
          passengerType,
        ),
      );
    }
    return options;
  }

  Future<TripOption> _buildTerminalHopOption(
    LatLng from,
    LatLng to,
    _TodaPoint originTerminal,
    _TodaPoint destinationTerminal,
    PassengerFareType passengerType,
  ) async {
    final legs = <TripLeg>[];
    if (_distanceBetween(from, originTerminal.location) > 5) {
      legs.add(
        await _createTricycleLeg(
          from,
          originTerminal.location,
          originTerminal.location,
          'Origin',
          originTerminal.name,
          originTerminal,
          isFeeder: true,
          feederInstruction:
              'Tricycle Feeder to ${originTerminal.name} terminal',
        ),
      );
    }
    legs.add(
      await _createTricycleLeg(
        originTerminal.location,
        originTerminal.location,
        destinationTerminal.location,
        originTerminal.name,
        destinationTerminal.name,
        originTerminal,
        isFeeder: false,
        feederInstruction:
            'Tricycle between ${originTerminal.todaId.toUpperCase()} TODA '
            'terminals',
      ),
    );
    if (_distanceBetween(destinationTerminal.location, to) > 5) {
      legs.add(
        await _createTricycleLeg(
          destinationTerminal.location,
          destinationTerminal.location,
          to,
          destinationTerminal.name,
          'Destination',
          destinationTerminal,
          isFeeder: true,
          feederInstruction:
              'Tricycle Feeder from ${destinationTerminal.name} to your '
              'destination',
        ),
      );
    }

    final totalFare = legs.fold<int>(0, (total, leg) => total + leg.fare);
    final totalTime = legs.fold<int>(
      0,
      (total, leg) => total + leg.estimatedTimeMin,
    );
    final description = legs
        .map((leg) => '${leg.todaId}:${leg.fromName}:${leg.toName}')
        .join('_');
    return TripOption(
      id: 'TODA_HOP_$description',
      legs: legs,
      category: 'Tricycle only',
      fareBreakdown: FareBreakdown(
        totalFare: totalFare,
        regularTotalFare: totalFare,
        discountedTotalFare: totalFare,
        passengerType: passengerType,
        jeepneyLegFares: const [],
      ),
      totalTimeMin: totalTime,
      transferCount: legs.isEmpty ? 0 : legs.length - 1,
    );
  }

  Future<TripLeg> _createTricycleLeg(
    LatLng from,
    LatLng via,
    LatLng to,
    String fromName,
    String toName,
    _TodaPoint terminal, {
    required bool isFeeder,
    required String feederInstruction,
  }) async {
    final first = await _tricycleSegment(from, via, terminal.todaId);
    final second = await _tricycleSegment(via, to, terminal.todaId);
    final distanceMeters = first.distanceMeters + second.distanceMeters;
    final mappedPath = first.isMappedRoute && second.isMappedRoute
        ? _joinPaths(first.path, second.path)
        : const <LatLng>[];
    final isMappedRoute =
        (first.distanceMeters < 1 || first.isMappedRoute) &&
        (second.distanceMeters < 1 || second.isMappedRoute) &&
        mappedPath.length >= 2;
    final estimated = first.isEstimated || second.isEstimated;
    final distanceKm = distanceMeters / 1000;
    final minutes = (distanceMeters / (20 * 1000 / 60)).round();
    final fare = _calculateTricycleFare(distanceKm);
    final routeDescription = isMappedRoute
        ? 'Mapped TODA route'
        : estimated
        ? 'Estimated street distance (1.3× detour; no mapped tricycle route)'
        : 'Street-network distance; no mapped tricycle route shown';
    return TripLeg(
      mode: TransitMode.tricycle,
      fromName: fromName,
      toName: toName,
      instruction: '$feederInstruction. $routeDescription.',
      path: mappedPath,
      distanceKm: distanceKm,
      estimatedTimeMin: minutes,
      fare: fare,
      todaId: terminal.todaId,
      fareAvailable: true,
      isEstimatedStreetPath: estimated,
      isTricycleFeeder: isFeeder,
      isMappedRoute: isMappedRoute,
    );
  }

  Future<_TricycleSegment> _tricycleSegment(
    LatLng from,
    LatLng to,
    String todaId,
  ) async {
    final directMeters = _distanceBetween(from, to);
    if (directMeters < 1) {
      return _TricycleSegment(
        distanceMeters: directMeters,
        path: const [],
        isMappedRoute: false,
        isEstimated: false,
      );
    }

    final mapped = _mappedTricycleSegment(from, to, todaId);
    if (mapped != null) return mapped;

    final streetRoute = await _walkingRouteService.route(from, to);
    return _TricycleSegment(
      distanceMeters: streetRoute.distanceMeters,
      path: const [],
      isMappedRoute: false,
      isEstimated: streetRoute.isEstimatedStreetPath,
    );
  }

  _TricycleSegment? _mappedTricycleSegment(
    LatLng from,
    LatLng to,
    String todaId,
  ) {
    _TricycleSegment? closest;
    for (final line in _lines.where((line) => line.todaId == todaId)) {
      final start = RouteGeometry.projectOntoRoute(from, line.path);
      final end = RouteGeometry.projectOntoRoute(to, line.path);
      if (start == null ||
          end == null ||
          start.distanceMeters > _mappedRouteSnapMeters ||
          end.distanceMeters > _mappedRouteSnapMeters) {
        continue;
      }
      final path = start.routePosition <= end.routePosition
          ? RouteGeometry.slice(
              line.path,
              start.routePosition,
              end.routePosition,
            )
          : RouteGeometry.slice(
              line.path,
              end.routePosition,
              start.routePosition,
            ).reversed.toList();
      if (path.length < 2) continue;
      final candidate = _TricycleSegment(
        distanceMeters: RouteGeometry.measure(path),
        path: path,
        isMappedRoute: true,
        isEstimated: false,
      );
      if (closest == null ||
          candidate.distanceMeters < closest.distanceMeters) {
        closest = candidate;
      }
    }
    return closest;
  }

  List<LatLng> _joinPaths(List<LatLng> first, List<LatLng> second) {
    if (first.isEmpty) return second;
    if (second.isEmpty) return first;
    return [...first, ...second.skip(first.last == second.first ? 1 : 0)];
  }

  int _calculateTricycleFare(double distanceKm) {
    final succeedingKm = math.max(0, distanceKm - tricycleBaseDistanceKm);
    return (tricycleBaseFare + succeedingKm * tricycleSucceedingRatePerKm)
        .round();
  }

  bool _canConnectToda(String first, String second) {
    return first.toLowerCase() == second.toLowerCase() ||
        _allowedTodaPairs.contains(_pairKey(first, second));
  }

  static String _pairKey(String first, String second) {
    final pair = [first.toLowerCase(), second.toLowerCase()]..sort();
    return '${pair[0]}|${pair[1]}';
  }

  int _originWalkIndex(TripOption option, int rideIndex) {
    if (rideIndex <= 0) return -1;
    for (var i = 0; i < rideIndex; i++) {
      final leg = option.legs[i];
      if (leg.mode == TransitMode.walk && leg.fromName == 'Origin') return i;
    }
    return -1;
  }

  int _destinationWalkIndex(TripOption option, int rideIndex) {
    if (rideIndex < 0) return -1;
    for (var i = rideIndex + 1; i < option.legs.length; i++) {
      final leg = option.legs[i];
      if (leg.mode == TransitMode.walk && leg.toName == 'Destination') {
        return i;
      }
    }
    return -1;
  }

  double _distanceToLeg(LatLng point, TripLeg leg) {
    final path = leg.routePath ?? leg.path;
    if (path.length < 2) return double.infinity;
    return RouteGeometry.projectOntoRoute(point, path)?.distanceMeters ??
        double.infinity;
  }

  double _distanceBetween(LatLng first, LatLng second) {
    return const Distance().as(LengthUnit.Meter, first, second);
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
      final signature = _optionSignature(option);
      if (signatures.add(signature)) result.add(option);
    }
    return result;
  }

  List<TripOption> _selectOptions(List<TripOption> options) {
    final selected = <TripOption>[];
    final signatures = <String>{};

    for (var topology = 0; topology < 4; topology++) {
      TripOption? best;
      for (final option in options) {
        final hasJeepney = option.legs.any(
          (leg) => leg.mode == TransitMode.jeepney,
        );
        final hasTricycle = option.legs.any(
          (leg) => leg.mode == TransitMode.tricycle,
        );
        final feederCount = option.legs
            .where((leg) => leg.mode == TransitMode.tricycle)
            .length;
        final matches = switch (topology) {
          0 => hasJeepney && feederCount >= 2,
          1 => hasJeepney && hasTricycle,
          2 => hasTricycle && !hasJeepney,
          _ => hasJeepney && !hasTricycle,
        };
        if (matches) {
          best = option;
          break;
        }
      }
      if (best != null && signatures.add(_optionSignature(best))) {
        selected.add(best);
      }
    }
    selected.sort(_compare);

    for (final option in options) {
      if (selected.length == 4) break;
      final signature = _optionSignature(option);
      if (signatures.add(signature)) selected.add(option);
    }
    return selected.take(4).toList();
  }

  String _optionSignature(TripOption option) => option.legs
      .map(
        (leg) =>
            '${leg.mode}:${leg.fromName}:${leg.toName}:${leg.routeId ?? ''}',
      )
      .join('|');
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

class _TodaLine {
  final String todaId;
  final List<LatLng> path;

  const _TodaLine({required this.todaId, required this.path});
}

class _TodaConnection {
  final String todaId;
  final String pointName;
  final String jeepneyRouteId;

  const _TodaConnection({
    required this.todaId,
    required this.pointName,
    required this.jeepneyRouteId,
  });

  factory _TodaConnection.fromJson(Map<String, dynamic> json) {
    return _TodaConnection(
      todaId: json['toda_id'] as String,
      pointName: json['point_name'] as String,
      jeepneyRouteId: json['jeepney_route_id'] as String,
    );
  }
}

class _TricycleSegment {
  final double distanceMeters;
  final List<LatLng> path;
  final bool isMappedRoute;
  final bool isEstimated;

  const _TricycleSegment({
    required this.distanceMeters,
    required this.path,
    required this.isMappedRoute,
    required this.isEstimated,
  });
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
