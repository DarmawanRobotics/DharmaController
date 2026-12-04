import 'json_fields.dart';

/// `state.inspection`: the robot's VLM floor inspection (anomaly_detector_node).
class InspectionStatus {
  const InspectionStatus({
    required this.on,
    required this.state,
    this.model = '',
    this.interval = 0,
    this.error = '',
    this.count = 0,
    this.reports = 0,
    this.queue = 0,
    this.queueMax = 0,
    this.last,
  });

  /// Null unless the robot sent an inspection object.
  static InspectionStatus? fromJson(Object? json) {
    if (json is! Map) return null;
    final last = json['last'];
    return InspectionStatus(
      on: json['on'] == true,
      state: asStr(json['state'], 'offline'),
      model: asStr(json['model']),
      interval: asNum(json['interval']) ?? 0,
      error: asStr(json['error']),
      count: asNum(json['count'])?.round() ?? 0,
      reports: asNum(json['reports'])?.round() ?? 0,
      queue: asNum(json['queue'])?.round() ?? 0,
      queueMax: asNum(json['queue_max'])?.round() ?? 0,
      last: last is Map ? InspectionResult.fromJson(last) : null,
    );
  }

  final bool on;

  /// loading, running, off, error, or offline (the robot stopped hearing from the detector).
  final String state;
  final String model;

  /// Seconds between inspections: 0 back to back, > 0 every N s, < 0 only at stop points.
  final double interval;
  final String error;

  /// Inspections since the detector started.
  final int count;

  /// Findings sent to NETRA since the detector started.
  final int reports;

  /// Interval mode: frames waiting for the model (first in first out), of at most [queueMax].
  final int queue;
  final int queueMax;
  final InspectionResult? last;

  /// continuous, interval or stops.
  String get pace => interval < 0 ? 'stops' : (interval == 0 ? 'continuous' : 'interval');
}

/// The latest inspection the robot made.
class InspectionResult {
  const InspectionResult({
    required this.category,
    this.reported = false,
    this.latencyMs = 0,
    this.age,
    this.description = '',
    this.source = '',
    this.waited = 0,
  });

  factory InspectionResult.fromJson(Map<dynamic, dynamic> json) => InspectionResult(
    category: asStr(json['cat'], 'none'),
    reported: json['reported'] == true,
    latencyMs: asNum(json['ms'])?.round() ?? 0,
    age: asNum(json['age'])?.round(),
    description: asStr(json['desc']),
    source: asStr(json['source']),
    waited: asNum(json['waited'])?.round() ?? 0,
  );

  /// What the model saw: none for a clean floor, else a category such as trash or spill.
  final String category;

  /// Sent to NETRA as a finding.
  final bool reported;
  final int latencyMs;

  /// Seconds since this inspection; null when unknown.
  final int? age;
  final String description;

  /// periodic or stop_point.
  final String source;

  /// Seconds the frame waited in the interval queue before the model looked at it.
  final int waited;

  bool get clear => category.isEmpty || category == 'none';
}

/// A model the robot can inspect with (`inspection_models`).
class InspectionModel {
  const InspectionModel(this.name, {this.installed, this.active = false});

  /// Entries without a name are skipped.
  static List<InspectionModel> listFromJson(Object? data) {
    if (data is! List) return const [];
    final out = <InspectionModel>[];
    for (final item in data) {
      if (item is! Map) continue;
      final name = item['name'];
      if (name is! String || name.isEmpty) continue;
      final installed = item['installed'];
      out.add(
        InspectionModel(
          name,
          installed: installed is bool ? installed : null,
          active: item['active'] == true,
        ),
      );
    }
    return out;
  }

  final String name;

  /// Pulled into Ollama on the robot; null when the robot could not ask Ollama.
  final bool? installed;

  /// The model in use when the list was fetched.
  final bool active;
}

/// Finding types with a description built into the robot (others need one of their own).
const builtinFindingTypes = {'trash', 'spill', 'stain', 'floor_damage', 'fallen_person'};

/// A finding type name the robot takes (a-z, 0-9 and _, starting with a letter), or null.
String? findingTypeName(String text) {
  final name = text
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[\s-]+'), '_')
      .replaceAll(RegExp(r'[^a-z0-9_]'), '');
  return RegExp(r'^[a-z][a-z0-9_]{0,31}$').hasMatch(name) && name != 'none' ? name : null;
}

/// A type of finding the robot's inspection tells apart (`inspection_categories`).
class InspectionCategory {
  const InspectionCategory({
    required this.name,
    this.desc = '',
    this.report = false,
    this.builtin = false,
    this.ownDesc = false,
  });

  static List<InspectionCategory> listFromJson(Object? json) => [
    if (json is List)
      for (final entry in json)
        if (entry is Map && entry['name'] is String)
          InspectionCategory(
            name: entry['name'] as String,
            desc: asStr(entry['desc']),
            report: entry['report'] == true,
            builtin: entry['builtin'] == true,
            ownDesc: entry['own_desc'] == true,
          ),
  ];

  final String name;

  /// What the model looks for, as the robot gives it.
  final String desc;

  /// Sent to NETRA as a finding; otherwise only shown.
  final bool report;

  /// The robot has a description of its own for this type.
  final bool builtin;

  /// [desc] was written by the operator.
  final bool ownDesc;

  InspectionCategory copyWith({String? desc, bool? report, bool? ownDesc}) => InspectionCategory(
    name: name,
    desc: desc ?? this.desc,
    report: report ?? this.report,
    builtin: builtin,
    ownDesc: ownDesc ?? this.ownDesc,
  );

  /// As `inspection_set` takes it: an empty desc keeps the robot's built-in text.
  Map<String, Object> toJson() => {
    'name': name,
    'desc': ownDesc || !builtin ? desc : '',
    'report': report,
  };
}
