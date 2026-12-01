import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analysis/af_triggers.dart';
import '../recording/recorder.dart';

/// Przypomnienie „zrób EKG”: inna aplikacja (Rytm Snu – nieregularny rytm z opaski, Forma – ostrzeżenie w treningu, Kreska – kliknięte
/// zdarzenie AFIB) zgłosiła możliwy napad, a od tej chwili nie ma zapisu EKG. Pliki przychodzą przez Koofr.
class EkgPrompt {
  /// Jak długo po sygnale ma sens przypominać (napad mógł już minąć).
  static const window = Duration(hours: 6);
  static const _lastKey = 'ekgPromptLast';

  /// Najnowszy sygnał z innych aplikacji: (czas, skąd).
  static (DateTime, String)? latestSignal(Iterable<String> files) {
    (DateTime, String)? best;
    void take(DateTime t, String src) {
      if (best == null || t.isAfter(best!.$1)) best = (t, src);
    }

    for (final text in files) {
      final k = parseKreskaTracker(text);
      if (k != null) {
        if (isAfTrackerName(k.name)) {
          for (final s in k.sessions) {
            take(s.$1, 'Kreska: ${k.name}');
          }
        }
        continue;
      }
      try {
        final j = jsonDecode(text);
        if (j is! Map || j['format'] != 'wymiana-zdarzen') continue;
        final label = switch (j['source']) {
          'rytm-snu-rytm' => 'Rytm Snu: nieregularny rytm',
          'forma-rytm' => 'Forma: ostrzeżenie o rytmie w treningu',
          _ => null,
        };
        if (label == null) continue;
        for (final e in (j['events'] as List? ?? const [])) {
          if (e is Map && e['type'] == 'af' && e['start'] is num) {
            take(DateTime.fromMillisecondsSinceEpoch((e['start'] as num).toInt()), label);
          }
        }
      } catch (_) {}
    }
    return best;
  }

  /// Sygnał, na który warto zareagować: świeży i bez zapisu EKG po nim.
  static Future<(DateTime, String)?> pending({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final root = await Recorder.recordingsRoot();
    final ex = await exchangeDir(root.parent);
    final texts = <String>[];
    await for (final f in ex.list()) {
      if (f is File && f.path.endsWith('.json')) {
        try {
          texts.add(await f.readAsString());
        } catch (_) {}
      }
    }
    final s = latestSignal(texts);
    if (s == null || t.difference(s.$1) > window || s.$1.isAfter(t.add(const Duration(minutes: 5)))) return null;
    for (final d in root.listSync().whereType<Directory>()) {
      if (d.statSync().modified.isAfter(s.$1)) return null; // już nagrano EKG po sygnale
    }
    return s;
  }

  /// Wołane po pobraniu plików z Koofr (także w tle): powiadomienie raz na sygnał.
  static Future<void> notifyIfNeeded() async {
    try {
      final s = await pending();
      if (s == null) return;
      final prefs = await SharedPreferences.getInstance();
      if ((prefs.getInt(_lastKey) ?? 0) >= s.$1.millisecondsSinceEpoch) return;
      await prefs.setInt(_lastKey, s.$1.millisecondsSinceEpoch);
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await plugin.show(
        id: 7001,
        title: 'Zrób EKG',
        body: '${s.$2} o ${_hm(s.$1)} – załóż opaskę i otwórz „Sprawdź rytm” (30 s).',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('ekg_prompt', 'Przypomnienia o EKG',
              channelDescription: 'Gdy inna aplikacja zgłosi możliwy napad, a nie ma zapisu EKG'),
        ),
      );
    } catch (e) {
      debugPrint('Przypomnienie o EKG: $e');
    }
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// Karta na Monitorze: „Rytm Snu zgłosił nieregularny rytm o 3:12 – zrób EKG”.
class EkgPromptBanner extends StatefulWidget {
  final VoidCallback onCheck;
  const EkgPromptBanner({super.key, required this.onCheck});
  @override
  State<EkgPromptBanner> createState() => _EkgPromptBannerState();
}

class _EkgPromptBannerState extends State<EkgPromptBanner> {
  (DateTime, String)? s;
  bool hidden = false;

  @override
  void initState() {
    super.initState();
    EkgPrompt.pending().then((v) {
      if (mounted) setState(() => s = v);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final v = s;
    if (v == null || hidden) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${v.$2} o ${EkgPrompt._hm(v.$1)}', style: TextStyle(fontWeight: FontWeight.w700, color: cs.onErrorContainer)),
          Text('Od tej chwili nie ma zapisu EKG. Krótki zapis potwierdzi, czy to migotanie.',
              style: TextStyle(color: cs.onErrorContainer, fontSize: 13)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => setState(() => hidden = true), child: const Text('Ukryj')),
            FilledButton.icon(
                onPressed: widget.onCheck, icon: const Icon(Icons.monitor_heart_outlined), label: const Text('Sprawdź rytm')),
          ]),
        ]),
      ),
    );
  }
}
