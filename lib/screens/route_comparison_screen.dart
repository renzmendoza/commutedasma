import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';
import '../services/jeepney_fare_calculator.dart';
import '../services/route_geometry.dart';
import '../services/toda_feeder_service.dart';
import '../widgets/route_result_card.dart';
import 'navigation_screen.dart';

class RouteComparisonScreen extends StatefulWidget {
  final LatLng fromPoint;
  final LatLng toPoint;
  final String fromName;
  final String toName;
  final List<TripOption> options;
  final List<TodaSuggestion> todaSuggestions;

  const RouteComparisonScreen({
    super.key,
    required this.fromPoint,
    required this.toPoint,
    required this.fromName,
    required this.toName,
    required this.options,
    this.todaSuggestions = const [],
  });

  @override
  State<RouteComparisonScreen> createState() => _RouteComparisonScreenState();
}

class _RouteComparisonScreenState extends State<RouteComparisonScreen> {
  late MapController _mapController;
  late TripOption _selectedOption;
  String _activeFilter = 'Fastest';
  PassengerFareType _passengerType = PassengerFareType.regular;
  TodaSuggestion? _selectedTodaSuggestion;

  List<TodaSuggestion> get _uniqueTodaSuggestions {
    final suggestionsByLocation = <String, TodaSuggestion>{};
    for (final suggestion in widget.todaSuggestions) {
      final locationKey =
          '${suggestion.location.latitude.toStringAsFixed(6)},'
          '${suggestion.location.longitude.toStringAsFixed(6)}';
      suggestionsByLocation.putIfAbsent(locationKey, () => suggestion);
    }
    return suggestionsByLocation.values.toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    if (widget.options.isNotEmpty) {
      _selectedOption = widget.options.first;
    } else {
      _selectedOption = TripOption(
        id: 'NO_ROUTE',
        legs: const [],
        category: 'No jeepney route found',
        fareBreakdown: FareBreakdown(
          totalFare: 0,
          regularTotalFare: 0,
          discountedTotalFare: 0,
          passengerType: PassengerFareType.regular,
          jeepneyLegFares: const [],
        ),
        totalTimeMin: 0,
        transferCount: 0,
      );
    }
  }

  TripOption _withPassengerType(TripOption option) {
    final fares = option.legs
        .where((leg) => leg.mode == TransitMode.jeepney)
        .map(
          (leg) => JeepneyFareCalculator.calculateFare(
            leg.distanceKm,
            passengerType: _passengerType,
            isModern: leg.isModern,
          ),
        )
        .toList();
    final totalFare = fares.fold<int>(0, (sum, fare) => sum + fare);
    return option.copyWith(
      legs: option.legs
          .map(
            (leg) => leg.mode == TransitMode.jeepney
                ? leg.copyWith(
                    fare: JeepneyFareCalculator.calculateFare(
                      leg.distanceKm,
                      passengerType: _passengerType,
                      isModern: leg.isModern,
                    ),
                  )
                : leg,
          )
          .toList(),
      fareBreakdown: FareBreakdown(
        totalFare: totalFare,
        regularTotalFare: option.fareBreakdown.regularTotalFare,
        discountedTotalFare: option.fareBreakdown.discountedTotalFare,
        passengerType: _passengerType,
        jeepneyLegFares: fares,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedOption = _withPassengerType(_selectedOption);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Choose your route',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.star_border_rounded, color: Colors.black),
            onPressed: widget.options.isEmpty
                ? null
                : () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Route saved to favorites!'),
                      ),
                    );
                  },
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Origin/Dest Banner
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F9F8),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.near_me_rounded,
                      color: Color(0xFF006C3B),
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.fromName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            widget.toName,
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_rounded, color: Colors.grey),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: PassengerFareType.values.map((type) {
                      final label = switch (type) {
                        PassengerFareType.regular => 'Regular',
                        PassengerFareType.student => 'Student',
                        PassengerFareType.senior => 'Senior',
                        PassengerFareType.pwd => 'PWD',
                      };
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _passengerType == type,
                          onSelected: (selected) {
                            if (!selected) return;
                            setState(() {
                              _passengerType = type;
                              _selectedOption = _withPassengerType(
                                _selectedOption,
                              );
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),

              // Mini Map View
              SizedBox(
                height: 160,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: widget.fromPoint,
                        initialZoom: 13.5,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.commutedasma.app.v1',
                        ),
                        PolylineLayer(
                          polylines: selectedOption.legs.map((s) {
                            return Polyline(
                              points: RouteGeometry.densify(s.path),
                              color: s.mode == TransitMode.walk
                                  ? s.isEstimatedStreetPath
                                        ? Colors.grey
                                        : Colors.blue.shade600
                                  : s.mode == TransitMode.tricycle
                                  ? Colors.orange
                                  : const Color(0xFF006C3B),
                              strokeWidth: 4.5,
                              pattern: s.mode == TransitMode.walk
                                  ? StrokePattern.dashed(
                                      segments: const [10, 8],
                                    )
                                  : const StrokePattern.solid(),
                            );
                          }).toList(),
                        ),
                        MarkerLayer(
                          markers: [
                            for (final suggestion in _uniqueTodaSuggestions)
                              Marker(
                                point: suggestion.location,
                                width: 44,
                                height: 44,
                                child: GestureDetector(
                                  onTap: () {
                                    setState(
                                      () =>
                                          _selectedTodaSuggestion = suggestion,
                                    );
                                  },
                                  child: Tooltip(
                                    message:
                                        '${suggestion.name} - ${suggestion.pointName}',
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: suggestion.verified
                                            ? Colors.orange
                                            : Colors.orange.shade200,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.local_taxi,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            for (final leg in selectedOption.legs)
                              if (leg.mode == TransitMode.jeepney &&
                                  leg.paraPoint != null)
                                Marker(
                                  point: leg.paraPoint!,
                                  width: 42,
                                  height: 42,
                                  child: const Tooltip(
                                    message: 'Para / alight here',
                                    child: Icon(
                                      Icons.flag_circle,
                                      color: Colors.deepOrange,
                                      size: 34,
                                    ),
                                  ),
                                ),
                            Marker(
                              point: widget.fromPoint,
                              width: 30,
                              height: 30,
                              child: const Icon(
                                Icons.location_on,
                                color: Color(0xFF006C3B),
                                size: 30,
                              ),
                            ),
                            Marker(
                              point: widget.toPoint,
                              width: 30,
                              height: 30,
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.red,
                                size: 30,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (_selectedTodaSuggestion != null)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          elevation: 4,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.local_taxi,
                                  color: Colors.deepOrange,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${_selectedTodaSuggestion!.name} - ${_selectedTodaSuggestion!.pointName}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                      Text(
                                        '${_selectedTodaSuggestion!.role} • '
                                        '${_selectedTodaSuggestion!.distanceMeters.round()} m from selected location',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      Text(
                                        _selectedTodaSuggestion!.verified
                                            ? 'Verified transfer'
                                            : 'Pending connection verification',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color:
                                              _selectedTodaSuggestion!.verified
                                              ? Colors.green.shade700
                                              : Colors.orange.shade800,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    setState(
                                      () => _selectedTodaSuggestion = null,
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Filter Chips (Fastest, Cheapest, Alternatives)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: ['Fastest', 'Cheapest', 'Alternatives'].map((
                    filter,
                  ) {
                    final bool isActive = _activeFilter == filter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: ChoiceChip(
                        label: Text(filter),
                        selected: isActive,
                        selectedColor: const Color(0xFFE8F5E9),
                        labelStyle: TextStyle(
                          color: isActive
                              ? const Color(0xFF006C3B)
                              : Colors.black87,
                          fontWeight: isActive
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        onSelected: (selected) {
                          if (selected) setState(() => _activeFilter = filter);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),

              // Route List
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: widget.options.isEmpty
                      ? 2
                      : widget.options.length + 1,
                  itemBuilder: (context, index) {
                    if (widget.options.isEmpty && index == 0) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              Icons.directions_bus_outlined,
                              size: 48,
                              color: Colors.grey,
                            ),
                            SizedBox(height: 12),
                            Text(
                              'No reachable jeepney route found',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Try another nearby boarding or destination point.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey),
                            ),
                          ],
                        ),
                      );
                    }
                    if (widget.options.isEmpty
                        ? index == 1
                        : index == widget.options.length) {
                      return const Padding(
                        padding: EdgeInsets.fromLTRB(20, 8, 20, 100),
                        child: Text(
                          'Fares are rounded to whole pesos for practical cash estimation and may vary slightly in actual transit.',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      );
                    }
                    final opt = widget.options[index];
                    final displayOption = _withPassengerType(opt);
                    return RouteResultCard(
                      option: displayOption,
                      isSelected: _selectedOption.id == opt.id,
                      onSelect: () {
                        setState(() {
                          _selectedOption = opt;
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          ),

          // Sticky Bottom Start Navigation Button
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => NavigationScreen(
                      option: selectedOption,
                      fromName: widget.fromName,
                      toName: widget.toName,
                      fromPoint: widget.fromPoint,
                      toPoint: widget.toPoint,
                    ),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006C3B),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 4,
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.navigation_rounded),
                  SizedBox(width: 8),
                  Text(
                    'Start navigation',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
