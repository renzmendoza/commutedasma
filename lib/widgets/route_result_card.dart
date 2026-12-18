import 'package:flutter/material.dart';

import '../models/transit_models.dart';
import '../models/trip_models.dart';

class RouteResultCard extends StatelessWidget {
  final TripOption option;
  final bool isSelected;
  final VoidCallback onSelect;

  const RouteResultCard({
    super.key,
    required this.option,
    this.isSelected = false,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFE8F5E9) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? const Color(0xFF1B8043) : Colors.grey.shade300,
          width: isSelected ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _categoryBadge(option.category),
              Text(
                '₱${option.totalFare}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1B8043),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${option.totalTimeMin} min  •  ${option.transferCount} transfer${option.transferCount == 1 ? '' : 's'}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            'Walk ${option.totalWalkingMeters.round()} m total',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          Text(
            'Estimated total distance ${option.totalDistanceKm.toStringAsFixed(1)} km',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          if (option.alternativePlacards.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Also valid: ${option.alternativePlacards.join(', ')}',
              style: const TextStyle(
                color: Color(0xFF006C3B),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Divider(height: 20),
          for (var i = 0; i < option.legs.length; i++) ...[
            if (i > 0 &&
                option.legs[i].mode == TransitMode.jeepney &&
                option.legs
                    .take(i)
                    .where((leg) => leg.mode == TransitMode.jeepney)
                    .isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.swap_horiz, size: 18, color: Color(0xFF006C3B)),
                    SizedBox(width: 6),
                    Text(
                      'Transfer to another jeepney',
                      style: TextStyle(
                        color: Color(0xFF006C3B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            _legTile(option.legs[i]),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onSelect,
              style: ElevatedButton.styleFrom(
                backgroundColor: isSelected
                    ? const Color(0xFF1B8043)
                    : Colors.white,
                foregroundColor: isSelected
                    ? Colors.white
                    : const Color(0xFF1B8043),
                side: const BorderSide(color: Color(0xFF1B8043)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(isSelected ? 'Selected' : 'Select Route'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legTile(TripLeg leg) {
    if (leg.mode == TransitMode.walk) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.directions_walk, size: 20, color: Colors.grey),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                leg.instruction,
                style: const TextStyle(color: Colors.black87),
              ),
            ),
          ],
        ),
      );
    }

    if (leg.mode == TransitMode.tricycle) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.orange.shade700),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.local_taxi,
                  size: 18,
                  color: Colors.deepOrange,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${leg.isTricycleFeeder ? 'Tricycle Feeder' : 'Tricycle'}'
                    '${leg.todaId == null ? '' : ' · ${leg.todaId!.toUpperCase()} TODA'}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  leg.fareAvailable ? '₱${leg.fare}' : 'Fare not available',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text('${leg.fromName} → ${leg.toName}'),
            const SizedBox(height: 3),
            Text(
              '${leg.distanceKm.toStringAsFixed(1)} km  •  ${leg.estimatedTimeMin} min',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 3),
            Text(
              leg.isMappedRoute
                  ? 'Mapped TODA route'
                  : leg.isEstimatedStreetPath
                  ? 'Estimated distance using a 1.3× detour; no mapped tricycle route'
                  : 'Street-network distance; no tricycle route polyline shown',
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
            const SizedBox(height: 3),
            Text(
              leg.instruction,
              style: const TextStyle(fontSize: 12, color: Colors.black87),
            ),
          ],
        ),
      );
    }

    final routeDescription = [
      if (leg.origin != null && leg.destination != null)
        '${leg.origin} → ${leg.destination}',
      if (leg.via != null && leg.via!.isNotEmpty) 'via ${leg.via}',
      if (leg.bound != null) leg.bound!,
    ].join(' • ');

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.shade700),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.directions_bus, size: 18, color: Colors.black87),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  leg.placard ?? 'Jeepney',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '₱${leg.fare}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          if (routeDescription.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              routeDescription,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
          const SizedBox(height: 5),
          Text('${leg.fromName} → ${leg.toName}'),
          if (leg.paraLabel != null) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                const Icon(
                  Icons.flag_rounded,
                  size: 16,
                  color: Colors.deepOrange,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    leg.paraLabel!,
                    style: const TextStyle(
                      color: Colors.deepOrange,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 3),
          Text(
            '${leg.distanceKm.toStringAsFixed(1)} km  •  ${leg.estimatedTimeMin} min${leg.isModern ? '  •  Modern jeepney' : ''}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _categoryBadge(String category) {
    final color = category.toLowerCase().contains('direct')
        ? Colors.green
        : category.toLowerCase().contains('transfer')
        ? Colors.blue
        : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        category,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }
}
