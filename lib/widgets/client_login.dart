import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

/// Lets the instructor give one client a code to sign up with.
class ClientLogin extends StatefulWidget {
  const ClientLogin({super.key, required this.client, required this.account});

  final Client client;
  final Account account;

  @override
  State<ClientLogin> createState() => _ClientLoginState();
}

class _ClientLoginState extends State<ClientLogin> {
  bool _busy = false;
  String? _watched;
  Stream<bool>? _used;

  Future<void> _create() async {
    final store = StoreScope.of(context);
    setState(() => _busy = true);
    try {
      final code = await widget.account.createInvite(
        widget.client.id,
        replacing: widget.client.inviteCode,
      );
      store.setInviteCode(widget.client, code);
    } on AccountProblem catch (e) {
      if (mounted) showNote(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.client.name;
    final code = widget.client.inviteCode;
    if (code != _watched) {
      _watched = code;
      _used = code == null ? null : widget.account.inviteUsed(code);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Login'),
        if (code == null) ...[
          Text(
            '$name can see their own workouts on their phone once you give '
            'them a code.',
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _busy ? null : _create,
            child: const Text('Create a code'),
          ),
        ] else
          StreamBuilder<bool>(
            stream: _used,
            builder: (context, used) => used.data ?? false
                ? Text(
                    '$name has a login.',
                    style: const TextStyle(fontSize: 16),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SelectableText(
                            Account.showCode(code),
                            style: numerals(34),
                          ),
                          IconButton(
                            tooltip: 'Copy the code',
                            icon: const Icon(Icons.copy),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: Account.showCode(code)),
                              );
                              if (context.mounted) {
                                showNote(context, 'Code copied');
                              }
                            },
                          ),
                        ],
                      ),
                      Text(
                        'Send this to $name. They sign up, choose "I train '
                        'here" and type the code. It works once.',
                        style: const TextStyle(fontSize: 15, color: inkSoft),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _create,
                        child: const Text('Make a new code'),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
