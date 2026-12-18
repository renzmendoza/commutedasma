import 'dart:convert';

import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/services/toda_feeder_service.dart';
import 'package:commutedasma/services/walking_route_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'empty TODA connection configuration preserves jeepney-only options',
    () async {
      final service = TodaFeederService(assetBundle: _TestAssetBundle());
      final jeepneyOption = TripOption(
        id: 'jeepney-only',
        legs: [
          TripLeg(
            mode: TransitMode.jeepney,
            fromName: 'Boarding point',
            toName: 'Alighting point',
            instruction: 'Ride',
            path: const [LatLng(14.32, 120.95), LatLng(14.31, 120.96)],
            distanceKm: 2,
            estimatedTimeMin: 8,
            fare: 14,
            routeId: 'TEST_ROUTE',
          ),
        ],
        category: 'Direct Jeepney',
        fareBreakdown: const FareBreakdown(
          totalFare: 14,
          regularTotalFare: 14,
          discountedTotalFare: 12,
          passengerType: PassengerFareType.regular,
          jeepneyLegFares: [14],
        ),
        totalTimeMin: 8,
        transferCount: 0,
      );

      final options = await service.addFeeders(
        const LatLng(14.32, 120.95),
        const LatLng(14.31, 120.96),
        [jeepneyOption],
      );

      expect(options, hasLength(1));
      expect(options.single.category, 'Direct Jeepney');
      expect(
        options.single.legs.every((leg) => leg.mode == TransitMode.jeepney),
        isTrue,
      );
    },
  );

  test(
    'suggestions are ranked near jeepney routes and remain pending',
    () async {
      final service = TodaFeederService(assetBundle: _TestAssetBundle());
      final jeepneyOption = TripOption(
        id: 'jeepney-only',
        legs: [
          TripLeg(
            mode: TransitMode.jeepney,
            fromName: 'Boarding point',
            toName: 'Alighting point',
            instruction: 'Ride',
            path: const [
              LatLng(14.320055, 120.986305),
              LatLng(14.322219, 120.984578),
            ],
            distanceKm: 2,
            estimatedTimeMin: 8,
            fare: 14,
            routeId: 'TEST_ROUTE',
          ),
        ],
        category: 'Direct Jeepney',
        fareBreakdown: const FareBreakdown(
          totalFare: 14,
          regularTotalFare: 14,
          discountedTotalFare: 12,
          passengerType: PassengerFareType.regular,
          jeepneyLegFares: [14],
        ),
        totalTimeMin: 8,
        transferCount: 0,
      );

      final suggestions = await service.suggestTerminals(
        const LatLng(14.320055, 120.986305),
        const LatLng(14.322219, 120.984578),
        [jeepneyOption],
      );

      expect(suggestions, isNotEmpty);
      expect(suggestions.every((suggestion) => !suggestion.verified), isTrue);
      expect(
        suggestions.every(
          (suggestion) => suggestion.jeepneyDistanceMeters <= 1000,
        ),
        isTrue,
      );
    },
  );

  test(
    'same-TODA terminal hops use mapped terminal points and estimated fares',
    () async {
      final service = TodaFeederService(
        walkingRouteService: WalkingRouteService(
          client: MockClient(
            (_) async => http.Response('router unavailable', 503),
          ),
          endpoint: Uri.parse('https://router.example'),
        ),
        assetBundle: _TestAssetBundle(),
      );
      const originTerminal = LatLng(14.323039, 120.970901);
      const destinationTerminal = LatLng(14.324699, 120.967955);

      final options = await service.addFeeders(
        originTerminal,
        destinationTerminal,
        const [],
      );
      final directHop = options.firstWhere(
        (option) =>
            option.legs.length == 1 &&
            option.legs.single.mode == TransitMode.tricycle,
      );
      final directDistance = const Distance().as(
        LengthUnit.Meter,
        originTerminal,
        destinationTerminal,
      );

      expect(directHop.legs.single.todaId, 'aca');
      expect(directHop.legs.single.isTricycleFeeder, isFalse);
      expect(directHop.legs.single.isEstimatedStreetPath, isTrue);
      expect(directHop.legs.single.path, isEmpty);
      expect(
        directHop.legs.single.distanceKm,
        closeTo(directDistance * 1.3 / 1000, 0.001),
      );
      expect(directHop.totalFare, directHop.legs.single.fare);
      expect(directHop.legs.single.fare, 20);
    },
  );

  test('adds first- and last-mile feeder legs around a jeepney ride', () async {
    final service = TodaFeederService(
      walkingRouteService: WalkingRouteService(
        client: MockClient((request) async {
          final coordinates = request.url.path.split('/').last.split(';').map((
            coordinate,
          ) {
            final values = coordinate.split(',');
            return [double.parse(values[0]), double.parse(values[1])];
          }).toList();
          final start = LatLng(coordinates.first[1], coordinates.first[0]);
          final end = LatLng(coordinates.last[1], coordinates.last[0]);
          final meters = const Distance().as(LengthUnit.Meter, start, end);
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': meters * 1.1,
                  'duration': meters,
                  'geometry': {'coordinates': coordinates},
                },
              ],
            }),
            200,
          );
        }),
        endpoint: Uri.parse('https://router.example'),
      ),
      assetBundle: _TestAssetBundle(),
    );
    const origin = LatLng(14.32125, 120.970901);
    const boarding = LatLng(14.323039, 120.970901);
    const alighting = LatLng(14.324699, 120.967955);
    const destination = LatLng(14.328, 120.967955);
    final baseOption = TripOption(
      id: 'jeepney-only',
      legs: [
        const TripLeg(
          mode: TransitMode.walk,
          fromName: 'Origin',
          toName: 'Jeepney boarding point',
          instruction: 'Walk to boarding point',
          path: [origin, boarding],
          distanceKm: 0.6,
          estimatedTimeMin: 8,
          fare: 0,
        ),
        const TripLeg(
          mode: TransitMode.jeepney,
          fromName: 'Boarding point near origin',
          toName: 'Alighting point near destination',
          instruction: 'Ride jeepney',
          path: [boarding, alighting],
          distanceKm: 2,
          estimatedTimeMin: 8,
          fare: 14,
          routeId: 'TEST_ROUTE',
          placard: 'Test route',
          routePath: [boarding, alighting],
          paraPoint: alighting,
          boardingPosition: 0,
          alightingPosition: 1,
        ),
        const TripLeg(
          mode: TransitMode.walk,
          fromName: 'Alighting point near destination',
          toName: 'Destination',
          instruction: 'Walk to destination',
          path: [alighting, destination],
          distanceKm: 0.6,
          estimatedTimeMin: 8,
          fare: 0,
        ),
      ],
      category: 'Direct Jeepney',
      fareBreakdown: const FareBreakdown(
        totalFare: 14,
        regularTotalFare: 14,
        discountedTotalFare: 12,
        passengerType: PassengerFareType.regular,
        jeepneyLegFares: [14],
      ),
      totalTimeMin: 24,
      transferCount: 0,
    );

    final options = await service.addFeeders(origin, destination, [baseOption]);
    final integrated = options.firstWhere(
      (option) =>
          option.legs.where((leg) => leg.mode == TransitMode.tricycle).length ==
              2 &&
          option.legs.any((leg) => leg.mode == TransitMode.jeepney),
    );
    final tricycleLegs = integrated.legs
        .where((leg) => leg.mode == TransitMode.tricycle)
        .toList();

    expect(integrated.category, 'Tricycle + Jeepney + Tricycle');
    expect(integrated.legs.first.mode, TransitMode.tricycle);
    expect(integrated.legs.last.mode, TransitMode.tricycle);
    expect(tricycleLegs.every((leg) => leg.isTricycleFeeder), isTrue);
    expect(tricycleLegs.every((leg) => leg.path.isEmpty), isTrue);
    expect(integrated.totalFare, 54);
    expect(
      integrated.totalDistanceKm,
      closeTo(
        integrated.legs.fold(0.0, (total, leg) => total + leg.distanceKm),
        0.001,
      ),
    );
  });

  test('does not make a terminal hop across unrelated TODAs', () async {
    final service = TodaFeederService(
      walkingRouteService: WalkingRouteService(
        client: MockClient(
          (_) async => http.Response('router unavailable', 503),
        ),
        endpoint: Uri.parse('https://router.example'),
      ),
      assetBundle: _TestAssetBundle(),
    );

    final options = await service.addFeeders(
      const LatLng(14.323039, 120.970901),
      const LatLng(14.323329, 120.954144),
      const [],
    );

    expect(options, isEmpty);
  });
}

class _TestAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final content = switch (key) {
      'assets/data/dasma_transit_data.json' =>
        '''
        {
          "tricycle_feeder": {
            "terminal_snap_radius_meters": 350,
            "origin_terminal_radius_meters": 500,
            "residential_vicinity_meters": 1200,
            "connections": [],
            "allowed_toda_pairs": []
          },
          "fare_rules": {
            "tricycle": {
              "base_fare": 20,
              "base_distance": 1,
              "per_km": 5
            }
          }
        }
      ''',
      'assets/toda_terminal_points/ACA_TODA.geojson' =>
        '''
        {
          "type": "FeatureCollection",
          "features": [
            {
              "type": "Feature",
              "properties": {"name": "Terminal_ACA"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.970901, 14.323039]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "Burol 3"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.967955, 14.324699]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "School Dropoff"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.971356, 14.322238]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "Tierra Verde"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.972381, 14.321571]
              }
            }
          ]
        }
      ''',
      'assets/toda_terminal_points/BM_TODA.geojson' =>
        '''
        {
          "type": "FeatureCollection",
          "features": [
            {
              "type": "Feature",
              "properties": {"name": "Terminal BM_TODA"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.954144, 14.323329]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "To Chesterville"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.950003, 14.32759]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "Isabel Dropoff"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.948584, 14.326593]
              }
            }
          ]
        }
      ''',
      'assets/toda_terminal_points/MCDP_TODA.geojson' =>
        '''
        {
          "type": "FeatureCollection",
          "features": [
            {
              "type": "Feature",
              "properties": {"name": "MCDP Terminal"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.986305, 14.320055]
              }
            },
            {
              "type": "Feature",
              "properties": {"name": "Pintong Gubat Drop-off"},
              "geometry": {
                "type": "Point",
                "coordinates": [120.984578, 14.322219]
              }
            }
          ]
        }
      ''',
      _ => '{"type":"FeatureCollection","features":[]}',
    };
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(content)));
  }
}
