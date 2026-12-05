class AdminUser {
  const AdminUser({
    required this.id,
    required this.email,
    required this.role,
    required this.status,
    required this.dailyRequestLimit,
    required this.dailyTokenLimit,
    required this.requestsToday,
    required this.tokensToday,
  });

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
        id: json['id'] as int,
        email: json['email'] as String,
        role: json['role'] as String,
        status: json['status'] as String,
        dailyRequestLimit: json['daily_request_limit'] as int,
        dailyTokenLimit: json['daily_token_limit'] as int,
        requestsToday: json['requests_today'] as int? ?? 0,
        tokensToday: json['tokens_today'] as int? ?? 0,
      );

  final int id;
  final String email;
  final String role;
  final String status;
  final int dailyRequestLimit;
  final int dailyTokenLimit;
  final int requestsToday;
  final int tokensToday;

  bool get isAdmin => role == 'admin';
  bool get isSuspended => status == 'suspended';
}

class AllowedEmail {
  const AllowedEmail({required this.id, required this.email, this.note});

  factory AllowedEmail.fromJson(Map<String, dynamic> json) => AllowedEmail(
        id: json['id'] as int,
        email: json['email'] as String,
        note: json['note'] as String?,
      );

  final int id;
  final String email;
  final String? note;
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.actorEmail,
    required this.action,
    required this.createdAt,
    this.target,
    this.detail,
  });

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
        id: json['id'] as int,
        actorEmail: json['actor_email'] as String,
        action: json['action'] as String,
        target: json['target'] as String?,
        detail: json['detail'] as String?,
        createdAt: json['created_at'] as String,
      );

  final int id;
  final String actorEmail;
  final String action;
  final String? target;
  final String? detail;
  final String createdAt;

  /// "2026-12-03T10:22:11.123" -> "2026-12-03 10:22" (UTC).
  String get shortTime {
    final text = createdAt.replaceFirst('T', ' ');
    return text.length >= 16 ? text.substring(0, 16) : text;
  }
}

class ProviderInfo {
  const ProviderInfo({required this.name, required this.configured, this.model});

  factory ProviderInfo.fromJson(Map<String, dynamic> json) => ProviderInfo(
        name: json['name'] as String,
        configured: json['configured'] as bool,
        model: json['model'] as String?,
      );

  final String name;
  final bool configured;
  final String? model;
}

/// An extra tool (plugin) installed on the server.
class ToolPackageInfo {
  const ToolPackageInfo({
    required this.name,
    required this.title,
    required this.version,
    required this.kind,
    required this.audience,
    required this.enabled,
    required this.description,
    required this.source,
    required this.versions,
  });

  factory ToolPackageInfo.fromJson(Map<String, dynamic> json) => ToolPackageInfo(
        name: json['name'] as String,
        title: json['title'] as String,
        version: json['version'] as String,
        kind: json['kind'] as String,
        audience: json['audience'] as String,
        enabled: json['enabled'] as bool,
        description: (json['description'] as String?) ?? '',
        source: (json['source'] as String?) ?? '',
        versions: [
          for (final v in (json['versions'] as List<dynamic>? ?? <dynamic>[]))
            v as String,
        ],
      );

  final String name;
  final String title;
  final String version;

  /// `open_url`, `http` or `instruction`.
  final String kind;

  /// `all` or `admin`.
  final String audience;
  final bool enabled;
  final String description;
  final String source;

  /// Every installed version, newest first.
  final List<String> versions;

  String get kindLabel {
    switch (kind) {
      case 'open_url':
        return 'Opens a link on the phone';
      case 'http':
        return 'Server calls a web service';
      case 'instruction':
        return 'Extra guidance for the AI';
      default:
        return kind;
    }
  }
}

/// What happened when a tool file was installed: created, upgraded or unchanged.
class ToolInstallResult {
  const ToolInstallResult(this.outcome, this.tool);

  final String outcome;
  final ToolPackageInfo tool;
}
