import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

import 'models/transit_models.dart';
import 'models/trip_models.dart';
import 'services/routing_service.dart';
import 'widgets/route_result_card.dart';

import 'screens/places_screen.dart';
import 'screens/saved_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/select_on_map_screen.dart';
import 'screens/route_loading_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentNavIndex = 0;
  final MapController _mapController = MapController();
  final TextEditingController _fromController = TextEditingController();
  final TextEditingController _toController = TextEditingController();
  final FocusNode _fromFocus = FocusNode();
  final FocusNode _toFocus = FocusNode();

  LatLng? _fromLatLng;
  LatLng? _toLatLng;
  bool _isSelectingFrom = true;
  List<dynamic> _searchResults = [];
  Timer? _debounce;
  final RoutingService _routingService = RoutingService();
  final List<TripOption> _commuteOptions = [];
  TripOption? _selectedOption;
  bool _showResults = false;
  bool _showTodaTerminalMarkers = false;
  bool _isLoading = false;
  List<TransitStop> _todaStops = [];

  List<TransitStop> get _visibleTodaStops {
    final from = _fromLatLng;
    final to = _toLatLng;
    if (!_showTodaTerminalMarkers || from == null || to == null) {
      return const [];
    }

    final visible = <TransitStop>[];
    final seenLocations = <String>{};
    for (final stop in _todaStops) {
      final originDistance = const Distance().as(
        LengthUnit.Meter,
        from,
        stop.location,
      );
      final destinationDistance = const Distance().as(
        LengthUnit.Meter,
        to,
        stop.location,
      );
      if (originDistance > 500 && destinationDistance > 1200) continue;
      if (originDistance <= 35 || destinationDistance <= 35) continue;

      final locationKey =
          '${stop.location.latitude.toStringAsFixed(6)},'
          '${stop.location.longitude.toStringAsFixed(6)}';
      if (seenLocations.add(locationKey)) visible.add(stop);
    }
    return visible;
  }

  @override
  void initState() {
    super.initState();
    _routingService.init();
    _loadTodaStops();
    _fromFocus.addListener(() {
      if (_fromFocus.hasFocus) {
        setState(() {
          _isSelectingFrom = true;
          _searchResults = [];
        });
      }
    });
    _toFocus.addListener(() {
      if (_toFocus.hasFocus) {
        setState(() {
          _isSelectingFrom = false;
          _searchResults = [];
        });
      }
    });

    _fromController.addListener(_onSearchChanged);
    _toController.addListener(_onSearchChanged);
  }

  Future<void> _loadTodaStops() async {
    const fileNames = [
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
    final stops = <TransitStop>[];

    for (final fileName in fileNames) {
      try {
        final content = await rootBundle.loadString(
          'assets/toda_terminal_points/$fileName',
        );
        final data = json.decode(content) as Map<String, dynamic>;
        final features = data['features'] as List<dynamic>? ?? const [];

        for (final feature in features) {
          if (feature is! Map<String, dynamic>) continue;
          final properties = feature['properties'];
          final geometry = feature['geometry'];
          if (properties is! Map<String, dynamic> ||
              geometry is! Map<String, dynamic>) {
            continue;
          }

          final coordinates = geometry['coordinates'];
          final name = properties['name'];
          if (coordinates is! List ||
              coordinates.length < 2 ||
              name is! String ||
              geometry['type'] != 'Point') {
            continue;
          }

          final longitude = (coordinates[0] as num).toDouble();
          final latitude = (coordinates[1] as num).toDouble();
          final organization = fileName.replaceAll('_TODA.geojson', '');
          stops.add(
            TransitStop(
              id: 'toda_${organization.toLowerCase()}_${stops.length}',
              name: name,
              location: LatLng(latitude, longitude),
              description: '$organization TODA',
            ),
          );
        }
      } catch (error) {
        debugPrint('Unable to load TODA GeoJSON "$fileName": $error');
      }
    }

    if (mounted) {
      setState(() => _todaStops = stops);
    }
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _fromFocus.dispose();
    _toFocus.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    if (_showTodaTerminalMarkers) {
      setState(() => _showTodaTerminalMarkers = false);
    }

    // Determine which focus node to check based on selection state
    final activeFocusNode = _isSelectingFrom ? _fromFocus : _toFocus;

    // IMPORTANT: Only search if the field is actually focused by the user.
    // This prevents searches from triggering when we programmatically set the text
    // during a selection or map pin.
    if (!activeFocusNode.hasFocus) {
      if (_searchResults.isNotEmpty) {
        setState(() => _searchResults = []);
      }
      return;
    }

    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      final query = _isSelectingFrom
          ? _fromController.text
          : _toController.text;
      if (query.length > 2) {
        _searchPlaces(query);
      } else {
        setState(() => _searchResults = []);
      }
    });
  }

  Future<void> _searchPlaces(String query) async {
    setState(() => _isLoading = true);
    try {
      final response = await http.get(
        Uri.parse(
          'https://nominatim.openstreetmap.org/search?q=$query,Dasmariñas&format=json&addressdetails=1&limit=5',
        ),
        headers: {'User-Agent': 'CommuteDasmaApp/1.0'},
      );
      if (response.statusCode == 200) {
        setState(() {
          _searchResults = json.decode(response.body);
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _reverseGeocode(LatLng latLng) async {
    try {
      final response = await http.get(
        Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=${latLng.latitude}&lon=${latLng.longitude}',
        ),
        headers: {'User-Agent': 'CommuteDasmaApp/1.0'},
      );
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final address = data['display_name'] as String;
        // Clean up address (take first 2 parts)
        final shortAddress = address.split(',').take(2).join(',');

        setState(() {
          if (_isSelectingFrom) {
            _fromController.text = shortAddress;
          } else {
            _toController.text = shortAddress;
          }
        });
      }
    } catch (e) {
      debugPrint("Error reverse geocoding: $e");
    }
  }

  void _onMapTap(LatLng latLng) {
    setState(() {
      if (_isSelectingFrom) {
        _fromLatLng = latLng;
        _fromController.text = 'Pinning...';
      } else {
        _toLatLng = latLng;
        _toController.text = 'Pinning...';
      }
      _searchResults = [];
      _showTodaTerminalMarkers = false;
    });
    _reverseGeocode(latLng);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _selectResult(dynamic result) {
    final lat = double.parse(result['lat']);
    final lon = double.parse(result['lon']);
    final point = LatLng(lat, lon);
    final name = result['display_name'].split(',').first;

    setState(() {
      if (_isSelectingFrom) {
        _fromLatLng = point;
        _fromController.text = name;
      } else {
        _toLatLng = point;
        _toController.text = name;
      }
      _searchResults = [];
      _selectedOption = null;
      _showResults = false;
      _showTodaTerminalMarkers = false;
    });

    _mapController.move(point, 15.0);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Location services are disabled.')),
      );
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permissions are denied')),
        );
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Location permissions are permanently denied'),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      Position position = await Geolocator.getCurrentPosition();
      final point = LatLng(position.latitude, position.longitude);

      setState(() {
        _fromLatLng = point;
        _fromController.text = 'My Current Location';
        _isLoading = false;
        _showResults = false;
        _showTodaTerminalMarkers = false;
      });

      _mapController.move(point, 15.0);
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _findCommute() async {
    if (_fromLatLng == null || _toLatLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select both From and To locations'),
        ),
      );
      return;
    }

    setState(() => _showTodaTerminalMarkers = true);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => RouteLoadingScreen(
          fromPoint: _fromLatLng!,
          toPoint: _toLatLng!,
          fromName: _fromController.text.isEmpty
              ? 'From Location'
              : _fromController.text,
          toName: _toController.text.isEmpty
              ? 'Destination'
              : _toController.text,
        ),
      ),
    );
    if (mounted) {
      setState(() => _showTodaTerminalMarkers = false);
    }
  }

  void _openSelectOnMap(bool isFrom) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SelectOnMapScreen(
          isSelectingFrom: isFrom,
          initialCenter: isFrom
              ? (_fromLatLng ?? const LatLng(14.3294, 120.9368))
              : (_toLatLng ?? const LatLng(14.3294, 120.9368)),
        ),
      ),
    );

    if (result != null && result is Map) {
      setState(() {
        if (isFrom) {
          _fromLatLng = result['point'];
          _fromController.text = result['name'];
        } else {
          _toLatLng = result['point'];
          _toController.text = result['name'];
        }
        _showTodaTerminalMarkers = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_currentNavIndex == 1) return const PlacesScreen();
    if (_currentNavIndex == 2) return const SavedScreen();
    if (_currentNavIndex == 3) return const ProfileScreen();

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // 1. Map Layer
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: const LatLng(14.3294, 120.9368),
              initialZoom: 14.5,
              onTap: (tapPosition, latLng) => _onMapTap(latLng),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.commutedasma.app.v1',
              ),
              if (_selectedOption != null)
                PolylineLayer(
                  polylines: _selectedOption!.legs
                      .where(
                        (segment) =>
                            segment.path.length >= 2 &&
                            (segment.mode != TransitMode.tricycle ||
                                segment.isMappedRoute),
                      )
                      .map((segment) {
                        return Polyline(
                          points: segment.path,
                          color: _getModeColor(segment.mode),
                          strokeWidth: 5,
                          pattern: segment.mode == TransitMode.walk
                              ? StrokePattern.dashed(segments: const [10, 8])
                              : const StrokePattern.solid(),
                        );
                      })
                      .toList(),
                ),
              MarkerLayer(
                markers: [
                  ..._visibleTodaStops.map(
                    (stop) => Marker(
                      point: stop.location,
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: '${stop.description}: ${stop.name}',
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.orange,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.25),
                                blurRadius: 4,
                              ),
                            ],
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
                  if (_fromLatLng != null)
                    Marker(
                      point: _fromLatLng!,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.green,
                        size: 40,
                      ),
                    ),
                  if (_toLatLng != null)
                    Marker(
                      point: _toLatLng!,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.red,
                        size: 40,
                      ),
                    ),
                  // Current Location
                  Marker(
                    point: const LatLng(14.3294, 120.9368),
                    width: 100,
                    height: 100,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.1),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Text(
                            'You are here',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        CustomPaint(
                          size: const Size(10, 5),
                          painter: TrianglePainter(),
                        ),
                        const SizedBox(height: 2),
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.blue.withValues(alpha: 0.2),
                                shape: BoxShape.circle,
                              ),
                            ),
                            Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: Colors.blue,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          // 2. Custom App Bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.white,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Icon(Icons.menu, color: Colors.black87, size: 28),
                      RichText(
                        text: TextSpan(
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Roboto',
                          ),
                          children: [
                            const TextSpan(
                              text: 'Commute',
                              style: TextStyle(color: Colors.black87),
                            ),
                            TextSpan(
                              text: 'Dasma',
                              style: TextStyle(color: Colors.green.shade600),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.notifications_none_outlined,
                        color: Colors.black87,
                        size: 28,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 3. Search Card & Results
          Positioned(
            top: 100,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 60, 16),
                        child: Column(
                          children: [
                            _buildSearchInput(
                              controller: _fromController,
                              focusNode: _fromFocus,
                              icon: Icons.circle,
                              iconColor: const Color(0xFF006C3B),
                              label: 'From',
                              hint: 'Current Location',
                              actionIcon: Icons.map_rounded,
                              isLast: false,
                              isActive: _isSelectingFrom,
                              onActionTap: () => _openSelectOnMap(true),
                            ),
                            const SizedBox(height: 8),
                            _buildSearchInput(
                              controller: _toController,
                              focusNode: _toFocus,
                              icon: Icons.location_on,
                              iconColor: Colors.red.shade700,
                              label: 'To',
                              hint: 'Where are you going?',
                              actionIcon: Icons.map_rounded,
                              isLast: true,
                              isActive: !_isSelectingFrom,
                              onActionTap: () => _openSelectOnMap(false),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.grey.shade200),
                            ),
                            child: const Icon(
                              Icons.swap_vert,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Search Results Overlay
                if (_searchResults.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxHeight: 250),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: _searchResults.length,
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final result = _searchResults[index];
                        return ListTile(
                          leading: const Icon(
                            Icons.location_on,
                            color: Colors.grey,
                          ),
                          title: Text(
                            result['display_name'].split(',').first,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            result['display_name'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () => _selectResult(result),
                        );
                      },
                    ),
                  ),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: LinearProgressIndicator(),
                  ),
              ],
            ),
          ),

          // 4. Find Commute Button
          if (!_showResults)
            Positioned(
              bottom: 30,
              left: 16,
              right: 16,
              child: ElevatedButton(
                onPressed: _findCommute,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B8043),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 4,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.directions_bus),
                    SizedBox(width: 10),
                    Text(
                      'Find Commute',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 5. Route Results Draggable Sheet
          if (_showResults)
            DraggableScrollableSheet(
              initialChildSize: 0.4,
              minChildSize: 0.2,
              maxChildSize: 0.8,
              builder: (context, scrollController) {
                return Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ListView(
                    controller: scrollController,
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 12),
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Route Results',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Multiple commute options found',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ],
                            ),
                            IconButton(
                              onPressed: () =>
                                  setState(() {
                                    _showResults = false;
                                    _showTodaTerminalMarkers = false;
                                  }),
                              icon: const Icon(Icons.close),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.grey[100],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      ..._commuteOptions.map(
                        (option) => RouteResultCard(
                          option: option,
                          isSelected: _selectedOption?.id == option.id,
                          onSelect: () {
                            setState(() {
                              _selectedOption = option;
                              if (option.legs.isNotEmpty) {
                                final allPoints = option.legs
                                    .expand((s) => s.path)
                                    .toList();
                                if (allPoints.isNotEmpty) {
                                  _mapController.move(allPoints.first, 14.5);
                                }
                              }
                            });
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 16,
                              color: Colors.grey[600],
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Fares are estimated. Actual fare may vary.',
                                style: TextStyle(
                                  color: Colors.grey[600],
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {},
                              child: const Text('Learn more'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: const Color(0xFF006C3B),
        unselectedItemColor: Colors.grey.shade500,
        currentIndex: _currentNavIndex,
        onTap: (index) {
          setState(() {
            _currentNavIndex = index;
          });
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.map_outlined),
            activeIcon: Icon(Icons.map),
            label: 'Map',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.location_on_outlined),
            activeIcon: Icon(Icons.location_on),
            label: 'Places',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.bookmark_outline),
            activeIcon: Icon(Icons.bookmark),
            label: 'Saved',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Color _getModeColor(TransitMode mode) {
    switch (mode) {
      case TransitMode.walk:
        return Colors.grey;
      case TransitMode.jeepney:
        return Colors.blue;
      case TransitMode.tricycle:
        return Colors.orange;
      case TransitMode.bus:
        return Colors.deepPurple;
      case TransitMode.uvExpress:
        return Colors.teal;
    }
  }

  Widget _buildSearchInput({
    required TextEditingController controller,
    required FocusNode focusNode,
    required IconData icon,
    required Color iconColor,
    required String label,
    String? hint,
    required IconData actionIcon,
    required bool isLast,
    required bool isActive,
    VoidCallback? onActionTap,
  }) {
    return Row(
      children: [
        Column(
          children: [
            Icon(icon, color: isActive ? iconColor : Colors.grey, size: 18),
            if (!isLast)
              Container(width: 2, height: 25, color: Colors.grey.shade300),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: isActive ? Colors.black87 : Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextField(
                controller: controller,
                focusNode: focusNode,
                style: TextStyle(
                  fontSize: 14,
                  color: isActive ? Colors.black87 : Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(
                    fontSize: 14,
                    color: Colors.grey,
                    fontWeight: FontWeight.normal,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  border: InputBorder.none,
                ),
              ),
            ],
          ),
        ),
        GestureDetector(
          onTap: onActionTap,
          child: Icon(
            actionIcon,
            color: isActive ? Colors.black87 : Colors.grey,
            size: 20,
          ),
        ),
      ],
    );
  }
}

class TrianglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    var paint = Paint()..color = Colors.white;
    var path = ui.Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width / 2, size.height);
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
