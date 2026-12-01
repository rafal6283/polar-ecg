part of 'pdf_report.dart';

/// Raport dla kardiologa (1 strona): napady AF z [days] dni ze wszystkich zapisów – liczba, obciążenie,
/// najdłuższy, tętno w AF, okoliczności, pora, miesiące, leki z Dziennika i tabela ostatnich napadów.
/// [rows] – podsumowania zapisów (summary.json).
Future<Uint8List> buildCardioReport({
  required List<Map<String, dynamic>> rows,
  Journal? journal,
  List<HrvMeasurement> hrv = const [],
  ReportPerson person = const ReportPerson(),
  (Uint8List regular, Uint8List bold)? fontData,
  int days = 90,
  DateTime? now,
}) async {
  final fonts = fontData != null
      ? (pw.Font.ttf(ByteData.sublistView(fontData.$1)), pw.Font.ttf(ByteData.sublistView(fontData.$2)))
      : await _loadFonts();
  String tx(String s) => fonts == null ? _ascii(s) : s;
  final doc = pw.Document(
    theme: fonts == null ? null : pw.ThemeData.withFont(base: fonts.$1, bold: fonts.$2),
    title: 'Raport dla kardiologa',
  );
  final to = now ?? DateTime.now();
  final from = to.subtract(Duration(days: days));
  final d = cardioDiary(rows, from);
  String two(int v) => v.toString().padLeft(2, '0');
  String date(DateTime t) => '${two(t.day)}.${two(t.month)}.${t.year}';
  String clock(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
  String num0(num? v, [int k = 0]) => v == null ? '–' : v.toStringAsFixed(k).replaceAll('.', ',');
  String dur(double sec) {
    if (sec < 60) return '${sec.round()} s';
    final m = (sec / 60).round();
    return m < 60 ? '$m min' : '${m ~/ 60} h ${two(m % 60)} min';
  }

  final eps = [...d.episodes]..sort((a, b) => b.start.compareTo(a.start));
  final rest = d.countPattern('rest'), ex = d.countPattern('exertion');
  final hours = d.onsetHours;
  String partOfDay() {
    final parts = [('noc 0–6', 0, 6), ('rano 6–12', 6, 12), ('popołudnie 12–18', 12, 18), ('wieczór 18–24', 18, 24)];
    final n = [for (final p in parts) hours.sublist(p.$2, p.$3).fold(0, (a, b) => a + b)];
    final tot = n.fold(0, (a, b) => a + b);
    if (tot == 0) return '–';
    final i = n.indexOf(n.reduce(max));
    return '${parts[i].$1} (${n[i]} z $tot)';
  }

  final months = <String, (int, double)>{};
  for (final e in d.episodes) {
    final k = '${two(e.start.month)}.${e.start.year}';
    final (c, s) = months[k] ?? (0, 0.0);
    months[k] = (c + 1, s + e.end.difference(e.start).inMilliseconds / 1000);
  }
  final hrv30 = hrv.where((h) => h.time.isAfter(to.subtract(const Duration(days: 30)))).toList();
  final small = const pw.TextStyle(fontSize: 8, color: _grey);

  pw.Widget section(String title) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 10, bottom: 5),
        padding: const pw.EdgeInsets.only(bottom: 2),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 0.8))),
        child: pw.Text(tx(title).toUpperCase(),
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _navy, letterSpacing: 0.8)),
      );
  pw.Widget tile(String label, String value) => pw.Container(
        width: 125,
        padding: const pw.EdgeInsets.all(6),
        decoration: const pw.BoxDecoration(color: _navyLight, borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(tx(label), style: small),
          pw.SizedBox(height: 2),
          pw.Text(tx(value), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        ]),
      );

  final meds = journal?.meds ?? const <MedDef>[];
  const maxRows = 18;
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 24),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(tx('Napadowe migotanie przedsionków – podsumowanie dla lekarza'),
          style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _navy)),
      pw.SizedBox(height: 3),
      pw.Text(
          tx([
            if (person.name.isNotEmpty) person.name,
            if (person.age != null) '${person.age} lat',
            if (person.sex.isNotEmpty) person.sex,
            'okres ${date(from)} – ${date(to)} ($days dni)',
          ].join(' · ')),
          style: const pw.TextStyle(fontSize: 9.5)),
      section('Najważniejsze'),
      pw.Wrap(spacing: 6, runSpacing: 6, children: [
        tile('Czas monitorowania EKG', dur(d.monitoredSec)),
        tile('Napady AF', '${d.episodes.length}'),
        tile('Obciążenie AF', d.burdenPct == null ? '–' : '${num0(d.burdenPct, 1)}%'),
        tile('Łączny czas w AF', dur(d.afSec)),
        tile('Najdłuższy napad',
            d.longest == null ? '–' : '${dur(d.longest!.end.difference(d.longest!.start).inMilliseconds / 1000)}'),
        tile('Tętno w AF (śr. / maks.)', '${num0(d.hrInAf)} / ${num0(d.hrMaxInAf)} /min'),
        tile('W spoczynku / przy wysiłku', '$rest / $ex'),
        tile('Najczęstsza pora', partOfDay()),
      ]),
      if (d.episodes.isNotEmpty) ...[
        pw.SizedBox(height: 4),
        pw.Text(
            tx('Przed napadem (5 min): pobudzenia nadkomorowe lub ich serie w ${d.withSBefore} z '
                '${d.episodes.where((e) => !e.fromStart).length} napadów z dostępnym zapisem.'),
            style: const pw.TextStyle(fontSize: 9)),
      ],
      if (months.isNotEmpty) ...[
        section('Miesiące'),
        pw.Text(
            tx([for (final e in months.entries) '${e.key}: ${e.value.$1} napad${e.value.$1 == 1 ? '' : 'y'}, ${dur(e.value.$2)}']
                .join('   ·   ')),
            style: const pw.TextStyle(fontSize: 9)),
      ],
      section('Leki (z Dziennika)'),
      meds.isEmpty
          ? pw.Text(tx('Nie wpisano leków.'), style: small)
          : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              for (final m in meds)
                pw.Text(
                    tx('• ${m.name}${m.dose.isNotEmpty ? ' ${m.dose}' : ''} – ${m.cls.label}'
                        '${m.onDemand ? ' – doraźnie przy napadzie' : ''}'),
                    style: const pw.TextStyle(fontSize: 9)),
            ]),
      if (hrv30.isNotEmpty) ...[
        section('Poranne HRV (30 dni)'),
        pw.Text(
            tx('${hrv30.length} pomiarów · RMSSD średnio ${num0(hrv30.map((h) => h.rmssd).reduce((a, b) => a + b) / hrv30.length)} ms'
                ' · tętno spoczynkowe ${num0(hrv30.map((h) => h.hr).reduce((a, b) => a + b) / hrv30.length)} /min'),
            style: const pw.TextStyle(fontSize: 9)),
      ],
      section(eps.length > maxRows ? 'Ostatnie napady ($maxRows z ${eps.length})' : 'Napady'),
      if (eps.isEmpty)
        pw.Text(tx('W tym okresie nie wykryto napadów AF.'), style: small)
      else
        pw.TableHelper.fromTextArray(
          headers: [for (final h in ['Data', 'Początek', 'Czas', 'Tętno śr./maks.', 'Okoliczności', 'Potw.']) tx(h)],
          data: [
            for (final e in eps.take(maxRows))
              [
                date(e.start),
                e.fromStart ? tx('≤ ${clock(e.start)}') : clock(e.start),
                dur(e.end.difference(e.start).inMilliseconds / 1000) + (e.toEnd ? '+' : ''),
                '${num0(e.hrMean)} / ${num0(e.hrMax)}',
                tx(switch (e.pattern) { 'rest' => 'spoczynek', 'exertion' => 'wysiłek', _ => '–' }),
                e.confirmed ? tx('tak') : '',
              ],
          ],
          headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _navy),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          oddRowDecoration: const pw.BoxDecoration(color: _navyLight),
        ),
      pw.Spacer(),
      pw.Text(
          tx('Zapis z opaski Polar H10 (1 odprowadzenie), analiza automatyczna w aplikacji Polar EKG – użytek własny, '
              'nie jest wyrobem medycznym. „≤” – napad trwał już na początku zapisu, „+” – jeszcze na końcu. '
              'Obciążenie AF liczone tylko z czasu nagrywania.'),
          style: small),
    ]),
  ));
  return doc.save();
}

/// Napady AF z podsumowań zapisów rozpoczętych po [since].
AfDiary cardioDiary(List<Map<String, dynamic>> rows, DateTime since) => AfDiary.build([
      for (final r in rows)
        if (DateTime.parse(r['started'] as String).isAfter(since))
          (
            started: DateTime.parse(r['started'] as String),
            seconds: ((r['analyzed_s'] ?? r['duration_s'] ?? 0) as num).toDouble(),
            episodes: [for (final e in (r['af_episodes'] as List? ?? const [])) AfEpisode.fromJson(e as Map<String, dynamic>)],
          ),
    ]);
