import 'package:latlong2/latlong.dart';

import '../models/trip_models.dart';
import 'jeepney_routing_service.dart';
import 'toda_feeder_service.dart';

class RoutingService {
  final JeepneyRoutingService _jeepneyRoutingService = JeepneyRoutingService();
  final TodaFeederService _todaFeederService = TodaFeederService();

  Future<void> init() async {
    await _jeepneyRoutingService.init();
  }

  Future<List<TripOption>> findRoutes(
    LatLng from,
    LatLng to, {
    PassengerFareType passengerType = PassengerFareType.regular,
    double? destinationMaxVicinityMeters,
  }) async {
    await init();
    final jeepneyOptions = await _jeepneyRoutingService.findJeepneyRoutes(
      from,
      to,
      passengerType: passengerType,
    );
    return _todaFeederService.addFeeders(
      from,
      to,
      jeepneyOptions,
      destinationMaxVicinityMeters: destinationMaxVicinityMeters,
    );
  }

  Future<List<TodaSuggestion>> suggestTodaTerminals(
    LatLng from,
    LatLng to,
  ) async {
    await init();
    final jeepneyOptions = await _jeepneyRoutingService.findJeepneyRoutes(
      from,
      to,
    );
    return _todaFeederService.suggestTerminals(from, to, jeepneyOptions);
  }
}
