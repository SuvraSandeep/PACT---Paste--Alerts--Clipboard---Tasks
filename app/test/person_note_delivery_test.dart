import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/sync/noise_lan_node.dart';
import 'package:pact/sync/pairing_invitation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'person invitation binds relationship and one accepted note is isolated',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-person-view-',
      );
      NoiseLanNode? owner;
      NoiseLanNode? recipient;
      LocalItemRepository? ownerRepo;
      LocalItemRepository? recipientRepo;
      StreamSubscription<IncomingViewOffer>? offers;
      try {
        ownerRepo = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}owner.sqlite',
        );
        recipientRepo = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}recipient.sqlite',
        );
        owner = await NoiseLanNode.open(
          ownerRepo,
          testSeed: Uint8List.fromList(List.filled(32, 41)),
        );
        recipient = await NoiseLanNode.open(
          recipientRepo,
          testSeed: Uint8List.fromList(List.filled(32, 42)),
        );
        final ownerPort = await _freePort();
        final recipientPort = await _freePort();
        await owner.start('127.0.0.1', listenPort: ownerPort);
        await recipient.start('127.0.0.1', listenPort: recipientPort);

        final invitations = PairingInvitationRegistry();
        final invite = invitations.issue(
          peerId: owner.peerId,
          actorId: await ownerRepo.localDeviceId(),
          label: 'Owner',
          addresses: const ['127.0.0.1'],
          noisePort: ownerPort,
          diagnosticPort: 43127,
          nonce: '123456',
          relationship: PeerRelationship.person,
        );
        expect(
          PairingInvitation.parse(invite.toUriString()).relationship,
          PeerRelationship.person,
        );
        expect(PairingInvitation.parse(invite.toUriString()).version, 2);
        owner.invitationValidator = (session, code, relation) =>
            relation == invite.relationship &&
            invitations.acceptSession(session, shortCode: code);
        await expectLater(
          recipient.requestPairing(
            '127.0.0.1',
            owner.peerId,
            remotePort: ownerPort,
            sessionId: invite.sessionId,
            relationship: PeerRelationship.ownDevice,
          ),
          throwsFormatException,
        );

        final pending = owner.pairRequests.first;
        final outbound = await recipient.requestPairing(
          '127.0.0.1',
          owner.peerId,
          remotePort: ownerPort,
          sessionId: invite.sessionId,
          relationship: PeerRelationship.person,
        );
        final inbound = await pending;
        expect(inbound.relationship, PeerRelationship.person);
        expect(outbound.relationship, PeerRelationship.person);
        expect(inbound.code, outbound.code);
        final approved = await Future.wait([
          recipient.confirmMutualPairing(
            '127.0.0.1',
            owner.peerId,
            approved: true,
            remotePort: ownerPort,
            relationship: PeerRelationship.person,
          ),
          owner.recordLocalPairDecision(
            recipient.peerId,
            approved: true,
            relationship: PeerRelationship.person,
          ),
        ]);
        expect(approved, [true, true]);
        await ownerRepo.trustPerson(recipient.peerId, actorId: inbound.actorId);
        await recipientRepo.trustPerson(
          owner.peerId,
          actorId: outbound.actorId,
        );
        invitations.markConsumed(invite.sessionId);
        expect(await ownerRepo.listOwnDevices(), isEmpty);
        expect((await ownerRepo.listPeople()).single.peerId, recipient.peerId);
        await expectLater(
          recipient.syncOnce('127.0.0.1', owner.peerId, remotePort: ownerPort),
          throwsStateError,
        );

        final selected = await ownerRepo.createText('Fake trip plan');
        await ownerRepo.createText('Private fake note');
        final grant = await ownerRepo.grantViewAccess(
          itemId: selected.id,
          personPeerId: recipient.peerId,
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 24)),
        );
        expect(
          await ownerRepo.activeViewGrantsForPerson(recipient.peerId),
          hasLength(1),
        );
        expect(
          await owner.verifyViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          isFalse,
        );
        var accept = false;
        offers = recipient.viewOffers.listen((offer) {
          recipient!.decideIncomingViewOffer(offer, accept: accept);
        });
        expect(
          await owner.sendViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          isFalse,
        );
        expect(await recipientRepo.receivedViewNotes(), isEmpty);
        accept = true;
        expect(
          await owner.sendViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          isTrue,
        );
        expect(
          (await recipientRepo.receivedViewNotes()).single.body,
          'Fake trip plan',
        );
        expect(await recipientRepo.listItems(), isEmpty);
        expect(
          await owner.verifyViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          isTrue,
        );
        expect(
          await owner.sendViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          isTrue,
        );
        expect(await recipientRepo.receivedViewNotes(), hasLength(1));
        await ownerRepo.updateText(selected.id, 'Changed fake plan');
        expect(
          await ownerRepo.activeViewGrantsForPerson(recipient.peerId),
          isEmpty,
        );
        await expectLater(
          owner.verifyViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          throwsStateError,
        );
        await expectLater(
          owner.sendViewNote(
            '127.0.0.1',
            recipient.peerId,
            grant.id,
            remotePort: recipientPort,
          ),
          throwsStateError,
        );
        expect(
          (await recipientRepo.receivedViewNotes()).single.body,
          'Fake trip plan',
        );
        await recipientRepo.revokePeer(owner.peerId);
        expect(await recipientRepo.receivedViewNotes(), isEmpty);
      } finally {
        await offers?.cancel();
        await owner?.close();
        await recipient?.close();
        await ownerRepo?.close();
        await recipientRepo?.close();
        await directory.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'v9 upgrade preserves notes and starts with no received copies',
    () async {
      final directory = await Directory.systemTemp.createTemp('pact-v9-share-');
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        final original = await LocalItemRepository.openAt(path);
        final note = await original.createText('Keep fake note');
        await original.close();
        sqfliteFfiInit();
        final legacy = await databaseFactoryFfi.openDatabase(path);
        await legacy.execute('DROP TABLE received_view_notes');
        await legacy.execute('PRAGMA user_version = 9');
        await legacy.close();
        final upgraded = await LocalItemRepository.openAt(path);
        expect((await upgraded.listItems()).single.id, note.id);
        expect(await upgraded.receivedViewNotes(), isEmpty);
        await upgraded.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}

Future<int> _freePort() async {
  final listener = await ServerSocket.bind('127.0.0.1', 0);
  final port = listener.port;
  await listener.close();
  return port;
}
