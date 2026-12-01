import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:polar_ecg/alarms/ekg_prompt.dart';
import 'package:polar_ecg/analysis/af_episodes.dart';
import 'package:polar_ecg/report/pdf_report.dart';

AfEpisode ep(DateTime s, int min) => AfEpisode(
    recording: 'r', start: s, end: s.add(Duration(minutes: min)), startSample: 0, endSample: 0,
    hrMean: 118, hrMax: 142, contextSec: 300, actBefore: 5, hrBefore: 62);

void main() {
  final now = DateTime(2026, 12, 1, 12);
  final rows = [
    for (var d = 1; d <= 40; d += 3)
      {
        'started': now.subtract(Duration(days: d, hours: 10)).toIso8601String(),
        'analyzed_s': 8 * 3600,
        'af_episodes': [if (d % 2 == 1) ep(now.subtract(Duration(days: d, hours: 8)), 20 + d).toJson()],
      },
  ];

  test('raport dla kardiologa – 1 strona PDF', () async {
    final fonts = (File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync(), File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync());
    final pdf = await buildCardioReport(rows: rows, fontData: fonts, now: now);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
    expect(RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length, 1);
    final d = cardioDiary(rows, now.subtract(const Duration(days: 90)));
    expect(d.episodes.length, 7);
    expect(d.countPattern('rest'), greaterThan(0));
  });

  test('sygnał z Rytmu Snu i Kreski – najnowszy', () {
    final rs = jsonEncode({
      'format': 'wymiana-zdarzen',
      'source': 'rytm-snu-rytm',
      'events': [
        {'type': 'af', 'start': DateTime(2026, 12, 1, 3, 12).millisecondsSinceEpoch},
      ],
    });
    final kr = jsonEncode({
      'format': 'wymiana-zdarzen',
      'source': 'kreska',
      'kind': 'tracker',
      'counter': 'AFIB',
      'events': [
        {'start': DateTime(2026, 11, 30, 20).millisecondsSinceEpoch},
      ],
    });
    final s = EkgPrompt.latestSignal([kr, rs])!;
    expect(s.$1, DateTime(2026, 12, 1, 3, 12));
    expect(s.$2, contains('Rytm Snu'));
  });
}
