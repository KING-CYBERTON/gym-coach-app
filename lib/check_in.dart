/// Checking in at the gym from the app, for gyms that use the web office,
/// FitOffice. The gym chooses the ways it takes; each works on its own.
library;

/// The ways a member can check in from the app, as `checkin/` names them.
enum CheckInWay {
  printedQr('Scan the code at the entrance'),
  rotatingQr('Scan the code on the desk screen'),
  location("I'm at the gym"),
  email('Email me a code');

  const CheckInWay(this.label);
  final String label;

  bool get scans => this == printedQr || this == rotatingQr;

  static List<CheckInWay> fromNames(Object? names) => [
    for (final w in values)
      if ((names as List?)?.contains(w.name) ?? false) w,
  ];
}

/// Whether text from the camera is a gym check-in code at all, before it is
/// sent. `checkin/` decides whether it is this gym's and still current.
bool looksLikeCheckInCode(String text) =>
    RegExp(r'^GCIN1\.[A-Za-z0-9_-]+\.(P|\d+)\.[A-Za-z0-9_-]{22}$')
        .hasMatch(text.trim());

/// The answer to a check-in: in or out, and what to tell the member.
typedef CheckInAnswer = ({bool checkedIn, String message});

CheckInAnswer readAnswer(Map<String, Object?> data) => (
  checkedIn: data['kind'] == 'in',
  message: data['message'] as String? ?? 'Done.',
);
