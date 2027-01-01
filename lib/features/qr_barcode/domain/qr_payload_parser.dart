/// Parsed metadata for a scanned QR code or barcode payload.
enum ScannedPayloadKind {
  url('Website Link'),
  upi('UPI Payment'),
  wifi('Wi-Fi Network'),
  email('Email'),
  phone('Phone Number'),
  whatsapp('WhatsApp'),
  vcard('Contact Card'),
  barcode('Barcode'),
  text('Text');

  final String label;
  const ScannedPayloadKind(this.label);
}

class ParsedQrPayload {
  final ScannedPayloadKind kind;
  final String raw;
  final String title;
  final Map<String, String> details;
  final bool isLaunchable;

  const ParsedQrPayload({
    required this.kind,
    required this.raw,
    required this.title,
    this.details = const {},
    this.isLaunchable = false,
  });

  /// Suggested history type key matching `QrHistoryItem.type`.
  String get historyType => switch (kind) {
        ScannedPayloadKind.url => 'url',
        ScannedPayloadKind.upi => 'upi',
        ScannedPayloadKind.wifi => 'wifi',
        ScannedPayloadKind.email => 'email',
        ScannedPayloadKind.phone => 'phone',
        ScannedPayloadKind.whatsapp => 'whatsapp',
        ScannedPayloadKind.vcard => 'vcard',
        ScannedPayloadKind.barcode => 'barcode',
        ScannedPayloadKind.text => 'text',
      };
}

/// Pure-Dart parser for common QR and barcode payload formats.
abstract final class QrPayloadParser {
  static ParsedQrPayload parse(String rawInput, {bool isBarcode = false}) {
    final raw = rawInput.trim();
    if (raw.isEmpty) {
      return const ParsedQrPayload(
        kind: ScannedPayloadKind.text,
        raw: '',
        title: 'Empty Code',
      );
    }

    if (isBarcode) {
      return ParsedQrPayload(
        kind: ScannedPayloadKind.barcode,
        raw: raw,
        title: raw,
        details: {'Value': raw},
      );
    }

    final lower = raw.toLowerCase();

    if (lower.startsWith('upi://pay')) {
      final uri = Uri.tryParse(raw);
      final pa = uri?.queryParameters['pa'] ?? '';
      final pn = uri?.queryParameters['pn'] ?? '';
      final am = uri?.queryParameters['am'] ?? '';
      final tn = uri?.queryParameters['tn'] ?? '';
      return ParsedQrPayload(
        kind: ScannedPayloadKind.upi,
        raw: raw,
        title: pn.isNotEmpty ? pn : (pa.isNotEmpty ? pa : 'UPI Payment'),
        details: {
          if (pa.isNotEmpty) 'UPI ID': pa,
          if (pn.isNotEmpty) 'Payee': pn,
          if (am.isNotEmpty) 'Amount': '₹$am',
          if (tn.isNotEmpty) 'Note': tn,
        },
        isLaunchable: true,
      );
    }

    if (lower.startsWith('wifi:')) {
      final ssid = _extractWifiField(raw, 'S');
      final pass = _extractWifiField(raw, 'P');
      final type = _extractWifiField(raw, 'T');
      return ParsedQrPayload(
        kind: ScannedPayloadKind.wifi,
        raw: raw,
        title: ssid.isNotEmpty ? ssid : 'Wi-Fi Network',
        details: {
          if (ssid.isNotEmpty) 'Network (SSID)': ssid,
          if (type.isNotEmpty) 'Security': type,
          if (pass.isNotEmpty) 'Password': pass,
        },
      );
    }

    if (lower.startsWith('begin:vcard')) {
      final name = _extractVcardField(raw, 'FN');
      final tel = _extractVcardField(raw, 'TEL');
      final email = _extractVcardField(raw, 'EMAIL');
      return ParsedQrPayload(
        kind: ScannedPayloadKind.vcard,
        raw: raw,
        title: name.isNotEmpty ? name : 'Contact Card',
        details: {
          if (name.isNotEmpty) 'Name': name,
          if (tel.isNotEmpty) 'Phone': tel,
          if (email.isNotEmpty) 'Email': email,
        },
      );
    }

    if (lower.startsWith('mailto:')) {
      final uri = Uri.tryParse(raw);
      final to = uri?.path ?? raw.substring(7);
      final subject = uri?.queryParameters['subject'] ?? '';
      return ParsedQrPayload(
        kind: ScannedPayloadKind.email,
        raw: raw,
        title: to.isNotEmpty ? to : 'Email',
        details: {
          if (to.isNotEmpty) 'To': to,
          if (subject.isNotEmpty) 'Subject': subject,
        },
        isLaunchable: true,
      );
    }

    if (lower.startsWith('tel:')) {
      final num = raw.substring(4).trim();
      return ParsedQrPayload(
        kind: ScannedPayloadKind.phone,
        raw: raw,
        title: num.isNotEmpty ? num : 'Phone Number',
        details: {'Phone': num},
        isLaunchable: true,
      );
    }

    if (lower.contains('wa.me/') || lower.startsWith('whatsapp://')) {
      return ParsedQrPayload(
        kind: ScannedPayloadKind.whatsapp,
        raw: raw,
        title: 'WhatsApp Link',
        details: {'Link': raw},
        isLaunchable: true,
      );
    }

    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final uri = Uri.tryParse(raw);
      return ParsedQrPayload(
        kind: ScannedPayloadKind.url,
        raw: raw,
        title: uri?.host.isNotEmpty == true ? uri!.host : raw,
        details: {'URL': raw},
        isLaunchable: true,
      );
    }

    return ParsedQrPayload(
      kind: ScannedPayloadKind.text,
      raw: raw,
      title: raw.length > 48 ? '${raw.substring(0, 48)}…' : raw,
      details: {'Content': raw},
    );
  }

  static String _extractWifiField(String raw, String key) {
    final m = RegExp('(?:^|;)$key:([^;]*)', caseSensitive: false).firstMatch(raw);
    return (m?.group(1) ?? '').replaceAll(r'\;', ';').replaceAll(r'\:', ':').trim();
  }

  static String _extractVcardField(String raw, String key) {
    final m = RegExp(
      '^$key(?:;[^:]*)?:(.+)\$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(raw);
    return (m?.group(1) ?? '').trim();
  }
}
