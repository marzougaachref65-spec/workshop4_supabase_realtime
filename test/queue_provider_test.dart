import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workshop4_supabase_realtime/models/client.dart';
import 'package:workshop4_supabase_realtime/providers/queue_provider.dart';

import 'fake_queue_store.dart';

Client _client(
  String id,
  String name, {
  DateTime? createdAt,
}) {
  return Client(
    id: id,
    name: name,
    createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
  );
}

Future<QueueProvider> _createProvider(FakeQueueStore store) async {
  final provider = QueueProvider(store: store);
  await provider.initialized;
  return provider;
}

void main() {
  test('loads clients from the store and clears the loading state', () async {
    final store = FakeQueueStore(clients: [_client('a', 'Alice')]);
    final provider = QueueProvider(store: store);
    addTearDown(provider.dispose);

    await provider.initialized;

    expect(store.fetchCalls, 1);
    expect(provider.isLoading, isFalse);
    expect(provider.clients.single.name, 'Alice');
    expect(provider.currentClient?.name, 'Alice');
    expect(provider.error, isNull);
  });

  test('shows a generic error when loading clients fails', () async {
    final store = FakeQueueStore()..fetchError = StateError('offline');
    final provider = QueueProvider(store: store);
    addTearDown(provider.dispose);

    await provider.initialized;

    expect(provider.isLoading, isFalse);
    expect(provider.clients, isEmpty);
    expect(provider.error, 'Unable to load clients.');
  });

  test('adds a client and updates the local queue', () async {
    final store = FakeQueueStore();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final added = await provider.addClient('  Alice  ');

    expect(added, isTrue);
    expect(store.insertCalls, 1);
    expect(store.clients.single.name, 'Alice');
    expect(provider.clients.single.name, 'Alice');
    expect(provider.isAdding, isFalse);
    expect(provider.error, isNull);
  });

  test('keeps the client out of the queue when add fails', () async {
    final store = FakeQueueStore()
      ..insertError = const PostgrestException(
        message: 'permission denied for table clients',
        code: '42501',
        details: 'missing grant',
        hint: 'grant access',
      );
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final added = await provider.addClient('Alice');

    expect(added, isFalse);
    expect(provider.clients, isEmpty);
    expect(provider.isAdding, isFalse);
    expect(provider.error, contains('Unable to add client.'));
    expect(provider.error, contains('[42501]'));
    expect(provider.error, contains('permission denied for table clients'));
    expect(provider.error, contains('missing grant'));
    expect(provider.error, contains('grant access'));
  });

  test('prevents a second add while the first add is pending', () async {
    final store = FakeQueueStore()..insertGate = Completer<void>();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final firstAdd = provider.addClient('Alice');
    await Future<void>.delayed(Duration.zero);

    expect(provider.isAdding, isTrue);
    expect(provider.isBusy, isTrue);

    final secondAdd = await provider.addClient('Bob');
    expect(secondAdd, isFalse);
    expect(store.insertCalls, 1);

    store.insertGate!.complete();
    expect(await firstAdd, isTrue);

    expect(provider.clients.single.name, 'Alice');
    expect(provider.isAdding, isFalse);
  });

  test('removes a client and updates the local queue', () async {
    final store = FakeQueueStore(clients: [_client('a', 'Alice')]);
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final removed = await provider.removeClient('a');

    expect(removed, isTrue);
    expect(store.deleteCalls, 1);
    expect(store.clients, isEmpty);
    expect(provider.clients, isEmpty);
    expect(provider.isDeleting('a'), isFalse);
    expect(provider.error, isNull);
  });

  test('keeps the client in the queue when delete fails', () async {
    final store = FakeQueueStore(clients: [_client('a', 'Alice')])
      ..deleteError = const PostgrestException(
        message: 'delete failed',
        code: '23503',
      );
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final removed = await provider.removeClient('a');

    expect(removed, isFalse);
    expect(provider.clients.single.id, 'a');
    expect(provider.isDeleting('a'), isFalse);
    expect(provider.error, contains('Unable to remove client.'));
    expect(provider.error, contains('[23503]'));
    expect(provider.error, contains('delete failed'));
  });

  test('prevents a second delete while the first delete is pending', () async {
    final store = FakeQueueStore(
      clients: [_client('a', 'Alice'), _client('b', 'Bob')],
    )..deleteGate = Completer<void>();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final firstDelete = provider.removeClient('a');
    await Future<void>.delayed(Duration.zero);

    expect(provider.isDeleting('a'), isTrue);
    expect(provider.isBusy, isTrue);

    final secondDelete = await provider.removeClient('b');
    expect(secondDelete, isFalse);
    expect(store.deleteCalls, 1);

    store.deleteGate!.complete();
    expect(await firstDelete, isTrue);

    expect(provider.clients.single.id, 'b');
    expect(provider.isBusy, isFalse);
  });

  test('moves to the next client by removing the current head', () async {
    final store = FakeQueueStore(
      clients: [
        _client('a', 'Alice', createdAt: DateTime.utc(2026, 1, 1)),
        _client('b', 'Bob', createdAt: DateTime.utc(2026, 1, 2)),
      ],
    );
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    expect(provider.currentClient?.id, 'a');

    final moved = await provider.moveToNextClient();

    expect(moved, isTrue);
    expect(store.deleteCalls, 1);
    expect(store.clients.single.id, 'b');
    expect(provider.currentClient?.id, 'b');
  });

  test('keeps the queue unchanged when moving to the next client fails',
      () async {
    final store = FakeQueueStore(
      clients: [
        _client('a', 'Alice', createdAt: DateTime.utc(2026, 1, 1)),
        _client('b', 'Bob', createdAt: DateTime.utc(2026, 1, 2)),
      ],
    )..deleteError = const PostgrestException(message: 'move failed');
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    final moved = await provider.moveToNextClient();

    expect(moved, isFalse);
    expect(provider.currentClient?.id, 'a');
    expect(provider.clients.map((client) => client.id), ['a', 'b']);
    expect(provider.error, contains('Unable to remove client.'));
    expect(provider.error, contains('move failed'));
  });

  test('applies realtime insert and delete callbacks', () async {
    final store = FakeQueueStore();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    store.emitInsert(_client('a', 'Alice'));
    expect(provider.clients.single.name, 'Alice');

    store.emitDelete('a');
    expect(provider.clients, isEmpty);
  });

  test('returns false when trying to move an empty queue', () async {
    final provider = await _createProvider(FakeQueueStore());
    addTearDown(provider.dispose);

    expect(await provider.moveToNextClient(), isFalse);
    expect(provider.error, isNull);
  });

  test('disposes the store when the provider is disposed', () async {
    final store = FakeQueueStore();
    final provider = await _createProvider(store);

    provider.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(store.disposed, isTrue);
  });
}
