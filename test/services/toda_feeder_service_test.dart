import 'package:commutedasma/models/transit_models.dart';
import 'package:commutedasma/models/trip_models.dart';
import 'package:commutedasma/services/toda_feeder_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'empty TODA connection configuration preserves jeepney-only options',
    () async {
      final service = TodaFeederService();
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
      final service = TodaFeederService();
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
}
