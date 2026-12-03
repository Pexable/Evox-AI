import '../../auth/domain/app_user.dart';

class UsageInfo {
  const UsageInfo({
    required this.requestsToday,
    required this.tokensToday,
    required this.dailyRequestLimit,
    required this.dailyTokenLimit,
    this.unlimited = false,
  });

  factory UsageInfo.fromJson(Map<String, dynamic> json) => UsageInfo(
        requestsToday: json['requests_today'] as int,
        tokensToday: json['tokens_today'] as int,
        dailyRequestLimit: json['daily_request_limit'] as int,
        dailyTokenLimit: json['daily_token_limit'] as int,
        unlimited: json['unlimited'] as bool? ?? false,
      );

  final int requestsToday;
  final int tokensToday;
  final int dailyRequestLimit;
  final int dailyTokenLimit;

  /// True for the owner/admin: no limits apply.
  final bool unlimited;

  double get requestFraction => dailyRequestLimit == 0
      ? 1.0
      : (requestsToday / dailyRequestLimit).clamp(0.0, 1.0).toDouble();
  double get tokenFraction => dailyTokenLimit == 0
      ? 1.0
      : (tokensToday / dailyTokenLimit).clamp(0.0, 1.0).toDouble();
}

class MeInfo {
  const MeInfo({required this.user, required this.usage});

  factory MeInfo.fromJson(Map<String, dynamic> json) => MeInfo(
        user: AppUser.fromJson(json['user'] as Map<String, dynamic>),
        usage: UsageInfo.fromJson(json['usage'] as Map<String, dynamic>),
      );

  final AppUser user;
  final UsageInfo usage;
}
