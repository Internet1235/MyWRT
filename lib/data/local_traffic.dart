import 'dart:async';
import 'dart:convert';

import 'models.dart';
import 'prefs_store.dart';

/// Only count bytes observed during continuous polling of the same WAN.
class LocalTraffic {
  LocalTraffic(this.prefs, this.profileId) {
    try {
      final saved = asMap(
        jsonDecode(prefs.getString(key(profileId), fallback: '{}')),
      );
      for (final entry in saved.entries) {
        final hours = asList(entry.value);
        if (hours.length == 24) {
          _days[entry.key] = hours.map(ByteTotals.fromPair).toList();
        }
      }
    } on FormatException {
      // A bad local cache must not prevent login.
    }
  }

  final PrefsStore prefs;
  final String profileId;
  static String key(String id) => 'nativeTraffic_$id';
  final _days = <String, List<ByteTotals>>{};
  SnapshotResponse? _previous;
  TrafficStats stats = const TrafficStats();
  RatePair? rate;

  void sample(SnapshotResponse snapshot, int interval) {
    final prev = _previous;
    if (prev != null &&
        prev.time == snapshot.time &&
        prev.wan.device == snapshot.wan.device) {
      return;
    }
    _previous = snapshot;
    rate = null;
    final now = DateTime.fromMillisecondsSinceEpoch(snapshot.time * 1000);
    final dates = [
      for (var i = 6; i >= 0; i--)
        DateTime(
          now.year,
          now.month,
          now.day - i,
        ).toIso8601String().substring(0, 10),
    ];
    _days.removeWhere((day, _) => !dates.contains(day));
    final hours = _days.putIfAbsent(
      dates.last,
      () => List.filled(24, ByteTotals.zero),
    );
    if (prev != null &&
        prev.wan.up &&
        snapshot.wan.up &&
        prev.wan.device == snapshot.wan.device &&
        prev.wan.name == snapshot.wan.name &&
        snapshot.uptime >= prev.uptime &&
        prev.wans.firstOrNull?.counters != null &&
        snapshot.wans.firstOrNull?.counters != null) {
      final seconds = snapshot.time - prev.time;
      final rx = snapshot.counters.rx - prev.counters.rx;
      final tx = snapshot.counters.tx - prev.counters.tx;
      if (seconds > 0 && seconds <= interval * 3 && rx >= 0 && tx >= 0) {
        rate = RatePair(rx: rx / seconds, tx: tx / seconds);
        final base = hours[now.hour];
        hours[now.hour] = ByteTotals(rx: base.rx + rx, tx: base.tx + tx);
        if (rx + tx > 0) {
          unawaited(
            prefs.setString(
              key(profileId),
              jsonEncode({
                for (final entry in _days.entries)
                  entry.key: [
                    for (final h in entry.value) [h.rx, h.tx],
                  ],
              }),
            ),
          );
        }
      }
    }
    stats = TrafficStats(
      dates: dates,
      currentHour: now.hour,
      hourly: List.of(hours),
      daily: [
        for (final day in dates)
          _days[day]?.fold<ByteTotals>(
                ByteTotals.zero,
                (a, b) => ByteTotals(rx: a.rx + b.rx, tx: a.tx + b.tx),
              ) ??
              ByteTotals.zero,
      ],
    );
  }
}
