import 'package:material_ui/material_ui.dart';

enum PactGuideTopic {
  notes,
  todo,
  photos,
  bin,
  devices,
  web,
  people,
  settings,
  privacy,
}

extension PactGuideTopicText on PactGuideTopic {
  String get title => switch (this) {
    PactGuideTopic.notes => 'Notes and folders',
    PactGuideTopic.todo => 'To-Do',
    PactGuideTopic.photos => 'Photos',
    PactGuideTopic.bin => 'Recycle Bin',
    PactGuideTopic.devices => 'Connect your devices',
    PactGuideTopic.web => 'PACT Web',
    PactGuideTopic.people => 'Share with people',
    PactGuideTopic.settings => 'Settings',
    PactGuideTopic.privacy => 'Privacy and recovery',
  };

  IconData get icon => switch (this) {
    PactGuideTopic.notes => Icons.note_alt_outlined,
    PactGuideTopic.todo => Icons.checklist,
    PactGuideTopic.photos => Icons.photo_outlined,
    PactGuideTopic.bin => Icons.delete_outline,
    PactGuideTopic.devices => Icons.devices,
    PactGuideTopic.web => Icons.public,
    PactGuideTopic.people => Icons.people_outline,
    PactGuideTopic.settings => Icons.settings_outlined,
    PactGuideTopic.privacy => Icons.lock_outline,
  };

  String get intro => switch (this) {
    PactGuideTopic.notes => 'Welcome to PACT. Yes, the tutorial found you. Your thoughts get a home; the chaos is optional.',
    PactGuideTopic.todo => 'For lists that deserve a satisfying tap.',
    PactGuideTopic.photos =>
      'Pictures, because words occasionally take a day off.',
    PactGuideTopic.bin => 'A second chance for your overconfident Delete tap.',
    PactGuideTopic.devices =>
      'Two screens. One Wi-Fi. The dramatic safety code is there for a reason.',
    PactGuideTopic.web =>
      'PACT in a browser, even on a computer that says “no installs.”',
    PactGuideTopic.people => 'Share a note, not your entire digital attic.',
    PactGuideTopic.settings => 'Make PACT look and behave like your PACT.',
    PactGuideTopic.privacy =>
      'A little caution goes a long way. Annoying, but true.',
  };

  String get howTo => switch (this) {
    PactGuideTopic.notes => 'Tap New Note. The cursor starts in the note name at the top of the note; the name is also the note\'s topic, so it shows in its folder. Press Enter, write the note, then tap Save or press Ctrl+S. Leave the name blank and PACT names the note from its first line (you see the name before saving). A name on its own is fine too. Open Folders in the sidebar or phone menu, then open a folder to see its Topics. Both start folded up; your notes have not vanished. Search finds them later. Open files imports an editable .txt copy. Your original file is not silently rewritten.',
    PactGuideTopic.todo => 'Open To-Do, tap New To-Do, and put each item on its own line. Tap a checkbox to mark a line done. Notes and To-Do stay separate, because even this app needs boundaries.',
    PactGuideTopic.photos => 'On Android, tap Take photo, or use Open files on Android and Windows to import one. Photos are saved in a folder and appear with your notes. Tap a photo to open it, then use Organize to change its folder and name (the name is its topic; topic names are unique across all folders, and each photo name belongs to that photo alone), Scan for text to copy the words, save them as a note or keep them so search finds the photo, Find page to straighten a document, Enhance, Rotate or Crop to improve it (Undo is offered), Save a copy (optionally without location details), or Delete to move it to the Recycle Bin. Swipe to see the next photo. Press and hold photos to select several and move, rename, save as one PDF or delete them together (Undo is offered). Find similar shows near-duplicates. Settings has automatic text reading, the text script, Bin keep time and one encrypted backup for notes and photos (up to 200 MB). Share or save sends a copy through the system share sheet or a file, with an option to remove location details. Find page lets you drag the corners if it misses the page. On Windows you can also drop pictures onto the window. Text scanning needs Android and can misread things, so check the result. If it cannot read a photo, the message says why; try Enhance or the Latin text language. Photos stay here until you explicitly sync supported items. Videos are sitting this round out.',
    PactGuideTopic.bin => 'Deleted items can be recovered here for 30 days unless you pick another time in Settings. The Bin does not sync. When the time is up, recovery copies are removed; the app cannot negotiate with time.',
    PactGuideTopic.devices => 'Put both PACT devices on the same reachable Wi-Fi or hotspot. On one, tap Show code on this device. On the other, tap Find my device. Choose its name, enter the six-character short code shown on the first device, then compare all 12 safety-code digits and confirm on both. Tap Sync and verify and check the result. If search fails, paste the full pairing link or use the address under Connection help.',
    PactGuideTopic.web => 'Open PACT Web in the browser. In PACT on your phone, open Devices → Browser access and enter the browser code or QR URL. Compare the safety code, choose a folder and access level, then approve. Disconnect when finished. The browser needs internet; this path is still a preview.',
    PactGuideTopic.people => 'Use Devices → Share with a person. Compare the safety code before pairing. People do not receive your full-device sync: choose each note to share, verify receipt, and revoke access when done.',
    PactGuideTopic.settings => 'Choose a theme, text alignment and editor preferences in Settings, along with the photo text language, how long the Recycle Bin keeps items, and the encrypted backup. Start this tour again here in Help whenever you miss the narrator. We are not offended. Mostly.',
    PactGuideTopic.privacy => 'Lock sensitive folders and share only what you intend. Clipboard sharing starts off. Browser sessions have access choices and a Disconnect control. Use fake credentials in this preview until Vault and cross-device security pass device testing.',
  };
}

class PactHelpPanel extends StatelessWidget {
  const PactHelpPanel({
    super.key,
    this.initialTopic,
    required this.onStartTour,
  });

  final PactGuideTopic? initialTopic;
  final ValueChanged<PactGuideTopic?> onStartTour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final topics = [
      ?initialTopic,
      for (final topic in PactGuideTopic.values)
        if (topic != initialTopic) topic,
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          key: const Key('pact-help-panel'),
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Help, I have questions',
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            const Text('Excellent. The app finally gets to explain itself.'),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('help-replay-tour'),
              onPressed: () => onStartTour(null),
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Take the quick tour'),
            ),
            const SizedBox(height: 14),
            for (final topic in topics)
              Card.outlined(
                child: ExpansionTile(
                  key: Key('help-topic-${topic.name}'),
                  initiallyExpanded: topic == initialTopic,
                  leading: Icon(topic.icon),
                  title: Text(topic.title),
                  subtitle: Text(topic.intro),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(topic.howTo),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: Key('help-tour-${topic.name}'),
                              onPressed: () => onStartTour(topic),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('Show this in the tour'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PactTourDialog extends StatefulWidget {
  const PactTourDialog({super.key, this.startAt});

  final PactGuideTopic? startAt;

  @override
  State<PactTourDialog> createState() => _PactTourDialogState();
}

class _PactTourDialogState extends State<PactTourDialog> {
  late int index = widget.startAt == null
      ? 0
      : PactGuideTopic.values.indexOf(widget.startAt!);

  @override
  Widget build(BuildContext context) {
    final topic = PactGuideTopic.values[index];
    final last = index == PactGuideTopic.values.length - 1;
    return AlertDialog(
      key: const Key('pact-first-run-tour'),
      title: Text(
        '${index + 1}/${PactGuideTopic.values.length} · ${topic.title}',
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                topic.icon,
                size: 36,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(topic.intro, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text(topic.howTo),
              const SizedBox(height: 12),
              const Text(
                'Yes, we know you can read a button. We just wanted screen time.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('tour-skip'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Skip tour'),
        ),
        if (index > 0)
          TextButton(
            key: const Key('tour-back'),
            onPressed: () => setState(() => index--),
            child: const Text('Back'),
          ),
        FilledButton(
          key: const Key('tour-next'),
          onPressed: last
              ? () => Navigator.of(context).pop()
              : () => setState(() => index++),
          child: Text(last ? 'Start using PACT' : 'Next'),
        ),
      ],
    );
  }
}
