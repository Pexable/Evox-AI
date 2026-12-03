class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.role,
    required this.status,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as int,
        email: json['email'] as String,
        role: json['role'] as String,
        status: json['status'] as String,
      );

  final int id;
  final String email;
  final String role;
  final String status;

  bool get isAdmin => role == 'admin';
}
