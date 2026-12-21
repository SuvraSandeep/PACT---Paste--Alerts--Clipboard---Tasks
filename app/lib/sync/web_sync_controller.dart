import 'dart:async';
import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import 'web_relay_client.dart';

class WebConnectionRequest {
  const WebConnectionRequest(this.input, {this.preferredScope});

  final String input;
  final WebSyncScope? preferredScope;
}

class WebProposal {
  const WebProposal({
    required this.id,
    required this.sid,
    required this.kind,
    required this.body,
    required this.createdAt,
    this.noteId,
    this.folderName,
    this.title,
  });

  final String id;
  final String sid;

  /// `'note_create' | 'note_edit' | 'folder_create'`
  final String kind;
  final String? noteId;
  final String? folderName;

  /// The note name typed in PACT Web. Blank means PACT picks one.
  final String? title;
  final String body;
  final DateTime createdAt;
}

/// App-lifetime store for active PACT Web sessions so navigating between tabs
/// does not discard **Push latest**, **Disconnect**, or browser commands.
class WebSyncController extends ChangeNotifier {
  WebSyncController({WebRelayClient? relayClient})
    : relayClient = relayClient ?? WebRelayClient();

  static final WebSyncController instance = WebSyncController();

  final WebRelayClient relayClient;
  final List<WebActiveBrowserSession> _sessions = [];
  final Queue<WebConnectionRequest> _pendingConnections = Queue();
  final List<WebProposal> _pendingProposals = [];

  Timer? _pollTimer;
  bool _polling = false;

  Future<void> Function(WebActiveBrowserSession session)? onRefreshRequested;
  Future<String> Function(
    WebActiveBrowserSession session,
    WebProposal proposal,
  )?
  onAdminProposal;
  Future<void> Function(WebActiveBrowserSession session)?
  onClipboardPullRequested;
  Future<void> Function(WebActiveBrowserSession session, String text)?
  onClipboardPushReceived;

  List<WebActiveBrowserSession> get sessions => List.unmodifiable(_sessions);
  bool get hasPendingConnection => _pendingConnections.isNotEmpty;
  List<WebProposal> get pendingProposals =>
      List.unmodifiable(_pendingProposals);

  void requestConnection(String input, {WebSyncScope? preferredScope}) {
    _pendingConnections.add(
      WebConnectionRequest(input, preferredScope: preferredScope),
    );
    notifyListeners();
  }

  WebConnectionRequest? takeConnectionRequest() {
    return _pendingConnections.isEmpty
        ? null
        : _pendingConnections.removeFirst();
  }

  void addSession(WebActiveBrowserSession session) {
    _sessions.removeWhere((s) => s.sid == session.sid);
    _sessions.add(session);
    _ensureTimer();
    notifyListeners();
  }

  void notifyUpdated() => notifyListeners();

  void dismissProposal(String id) {
    _pendingProposals.removeWhere((p) => p.id == id);
    notifyListeners();
  }

  void enqueueProposal(WebProposal proposal) {
    _pendingProposals.removeWhere((p) => p.id == proposal.id);
    _pendingProposals.add(proposal);
    notifyListeners();
  }

  WebActiveBrowserSession? sessionBySid(String sid) {
    for (final session in _sessions) {
      if (session.sid == sid) return session;
    }
    return null;
  }

  Future<void> sendClipboardToSessions(String text) async {
    for (final session in List<WebActiveBrowserSession>.of(_sessions)) {
      if (!session.allowClipboard &&
          session.accessMode != WebAccessMode.admin) {
        continue;
      }
      try {
        await relayClient.pushClipboardFrame(session.prepared, text);
      } catch (_) {}
    }
  }

  Future<void> notifyBrowserProposalResult(String sid, String message) async {
    final session = sessionBySid(sid);
    if (session == null) return;
    try {
      await relayClient.pushProposalNotice(session.prepared, message);
    } catch (_) {}
  }

  Future<void> pollCommandsNow() async {
    if (_polling || _sessions.isEmpty) return;
    _polling = true;
    try {
      var changed = false;
      for (final session in List<WebActiveBrowserSession>.of(_sessions)) {
        try {
          final commands = await relayClient.pullBrowserFrames(
            session.prepared,
            afterSeq: session.lastBrowserSeq,
          );
          if (commands.isEmpty) continue;
          var highestSeq = session.lastBrowserSeq;
          for (final cmd in commands) {
            if (cmd.sequence > highestSeq) highestSeq = cmd.sequence;
            // One failing command must not block the ones after it: an
            // unacknowledged frame would be fetched and fail again forever.
            try {
              await _dispatchCommand(session, cmd);
            } catch (_) {}
          }
          if (highestSeq > session.lastBrowserSeq) {
            session.lastBrowserSeq = highestSeq;
            await relayClient.ackBrowserFrames(session.prepared, highestSeq);
            changed = true;
          }
        } on WebRelayException catch (e) {
          if (e.statusCode == 401 ||
              e.statusCode == 403 ||
              e.statusCode == 410) {
            session.prepared.wipeKeys();
            _sessions.removeWhere((s) => s.sid == session.sid);
            _pendingProposals.removeWhere((p) => p.sid == session.sid);
            changed = true;
          }
        } catch (_) {}
      }
      if (_sessions.isEmpty) _stopTimer();
      if (changed) notifyListeners();
    } finally {
      _polling = false;
    }
  }

  Future<void> _dispatchCommand(
    WebActiveBrowserSession session,
    WebBrowserCommand cmd,
  ) async {
    final payload = cmd.payload;
    final kind = payload['kind'] as String? ?? cmd.frameKind;

    if (cmd.frameKind == 'refresh_request' || kind == 'refresh_request') {
      if (onRefreshRequested != null) {
        await onRefreshRequested!(session);
      }
      return;
    }

    if (cmd.frameKind == 'clipboard') {
      if (!session.allowClipboard &&
          session.accessMode != WebAccessMode.admin) {
        return;
      }
      if (kind == 'clipboard_get' && onClipboardPullRequested != null) {
        await onClipboardPullRequested!(session);
      } else if (kind == 'clipboard_push') {
        final text = payload['text'] as String? ?? '';
        final handler = onClipboardPushReceived;
        var ok = false;
        String? problem;
        if (text.isEmpty) {
          problem = 'Nothing to copy: the text was empty.';
        } else if (handler == null) {
          problem = 'Open PACT on your device, then send again.';
        } else {
          try {
            await handler(session, text);
            ok = true;
          } catch (_) {
            problem = 'Your device could not update its clipboard.';
          }
        }
        try {
          await relayClient.pushClipboardAck(
            session.prepared,
            ok: ok,
            chars: text.length,
            message: problem,
          );
        } catch (_) {}
      }
      return;
    }

    if (cmd.frameKind == 'write') {
      if (session.accessMode == WebAccessMode.viewOnly) return;
      final proposal = WebProposal(
        id: cmd.messageId,
        sid: session.sid,
        kind: kind,
        noteId: payload['id'] as String?,
        folderName: payload['folderName'] as String?,
        title: payload['title'] as String?,
        body: payload['body'] as String? ?? '',
        createdAt: DateTime.now(),
      );
      if (session.accessMode == WebAccessMode.admin &&
          onAdminProposal != null) {
        String msg;
        try {
          msg = await onAdminProposal!(session, proposal);
        } catch (e) {
          msg = 'Could not save: ${_reason(e)}';
        }
        await relayClient.pushProposalNotice(session.prepared, msg);
      } else {
        _pendingProposals.removeWhere((p) => p.id == proposal.id);
        _pendingProposals.add(proposal);
        notifyListeners();
      }
    }
  }

  static String _reason(Object error) {
    final text = error is StateError
        ? error.message
        : error is ArgumentError
        ? '${error.message}'
        : '$error';
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  void _ensureTimer() {
    if (_pollTimer != null) return;
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(pollCommandsNow()),
    );
  }

  void _stopTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> removeAndRevoke(WebActiveBrowserSession session) async {
    try {
      await relayClient.revoke(session.prepared);
    } catch (_) {
      session.prepared.wipeKeys();
    } finally {
      _sessions.removeWhere((s) => s.sid == session.sid);
      _pendingProposals.removeWhere((p) => p.sid == session.sid);
      if (_sessions.isEmpty) _stopTimer();
      notifyListeners();
    }
  }

  void clearAll() {
    _stopTimer();
    for (final session in _sessions) {
      session.prepared.wipeKeys();
    }
    _sessions.clear();
    _pendingProposals.clear();
    _pendingConnections.clear();
    notifyListeners();
  }
}
