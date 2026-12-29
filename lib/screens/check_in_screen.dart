import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../account.dart';
import '../check_in.dart';

/// Checking in at the gym, the ways the gym takes. The phone's location is
/// asked for only when the member chooses "I'm at the gym", and isn't kept.
class CheckInScreen extends StatefulWidget {
  const CheckInScreen(this.account, {super.key});

  final Account account;

  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> {
  List<CheckInWay>? _ways;
  String? _problem;
  String? _done;
  bool _busy = false;
  bool _codeSent = false;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final answer = await widget.account.gymCheckIn({'action': 'options'});
      if (mounted) setState(() => _ways = CheckInWay.fromNames(answer['methods']));
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  Future<void> _send(Map<String, Object?> data) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final answer = readAnswer(await widget.account.gymCheckIn(data));
      if (mounted) setState(() => _done = answer.message);
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _Scanner()),
    );
    if (text == null) return;
    if (!looksLikeCheckInCode(text)) {
      setState(() => _problem = "That isn't a gym check-in code.");
      return;
    }
    await _send({'method': 'qr', 'qr': text});
  }

  Future<void> _here() async {
    setState(() => _problem = null);
    if (!await Geolocator.isLocationServiceEnabled()) {
      setState(() => _problem = 'Turn on location in your phone settings, then try again.');
      return;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      setState(() => _problem = 'Gym Coach needs your location, just this once, to check you are at the gym.');
      return;
    }
    setState(() => _busy = true);
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      await _send({
        'method': 'location',
        'place': {'lat': p.latitude, 'lng': p.longitude, 'accuracy': p.accuracy},
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = "Your phone couldn't find its location. Try again in a moment.";
        });
      }
    }
  }

  Future<void> _askForCode() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.account.gymCheckIn({'action': 'sendCode'});
      if (mounted) setState(() => _codeSent = true);
    } on AccountProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ways = _ways;
    return Scaffold(
      appBar: AppBar(title: const Text('Check in')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_done case final done?) ...[
              const Icon(Icons.check_circle, size: 64, color: Colors.green),
              const SizedBox(height: 12),
              Text(done, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
            ] else if (ways == null && _problem == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (ways != null && ways.isEmpty)
                const Text("Your gym doesn't take check-ins from the app. Check in at the front desk."),
              for (final way in ways ?? const <CheckInWay>[])
                if (way != CheckInWay.email)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FilledButton.icon(
                      onPressed: _busy ? null : (way.scans ? _scan : _here),
                      icon: Icon(way.scans ? Icons.qr_code_scanner : Icons.place_outlined),
                      label: Text(way.label),
                    ),
                  ),
              if (ways?.contains(CheckInWay.email) ?? false) ...[
                if (!_codeSent)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _askForCode,
                    icon: const Icon(Icons.mail_outline),
                    label: Text(CheckInWay.email.label),
                  )
                else ...[
                  const Text('We emailed you a 6-digit code. It works for 10 minutes.'),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(labelText: 'Code'),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : () => _send({'method': 'email', 'code': _code.text}),
                    child: const Text('Check in'),
                  ),
                ],
              ],
              if (_problem case final problem?) ...[
                const SizedBox(height: 16),
                Text(problem, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// The camera, until it sees a QR code.
class _Scanner extends StatefulWidget {
  const _Scanner();

  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  bool _seen = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan the gym code')),
    body: MobileScanner(
      onDetect: (capture) {
        final text = capture.barcodes.firstOrNull?.rawValue;
        if (_seen || text == null) return;
        _seen = true;
        Navigator.pop(context, text);
      },
    ),
  );
}
