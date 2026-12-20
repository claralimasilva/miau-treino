import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_posts.dart';

const user = '00000000-0000-0000-0000-000000000001';
const draft = '00000000-0000-0000-0000-000000000031';
const path = '$user/$draft.png';

Map<String, dynamic> session() => {
  'user': {'id': user},
  'access_token': 'access-test',
  'refresh_token': 'refresh-test',
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

String receipt({bool published = false}) => jsonEncode({
  'id': draft,
  'path': path,
  'archive_path': '$user/$draft-small.jpg',
  'mime': 'image/png',
  'published': published,
  'deleted': false,
  'groups': published ? 2 : 0,
});

void main() {
  test('moderation binds actor, group and post; denial is an error', () async {
    var calls = 0;
    final transport = MockClient((request) async {
      calls++;
      expect(request.url.path, '/rest/v1/rpc/gymiau_moderate_post');
      expect(request.headers['authorization'], 'Bearer access-test');
      expect(jsonDecode(request.body), {
        'expected_user': user,
        'group_id': draft,
        'post_id': draft,
      });
      return http.Response('{}', calls == 1 ? 200 : 403);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    final api = GymiauPosts(cloud);
    await api.moderate(user, draft, draft);
    await expectLater(
      api.moderate(user, draft, draft),
      throwsA(isA<CloudFailure>()),
    );
    cloud.session = null;
    await expectLater(
      api.moderate(user, draft, draft),
      throwsA(isA<CloudFailure>()),
    );
    expect(calls, 2);
  });

  test('feed sends an authenticated cursor and handles denial', () async {
    var calls = 0;
    final transport = MockClient((request) async {
      calls++;
      expect(request.url.path, '/rest/v1/rpc/gymiau_group_feed');
      expect(request.headers['authorization'], 'Bearer access-test');
      final body = jsonDecode(request.body) as Map;
      expect(body['expected_user'], user);
      expect(body['group_id'], draft);
      if (calls == 1) {
        expect(body.containsKey('before_id'), isFalse);
        return http.Response(
          jsonEncode({
            'posts': [
              {'id': draft, 'published_at': '2026-12-16T00:00:00Z'},
            ],
          }),
          200,
        );
      }
      expect(body['before_id'], draft);
      expect(body['before_time'], '2026-12-16T00:00:00Z');
      return http.Response('{}', 403);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    final api = GymiauPosts(cloud);
    final page = await api.feed(user, draft);
    await expectLater(
      api.feed(user, draft, before: page.last),
      throwsA(isA<CloudFailure>()),
    );
  });

  test('one upload and server publication for all groups', () async {
    final calls = <String>[];
    final transport = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer access-test');
      if (request.url.path.contains('/storage/')) {
        calls.add('upload');
        expect(
          request.url.path,
          anyOf(
            '/storage/v1/object/gymiau-posts/$path',
            '/storage/v1/object/gymiau-posts/$user/$draft-small.jpg',
          ),
        );
        expect(request.headers['x-upsert'], 'false');
        expect(request.bodyBytes, [1, 2, 3]);
        return http.Response('{}', 200);
      }
      final body = jsonDecode(request.body) as Map;
      expect(body['expected_user'], user);
      final operation = body['operation'] as String;
      calls.add(operation);
      if (operation == 'reserve') {
        expect(body['payload']['session'], 'record-1');
        expect(body['payload']['kind'], 'workout');
      }
      return http.Response(receipt(published: operation == 'publish'), 200);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    final result = await GymiauPosts(cloud).publish(
      user: user,
      draftId: draft,
      image: Uint8List.fromList([1, 2, 3]),
      archive: Uint8List.fromList([1, 2, 3]),
      mime: 'image/png',
      caption: 'Treino',
      sessionId: 'record-1',
    );
    expect(result.groups, 2);
    expect(calls, ['reserve', 'upload', 'upload', 'publish']);
  });

  test('storage limits are reported without publishing a draft', () async {
    final cases = [
      (507, '{}', 'gymiau_storage_full'),
      (400, '{"code":"StorageQuotaExceeded"}', 'gymiau_storage_full'),
      (413, '{}', 'gymiau_media_too_large'),
    ];
    for (final (status, errorBody, code) in cases) {
      final transport = MockClient((request) async {
        if (request.url.path.contains('/storage/')) {
          return http.Response(errorBody, status);
        }
        final body = jsonDecode(request.body) as Map;
        expect(body['operation'], 'reserve');
        return http.Response(receipt(), 200);
      });
      addTearDown(transport.close);
      final cloud = MiauCloud(transport, persistSession: false)
        ..session = session();
      await expectLater(
        GymiauPosts(cloud).publish(
          user: user,
          draftId: draft,
          image: Uint8List.fromList([1, 2, 3]),
          archive: Uint8List.fromList([1, 2, 3]),
          mime: 'image/png',
          caption: 'Teste',
        ),
        throwsA(isA<CloudFailure>().having((e) => e.code, 'code', code)),
      );
    }
  });

  test('already published workout is not uploaded again', () async {
    var requests = 0;
    final transport = MockClient((request) async {
      requests++;
      expect(request.url.path, '/rest/v1/rpc/gymiau_post_action');
      return http.Response(receipt(published: true), 200);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    final result = await GymiauPosts(cloud).publish(
      user: user,
      draftId: draft,
      image: Uint8List.fromList([1]),
      archive: Uint8List.fromList([1, 2, 3]),
      mime: 'image/png',
      caption: '',
      sessionId: 'record-1',
    );
    expect(result.published, isTrue);
    expect(requests, 1);
  });

  test('invalid image fails before contacting server', () async {
    final transport = MockClient(
      (_) async => throw StateError('Unexpected request'),
    );
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    await expectLater(
      GymiauPosts(cloud).publish(
        user: user,
        draftId: draft,
        image: Uint8List(0),
        archive: Uint8List.fromList([1, 2, 3]),
        mime: 'image/png',
        caption: '',
      ),
      throwsA(isA<CloudFailure>()),
    );
  });
}
