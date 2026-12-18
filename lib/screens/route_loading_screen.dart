import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/trip_models.dart';
import '../services/routing_service.dart';
import 'route_comparison_screen.dart';

class RouteLoadingScreen extends StatefulWidget {
  final LatLng fromPoint;
  final LatLng toPoint;
  final String fromName;
  final String toName;

  const RouteLoadingScreen({
    super.key,
    required this.fromPoint,
    required this.toPoint,
    required this.fromName,
    required this.toName,
  });

  @override
  State<RouteLoadingScreen> createState() => _RouteLoadingScreenState();
}

class _RouteLoadingScreenState extends State<RouteLoadingScreen> {
  final RoutingService _routingService = RoutingService();

  @override
  void initState() {
    super.initState();
    _fetchRoutes();
  }

  Future<void> _fetchRoutes() async {
    await _routingService.init();
    final options = await _routingService.findRoutes(
      widget.fromPoint,
      widget.toPoint,
      passengerType: PassengerFareType.regular,
    );
    final suggestions = await _routingService.suggestTodaTerminals(
      widget.fromPoint,
      widget.toPoint,
    );

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => RouteComparisonScreen(
            fromPoint: widget.fromPoint,
            toPoint: widget.toPoint,
            fromName: widget.fromName,
            toName: widget.toName,
            options: options,
            todaSuggestions: suggestions,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Logo header
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF006C3B),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.directions_bus,
                      color: Colors.amber,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 8),
                  RichText(
                    text: const TextSpan(
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                      children: [
                        TextSpan(
                          text: 'Commute',
                          style: TextStyle(color: Colors.black),
                        ),
                        TextSpan(
                          text: 'Dasma',
                          style: TextStyle(color: Color(0xFF006C3B)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 48),
              // Map preview box
              Container(
                width: 280,
                height: 200,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F8F5),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(0xFF006C3B).withValues(alpha: 0.2),
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.map_rounded,
                    size: 100,
                    color: Color(0xFF006C3B),
                  ),
                ),
              ),
              const SizedBox(height: 40),
              const SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(
                  color: Color(0xFF006C3B),
                  strokeWidth: 4,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Finding best routes...',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF102A1D),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${widget.fromName}  ➔  ${widget.toName}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: Colors.grey,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
