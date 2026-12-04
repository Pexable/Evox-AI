import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:url_launcher/url_launcher.dart';

import 'contact_match.dart';

/// The user refused the contacts permission.
class ContactsPermissionDenied implements Exception {
  const ContactsPermissionDenied();
}

/// Reads the phone book. Behind an interface so tests use a fake.
abstract class ContactsService {
  /// Asks for permission when needed. Throws [ContactsPermissionDenied].
  Future<List<ContactEntry>> all();
}

class FlutterContactsService implements ContactsService {
  @override
  Future<List<ContactEntry>> all() async {
    final permissions = FlutterContacts.permissions;
    if (!await permissions.has(PermissionType.read)) {
      await permissions.request(PermissionType.read);
    }
    if (!await permissions.has(PermissionType.read)) {
      throw const ContactsPermissionDenied();
    }
    final contacts = await FlutterContacts.getAll(
      properties: {ContactProperty.name, ContactProperty.phone},
    );
    return [
      for (final c in contacts)
        if ((c.displayName ?? '').isNotEmpty && c.phones.isNotEmpty)
          ContactEntry(c.displayName!, [for (final p in c.phones) p.number]),
    ];
  }
}

/// Starts a phone call.
abstract class PhoneCaller {
  /// Dials right away. Returns false if it could not (e.g. permission refused).
  Future<bool> call(String number);
}

class DirectPhoneCaller implements PhoneCaller {
  @override
  Future<bool> call(String number) async {
    try {
      final started = await FlutterPhoneDirectCaller.callNumber(number);
      if (started == true) return true;
    } catch (_) {}
    // No call permission: open the dialer with the number filled in.
    try {
      return await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {
      return false;
    }
  }
}

/// Opens a link or app screen.
abstract class UrlOpener {
  Future<bool> open(Uri uri);
}

class LaunchUrlOpener implements UrlOpener {
  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
