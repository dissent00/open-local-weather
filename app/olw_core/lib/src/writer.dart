/// The writer: the prompt, the audit and the composition — upstream
/// `writer.py`, ROADMAP item 191 step (b). The Python side carries the
/// reasoning; this is the same text from the same values, pinned by
/// `writer_prompt.json`, `sections_to_ask.json`, `audit_section.json`,
/// `compose_write_up.json` and `model_display_name.json`.
library;

import 'brief.dart';
import 'floor.dart' show confidenceHeading, discussionHeading, extendedHeading, severeHeading, synopticHeading, todayHeading;
import 'models.dart' show fahrenheitFigure, inchesFigure, knotsFigure;
import 'outlook.dart' show modelShortNames;
import 'phrasing.dart';
import 'py_text.dart';
import 'rounding.dart';
import 'tiles.dart' show kmhPerKnot;

/// What the Gulf timeline's legs are joined by — mirrors `TIMELINE_JOIN`.
const timelineJoin = ', then ';

/// Word caps per section, near the record's 90th percentile — see writer.py.
/// Today is 125 since 2026-10-29: code writes the observed line now.
const Map<String, int> wordCaps = {
  sectionToday: 125,
  sectionExtended: 140,
  sectionSevere: 90,
  sectionSecondary: 95,
  sectionSynoptic: 140,
  sectionConfidence: 200,
};

const Set<String> _readerSections = {sectionToday, sectionExtended, sectionSecondary};
const Set<String> _noModelNameSections = {sectionToday, sectionSecondary};
const List<String> _pipelineWords = [
  'calibrated', 'consensus', 'pre-computed', 'precomputed', 'blend', 'guidance', 'the brief',
];
const _mmPerInch = 25.4;
final List<String> _modelIds = [...modelShortNames.keys, 'kenya_met', 'olw_blend', 'olw_code_blend'];

final RegExp _unitNumber = RegExp(
  r"(?<![\w.])(-?\d[\d,]*(?:\.\d+)?)\s*(°\s?C|°\s?F|km/h|kt\b|mm\b|\bin\b|%|hPa|J/kg)?",
  caseSensitive: false,
);
const Map<String, String> _unitKeys = {
  '°c': 'c', '°f': 'f', 'km/h': 'kmh', 'kt': 'kt', 'mm': 'mm', 'in': 'in', '%': 'pct', 'hpa': 'hpa', 'j/kg': 'jkg',
};

/// The enabled sections that apply today — mirrors `sections_to_ask`.
List<String> sectionsToAsk(List<String> enabled, BriefInputs inputs) => [
      for (final section in briefSections)
        if (enabled.contains(section) &&
            !(section == sectionSevere && (inputs.instability ?? const {})['convective'] != true) &&
            !(section == sectionSecondary && inputs.secondaryName == null))
          section,
    ];

String sectionHeading(String section, {required String? secondaryName}) => switch (section) {
      sectionToday => todayHeading,
      sectionExtended => extendedHeading,
      sectionSevere => severeHeading,
      sectionSecondary => '## ${secondaryName ?? ''} — Conditions for Boaters',
      sectionSynoptic => synopticHeading,
      _ => confidenceHeading,
    };

// --- the prompt ---------------------------------------------------------

/// The system prompt — mirrors `build_writer_prompt` word for word.
String buildWriterPrompt(
  List<String> sections, {
  required String place,
  required String? secondaryName,
  required String? metServiceName,
}) {
  final fields = [for (final s in sections) '"$s"'].join(', ');
  final caps = [for (final s in sections) '$s ${wordCaps[s]} words'].join('; ');
  final met = metServiceName ?? 'the national met service';
  final guides = <String, String>{
    sectionToday: 'TODAY\'S FORECAST ("today"): open on a weather condition or a temperature, never on a time or the '
        'sun. What is still ahead, as the ISSUED line and WINDOWS say; the thunder phrase verbatim where '
        'one is given; the sky in SKY\'s words for those hours; the WIND phrase verbatim; gusts in km/h '
        'as the brief writes them; the UV peak; air quality from the ground '
        'stations where given, the model estimate otherwise. Nothing about what has already happened: '
        'code adds the OBSERVED SO FAR line after your text. Nothing about humidity, feels-like or '
        'visibility: nothing measures them.',
    sectionExtended: 'EXTENDED OUTLOOK ("extended"): the NEXT THREE DAYS phrase verbatim first; the sky in SKY BY '
        'DAY\'s words; the days from DAYS AHEAD, rain as the models\' count ("three of four models wet") '
        'and thunder in the day\'s own word, possible staying possible; the Day+3 and Day+7 calls from '
        'THE CALL; highs as the range when the models spread; the RECORD line where given.',
    sectionSevere: 'SEVERE WEATHER ("severe"): thunder ahead from PEAK CAPE AHEAD, per model, with the hazard any '
        'thunderstorm brings: sudden gusts well above the forecast wind. A warning from the met '
        'service\'s bulletin where it carries one; otherwise none.',
    sectionSecondary: '${(secondaryName ?? 'THE SECONDARY POINT').toUpperCase()} ("secondary"): the wind timeline\'s bearings and figures verbatim, the '
        'peak gust, and the thunderstorm gust hazard where thunder is possible.',
    sectionSynoptic: 'SYNOPTIC OVERVIEW ("synoptic"): the LARGE SCALE statements as given, then the BASIN PRESSURE '
        'line, then the pressure trend from THE CALL. Lower pressure lies toward a direction; never a '
        'centre, a track, a speed of approach or a front.',
    sectionConfidence: 'FORECASTER CONFIDENCE NOTES ("confidence"): what REVIEW and RECORD say about today\'s models, '
        'and where THE CALL\'s figures sit against MODELS TODAY; name a model sitting on the wrong side '
        'of its own record; $met\'s own figures and whether they agree with the call, or that no '
        'bulletin came; DATA SUFFICIENCY in substance. Never how the call weighed the models, and '
        'never the first person.',
  };
  final paragraphs = [for (final s in sections) guides[s]!].join('\n\n');
  return '''You write the daily forecast's prose for $place. Everything you may say is in the brief that follows this message; the figures were decided in code and are already on the page. Write for a reader deciding what to do next.

RETURN JSON with one field per section asked for: $fields. Each field is a short Markdown passage with no heading, since the page adds the headings. Leave a field null rather than pad it. Caps: $caps.

RULES CHECKED IN CODE. A section that breaks one is dropped and the reader gets code's version of it.
1. Every number you write is in the brief, or is one of its figures converted (Celsius to Fahrenheit, km/h to knots, mm to inches) or rounded as the page shows it. Never a figure of your own: no averages, no "around 35", no chance the brief does not give.
2. A phrase marked verbatim is used whole or not at all.
3. Model names as the brief names them, never an id such as gfs_seamless; none at all in today or the secondary point's section.
4. No pipeline words in today, extended or the secondary point's section: calibrated, consensus, pre-computed, blend, guidance, the brief.
5. One value per quantity per section: the call's high is the day's high, said once.
6. The brief's names in capitals (THE CALL, NEXT THREE DAYS, RECORD, REVIEW, DATA SUFFICIENCY and the rest) point you to its blocks: never write a block's name, say what it holds.

$paragraphs

Plain prose in complete sentences: no lists, no emojis, no headings. Temperatures in °C, wind in km/h, rain in mm: the page adds °F, knots and inches itself.''';
}

// --- the audit ----------------------------------------------------------

/// The figures a section may write, by the unit it writes them with —
/// mirrors `allowed_numbers`.
Map<String, Set<double>> allowedNumbers(String brief) {
  final bare = <double>{};
  for (final (value, _) in _figures(brief)) {
    bare.addAll({value, roundLikePython(value, 0), roundLikePython(value, 1)});
  }
  final byUnit = {
    for (final k in ['bare', 'c', 'f', 'kmh', 'kt', 'mm', 'in', 'pct', 'hpa', 'jkg']) k: Set<double>.of(bare),
  };
  for (final value in bare) {
    final f = value * 9 / 5 + 32;
    byUnit['f']!.addAll({roundLikePython(f, 0), roundLikePython(f, 1)});
    final kt = value / kmhPerKnot;
    byUnit['kt']!.addAll({roundLikePython(kt, 0), roundLikePython(kt, 1)});
    final inches = value / _mmPerInch;
    byUnit['in']!.addAll({roundLikePython(inches, 1), roundLikePython(inches, 2)});
  }
  return byUnit;
}

List<(double, String?)> _figures(String text) => [
      for (final m in _unitNumber.allMatches(text))
        if (_value(m.group(1)!) != null) (_value(m.group(1)!)!, _unitKey(m.group(1)!, m.group(2))),
    ];

String? _unitKey(String token, String? unit) {
  if (unit == null) return null;
  final key = _unitKeys[unit.toLowerCase().replaceAll(' ', '')];
  if (key == 'in' && !token.contains('.')) return null;
  return key;
}

double? _value(String token) => double.tryParse(token.replaceAll(',', ''));

/// Why a section is not publishable, or empty when it is — mirrors
/// `audit_section`, defect by defect in the same order.
/// A model's typography the page does not use — mirrors `normalise_prose`
/// (2026-10-12): non-breaking hyphens and narrow spaces to the plain forms.
String normaliseProse(String text) => text
    // A narrow space grouping thousands goes first, so "1\u202f710" reads as
    // the brief's 1710 rather than 1 and 710 — see writer.py.
    .replaceAll(RegExp(r'(?<=[0-9])\u202f(?=[0-9]{3}(?![0-9]))'), '')
    .replaceAll('\u2010', '-')
    .replaceAll('\u2011', '-')
    .replaceAll('\u2012', '-')
    .replaceAll('\u2212', '-')
    .replaceAll('\u00a0', ' ')
    .replaceAll('\u202f', ' ')
    .replaceAll('\u2009', ' ')
    // An en dash after a space or bracket, before a digit, is a minus sign;
    // after anything else it is a range — see writer.py.
    .replaceAll(RegExp(r'(?<![^\s(])\u2013(?=[0-9])'), '-');

/// The model's text without an exact copy of the observed line, which code
/// appends itself — mirrors `strip_observed_line`. A part of the line is
/// left for the lock to refuse.
/// The second unit is code's — mirrors `complete_units` and the reasoning
/// beside it in writer.py: the model's figure as written, code's bracket
/// unless the model's own is within one display step of code's conversion,
/// square brackets inside a bracket.
const _unitFig = r'-?\d+(?:\.\d+)?';
const _unitJoin = r'\s+to\s+|–|-';
const _unitRange = '(?<![\\w.:])(?<a>$_unitFig)(?:(?<j>$_unitJoin)(?<b>$_unitFig))?';
const _unitSecond = '$_unitFig(?:\\s*(?:$_unitJoin)\\s*$_unitFig)?';
final _temp = RegExp(
    '${_unitRange}\\s?°\\s?C(?:\\s*/\\s*(?<slash>$_unitSecond)\\s?°\\s?F|\\s*\\(\\s*(?<second>$_unitSecond)\\s?°\\s?F\\s*\\))?');
final _wind = RegExp('${_unitRange}\\s?km/h(?:\\s*\\(\\s*(?<second>$_unitSecond)\\s?(?:kt|knots?)\\s*\\))?');
final _rain = RegExp('${_unitRange}\\s?mm\\b(?:\\s*\\(\\s*(?<second>$_unitSecond)\\s?(?:in|inch|inches)\\s*\\))?');

String completeUnits(String text) {
  text = text.replaceAllMapped(_temp, (m) => _completed(m, '°C', '°F', fahrenheitFigure, slash: true));
  text = text.replaceAllMapped(_wind, (m) => _completed(m, ' km/h', ' kt', (v, d) => knotsFigure(v)));
  return text.replaceAllMapped(_rain, (m) => _completed(m, ' mm', ' in', (v, d) => inchesFigure(v)));
}

String _completed(Match match, String unit, String secondUnit, String Function(double, int) convert, {bool slash = false}) {
  final m = match as RegExpMatch;
  final figures = [m.namedGroup('a')!, if (m.namedGroup('b') != null) m.namedGroup('b')!];
  final j = m.namedGroup('j');
  final joiner = j != null && j.trim() == 'to' ? ' to ' : (j ?? '');
  var converted = [for (final f in figures) convert(double.parse(f), _decimalsOf(f))];
  final pair = (slash ? m.namedGroup('slash') : null) ?? m.namedGroup('second') ?? '';
  // Split on a joiner after a digit, so "29-31" is two figures, not 29 and -31.
  final written = pair.split(RegExp('(?<=\\d)\\s*(?:$_unitJoin)\\s*')).where((w) => w.isNotEmpty).toList();
  if (written.length == converted.length && [for (var k = 0; k < written.length; k++) _withinAStep(written[k], converted[k])].every((ok) => ok)) {
    converted = written;
  }

  final before = m.input.substring(0, m.start);
  final nested = '('.allMatches(before).length > ')'.allMatches(before).length;
  final (opened, closed) = nested ? ('[', ']') : ('(', ')');
  return '${figures.join(joiner)}$unit $opened${converted.join(joiner)}$secondUnit$closed';
}

int _decimalsOf(String figure) => figure.contains('.') ? figure.split('.')[1].length : 0;

bool _withinAStep(String written, String converted) {
  final places = [_decimalsOf(written), _decimalsOf(converted)].reduce((a, b) => a > b ? a : b);
  final step = 1 / [for (var k = 0; k < places; k++) 10].fold(1, (a, b) => a * b);
  return (double.parse(written) - double.parse(converted)).abs() <= step + 1e-9;
}

String stripObservedLine(String text, String? line) {
  if (line == null || line.isEmpty || !text.contains(line)) {
    return text;
  }
  return stripLikePython(text.replaceAll(line, '').replaceAll(RegExp(r'[ \t]{2,}'), ' '));
}

List<String> auditSection(String section, String text, String brief, BriefInputs inputs) {
  final defects = <String>[];
  var body = stripLikePython(normaliseProse(text));
  if (section == sectionToday) {
    body = stripObservedLine(body, inputs.observedSoFar);
  }
  if (body.isEmpty) return ['empty'];
  if (RegExp(r'^\s*#', multiLine: true).hasMatch(body)) defects.add('carries a heading');

  final words = _wordCount(body);
  if (words > wordCaps[section]!) defects.add('$words words, cap ${wordCaps[section]}');

  final allowed = allowedNumbers(brief);
  final strays = <String>{};
  for (final m in _unitNumber.allMatches(body)) {
    final token = m.group(1)!;
    final unit = m.group(2);
    final value = _value(token);
    final key = _unitKey(token, unit);
    final permitted = key != null ? allowed[key]! : allowed['bare']!;
    if (value != null && !permitted.contains(value)) {
      strays.add(key != null ? '$token$unit' : token);
    }
  }
  if (strays.isNotEmpty) {
    final sorted = strays.toList()..sort(comparePython);
    defects.add('figures not in the brief: ${sorted.take(6).join(', ')}');
  }

  for (final phrase in _lockedPhrases(section, inputs)) {
    if (_usesPartOf(body, phrase) && !body.toLowerCase().contains(phrase.toLowerCase())) {
      defects.add('phrase not verbatim: ${headLikePython(phrase, 40)}');
    }
  }
  if (section == sectionToday) defects.addAll(_shiftDefects(body, inputs.windShift));
  if (section == sectionSecondary) {
    defects.addAll(_pairDefects(body, '${(inputs.secondaryWind ?? const {})['timeline'] ?? ''}'));
  }

  final lowered = body.toLowerCase();
  if (_modelIds.any(lowered.contains)) defects.add('names a model id');
  if (_noModelNameSections.contains(section)) {
    final names = [
      for (final n in modelShortNames.values) if (RegExp('\\b${RegExp.escape(n)}\\b').hasMatch(body)) n,
    ];
    if (names.isNotEmpty) defects.add("names a model in a reader's section: ${names.join(', ')}");
  }
  if (_readerSections.contains(section)) {
    final found = [
      for (final w in _pipelineWords) if (RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(lowered)) w,
    ];
    if (found.isNotEmpty) defects.add('pipeline words: ${found.join(', ')}');
  }

  // The brief's block names in capitals (2026-12-01) — mirrors the Python check.
  final labels = [
    for (final l in briefLabels) if (RegExp('\\b${RegExp.escape(l)}\\b').hasMatch(body)) l,
  ];
  if (labels.isNotEmpty) defects.add('brief labels: ${labels.join(', ')}');

  // A bearing is a figure (2026-10-13) — mirrors the Python check.
  if (bearingSections.contains(section)) {
    final allowed = {for (final m in _bearing.allMatches(brief)) _bearingKey(m.group(0)!)};
    final strays = {for (final m in _bearing.allMatches(body)) if (!allowed.contains(_bearingKey(m.group(0)!))) m.group(0)!}.toList()
      ..sort((a, b) => comparePython(a.toLowerCase(), b.toLowerCase()));
    if (strays.isNotEmpty) defects.add('bearings not in the brief: ${strays.join(', ')}');
  }

  for (final paragraph in body.split('\n\n')) {
    final reason = phraseDefect(stripLikePython(paragraph));
    if (reason != null) {
      defects.add('shape: $reason');
      break;
    }
  }
  return defects;
}

/// Python's `len(text.split())`.
int _wordCount(String text) => [for (final w in text.split(RegExp(r'\s+'))) if (w.isNotEmpty) w].length;

List<String> _lockedPhrases(String section, BriefInputs i) {
  // The Gulf timeline by its bearings; its figure pairs and the timed wind
  // shift are checked by meaning since 2026-11-02 — mirrors `_locked_phrases`.
  final timeline = '${(i.secondaryWind ?? const {})['timeline'] ?? ''}';
  final shift = i.windShift != null && !_shiftPart.hasMatch(i.windShift!) ? i.windShift : null;
  final phrases = switch (section) {
    sectionToday => [(i.instability ?? const {})['timing'], shift, i.observedSoFar],
    sectionExtended => [i.nextThreeDays],
    sectionSecondary => [
        for (final leg in timeline.split(timelineJoin))
          if (_leg.firstMatch(leg)?.group(1) case final bearing? when bearing.isNotEmpty) bearing,
      ],
    _ => const <Object?>[],
  };
  return [for (final p in phrases) if (p != null && '$p'.isNotEmpty) '$p'];
}

const bearingSections = [sectionToday, sectionSecondary];
final _bearing = RegExp(r'\b(?:north|south|east|west)(?:-?(?:north|south|east|west)){0,2}(?:erly)?\b', caseSensitive: false);

String _bearingKey(String word) {
  final lower = word.toLowerCase();
  return lower.endsWith('erly') ? lower.substring(0, lower.length - 4) : lower;
}

final _leg = RegExp(r'^(?:([a-z-]+) )?(?:overnight|by midday|into the evening) at (.+)$');

/// Locked by meaning, not by connector (2026-11-02) — mirrors
/// `_shift_defects`, `_pair_defects` and the measurement beside them.
final _shiftPart = RegExp(r'(?<bearing>[a-z][a-z-]*)\s+(?<when>overnight|by midday|into the evening)\b', caseSensitive: false);
final _gustConnector = RegExp(r'\s*\b(?:with\s+)?gust(?:s|ing)?(?:\s+up)?(?:\s+to)?\b\s*', caseSensitive: false);
final _secondUnit = RegExp(r'\s*[(\[]\s*-?\d+(?:\.\d+)?\s?(?:kt|knots?)\s*[)\]]', caseSensitive: false);
final _writtenPair = RegExp(r'(?<![\w.])(\d+(?:\.\d+)?)\s?km/h gusting (\d+(?:\.\d+)?)\s?km/h\b');

List<String> _shiftDefects(String body, String? shift) {
  if (shift == null || shift.isEmpty) return const [];
  final brief = {
    for (final m in _shiftPart.allMatches(shift)) m.namedGroup('when')!.toLowerCase(): _bearingKey(m.namedGroup('bearing')!),
  };
  return [
    for (final m in _shiftPart.allMatches(body))
      if (brief.containsKey(m.namedGroup('when')!.toLowerCase()) &&
          _isBearing(m.namedGroup('bearing')!) &&
          _bearingKey(m.namedGroup('bearing')!) != brief[m.namedGroup('when')!.toLowerCase()])
        'wind shift not as the brief has it: ${m.namedGroup('bearing')} ${m.namedGroup('when')}',
  ];
}

bool _isBearing(String word) {
  final m = _bearing.firstMatch(word);
  return m != null && m.start == 0 && m.end == word.length;
}

List<String> _pairDefects(String body, String timeline) {
  if (timeline.isEmpty) return const [];
  final brief = {for (final m in _writtenPair.allMatches(_canonicalPairs(timeline))) '${m.group(1)}|${m.group(2)}'};
  return [
    for (final m in _writtenPair.allMatches(_canonicalPairs(body)))
      if (!brief.contains('${m.group(1)}|${m.group(2)}')) 'gust pair not in the brief: ${m.group(1)} km/h gusting ${m.group(2)} km/h',
  ];
}

String _canonicalPairs(String text) => text.replaceAll(_secondUnit, '').replaceAll(_gustConnector, ' gusting ');

bool _usesPartOf(String text, String phrase, {int window = 4}) {
  final words = [for (final w in phrase.toLowerCase().split(RegExp(r'\s+'))) if (w.isNotEmpty) w];
  final lowered = text.toLowerCase();
  final stops = words.length - window + 1;
  for (var k = 0; k < (stops < 1 ? 1 : stops); k++) {
    if (lowered.contains(words.sublist(k, k + window > words.length ? words.length : k + window).join(' '))) {
      return true;
    }
  }
  return false;
}

// --- the composition ----------------------------------------------------

/// The page's Markdown and who wrote each section — mirrors
/// `compose_write_up`.
(String, Map<String, String>) composeWriteUp(
  Map<String, String?> answers,
  Map<String, List<String>> verdicts,
  Map<String, String> codeSections,
  List<String> enabled, {
  required String? secondaryName,
  required String? modelName,
  required String signOffLine,
  String? observedLine,
  Map<String, String>? sectionModels,
}) {
  final parts = <String>[];
  final sources = <String, String>{};
  var discussionOpen = false;
  for (final section in briefSections) {
    if (!enabled.contains(section)) continue;
    final answer = stripLikePython(normaliseProse(answers[section] ?? ''));
    final String text;
    final String source;
    if (answer.isNotEmpty && (verdicts[section] ?? const []).isEmpty) {
      // Code's line, after the model's text, as the floor ends Today.
      text = section == sectionToday && observedLine != null && observedLine.isNotEmpty
          ? '${completeUnits(stripObservedLine(answer, observedLine))} $observedLine'
          : completeUnits(answer);
      source = 'llm';
    } else if ((codeSections[section] ?? '').isNotEmpty) {
      text = codeSections[section]!;
      source = 'code';
    } else {
      continue;
    }
    if ((section == sectionSynoptic || section == sectionConfidence) && !discussionOpen) {
      parts.add(discussionHeading);
      discussionOpen = true;
    }
    parts.add('${sectionHeading(section, secondaryName: secondaryName)}\n\n$text');
    sources[section] = source;
  }

  // `sectionModels` names a section's model where it is not [modelName]: a
  // chain can take some sections from one link and the rest from the next.
  final byModel = <String, List<String>>{};
  for (final e in sources.entries) {
    final model = sectionModels?[e.key] ?? modelName;
    if (e.value == 'llm' && model != null) {
      byModel.putIfAbsent(model, () => []).add(
          sectionHeading(e.key, secondaryName: secondaryName).replaceFirst(RegExp(r'^[# ]+'), ''));
    }
  }
  final credit = byModel.isNotEmpty
      ? '${[for (final e in byModel.entries) '${_join(e.value)} by ${e.key}'].join('; ')}; the rest written by code.'
      : signOffLine;
  parts.add(credit);
  return ('${parts.join('\n\n')}\n', sources);
}

String _join(List<String> items) {
  if (items.length <= 1) return items.join();
  return '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}

/// The sign-off's name for a model id — mirrors `model_display_name`.
String modelDisplayName(String modelId) {
  final name = modelId.split('/').last.split(':').first;
  if (name.startsWith('gemini')) {
    return [
      for (final w in name.split('-'))
        if (w.isNotEmpty && !RegExp(r'^\d').hasMatch(w)) '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}' else w,
    ].join(' ');
  }
  return name;
}
