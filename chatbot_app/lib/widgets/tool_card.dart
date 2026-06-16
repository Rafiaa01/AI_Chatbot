import 'package:flutter/material.dart';
import '../models/message_model.dart';

class ToolCard extends StatelessWidget {
  final ToolResult result;
  const ToolCard({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final color = result.color;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxWidth: 320),
      decoration: BoxDecoration(
        color: color.withAlpha(18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: color.withAlpha(28),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(result.icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(result.label,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
                const SizedBox(width: 6),
                Icon(result.success ? Icons.check_circle : Icons.error_outline,
                    size: 14, color: result.success ? Colors.green : Colors.red),
              ],
            ),
          ),
          // Content
          Padding(
            padding: const EdgeInsets.all(12),
            child: _buildContent(context, color),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, Color color) {
    switch (result.type) {
      case ToolType.calculator:
        return _CalcDisplay(result: result, color: color);
      case ToolType.weather:
        return _WeatherDisplay(result: result);
      case ToolType.currency:
        return _CurrencyDisplay(result: result, color: color);
      case ToolType.datetime:
        return _DateTimeDisplay(result: result);
      default:
        return Text(result.display,
            style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w500));
    }
  }
}

// ─── Calculator display ───────────────────────────────────────────────────────

class _CalcDisplay extends StatelessWidget {
  final ToolResult result;
  final Color color;
  const _CalcDisplay({required this.result, required this.color});

  @override
  Widget build(BuildContext context) {
    final expr = result.data['expression'] ?? '';
    final res = result.data['result'] ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(expr, style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        const SizedBox(height: 4),
        Row(
          children: [
            const Text('= ', style: TextStyle(fontSize: 22, color: Colors.grey)),
            Text(res,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ],
    );
  }
}

// ─── Weather display ──────────────────────────────────────────────────────────

class _WeatherDisplay extends StatelessWidget {
  final ToolResult result;
  const _WeatherDisplay({required this.result});

  @override
  Widget build(BuildContext context) {
    final d = result.data;
    if (!result.success) return Text(result.display, style: const TextStyle(fontSize: 13, color: Colors.red));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(d['city'] ?? '', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('${d['temp_c']}°C', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF2196F3))),
            const SizedBox(width: 8),
            Text('/ ${d['temp_f']}°F', style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
          ],
        ),
        Text(d['condition'] ?? '', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
        const SizedBox(height: 6),
        Row(
          children: [
            _weatherChip(Icons.water_drop_outlined, '${d['humidity']}%', Colors.blue),
            const SizedBox(width: 8),
            _weatherChip(Icons.air, '${d['wind_kmph']} km/h', Colors.teal),
            const SizedBox(width: 8),
            _weatherChip(Icons.thermostat, 'Feels ${d['feels_like_c']}°', Colors.orange),
          ],
        ),
      ],
    );
  }

  Widget _weatherChip(IconData icon, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: color.withAlpha(22), borderRadius: BorderRadius.circular(8)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

// ─── Currency display ─────────────────────────────────────────────────────────

class _CurrencyDisplay extends StatelessWidget {
  final ToolResult result;
  final Color color;
  const _CurrencyDisplay({required this.result, required this.color});

  @override
  Widget build(BuildContext context) {
    if (!result.success) return Text(result.display, style: const TextStyle(fontSize: 13, color: Colors.red));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(result.data['from'] ?? '',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.arrow_forward_rounded, size: 18, color: Colors.grey),
            ),
            Text(result.data['to'] ?? '',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
        const SizedBox(height: 4),
        Text('Rate: ${result.data['rate']?.toStringAsFixed(4) ?? ''}',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
      ],
    );
  }
}

// ─── DateTime display ─────────────────────────────────────────────────────────

class _DateTimeDisplay extends StatelessWidget {
  final ToolResult result;
  const _DateTimeDisplay({required this.result});

  @override
  Widget build(BuildContext context) {
    final d = result.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(d['weekday'] ?? '', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
        Text(d['formatted'] ?? '',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFFFF9800))),
        const SizedBox(height: 4),
        Row(
          children: [
            const Icon(Icons.schedule, size: 14, color: Colors.grey),
            const SizedBox(width: 4),
            Text(d['time'] ?? '',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            Text(d['utc'] ?? '', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ],
        ),
      ],
    );
  }
}
