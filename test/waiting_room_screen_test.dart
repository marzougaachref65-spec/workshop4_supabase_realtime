import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workshop4_supabase_realtime/models/client.dart';
import 'package:workshop4_supabase_realtime/providers/queue_provider.dart';
import 'package:workshop4_supabase_realtime/screens/waiting_room_screen.dart';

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

Future<void> _pumpScreen(
  WidgetTester tester,
  QueueProvider provider,
) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<QueueProvider>.value(
      value: provider,
      child: const MaterialApp(home: WaitingRoomScreen()),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('renders the empty waiting room', (tester) async {
    final provider = await _createProvider(FakeQueueStore());
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    expect(find.text('Local Waiting Room'), findsOneWidget);
    expect(find.text('Clients in Queue: 0'), findsOneWidget);
    expect(find.text('No clients in the queue.'), findsOneWidget);
    expect(find.byIcon(Icons.delete), findsNothing);

    final addButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Add Client'),
    );
    expect(addButton.onPressed, isNotNull);

    final nextButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Next Client'),
    );
    expect(nextButton.onPressed, isNull);
  });

  testWidgets('adds a client and clears the name field on success',
      (tester) async {
    final store = FakeQueueStore();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    await tester.enterText(find.byType(TextField), 'Alice');
    await tester.tap(find.text('Add Client'));
    await tester.pumpAndSettle();

    final nameField = tester.widget<TextField>(find.byType(TextField));
    expect(nameField.controller?.text, isEmpty);
    expect(store.insertCalls, 1);
    expect(find.text('Clients in Queue: 1'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
  });

  testWidgets('keeps the name field when add fails and shows the error',
      (tester) async {
    final store = FakeQueueStore()
      ..insertError = const PostgrestException(
        message: 'permission denied for table clients',
        code: '42501',
      );
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    await tester.enterText(find.byType(TextField), 'Alice');
    await tester.tap(find.text('Add Client'));
    await tester.pumpAndSettle();

    final nameField = tester.widget<TextField>(find.byType(TextField));
    expect(nameField.controller?.text, 'Alice');
    expect(find.text('Clients in Queue: 0'), findsOneWidget);
    expect(find.textContaining('Unable to add client.'), findsOneWidget);
    expect(find.textContaining('permission denied for table clients'),
        findsOneWidget);

    final addButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Add Client'),
    );
    expect(addButton.onPressed, isNotNull);
  });

  testWidgets('disables add while an add is pending', (tester) async {
    final store = FakeQueueStore()..insertGate = Completer<void>();
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    await tester.enterText(find.byType(TextField), 'Alice');
    await tester.tap(find.text('Add Client'));
    await tester.pump();

    final addButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Adding...'),
    );
    expect(addButton.onPressed, isNull);

    store.insertGate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Add Client'), findsOneWidget);
  });

  testWidgets('removes a client from the list', (tester) async {
    final store = FakeQueueStore(clients: [_client('a', 'Alice')]);
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    expect(find.text('Alice'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();

    expect(store.deleteCalls, 1);
    expect(find.text('Alice'), findsNothing);
    expect(find.text('No clients in the queue.'), findsOneWidget);
  });

  testWidgets('moves to the next client', (tester) async {
    final store = FakeQueueStore(
      clients: [
        _client('a', 'Alice', createdAt: DateTime.utc(2026, 1, 1)),
        _client('b', 'Bob', createdAt: DateTime.utc(2026, 1, 2)),
      ],
    );
    final provider = await _createProvider(store);
    addTearDown(provider.dispose);

    await _pumpScreen(tester, provider);

    await tester.tap(find.text('Next Client'));
    await tester.pumpAndSettle();

    expect(store.deleteCalls, 1);
    expect(find.text('Alice'), findsNothing);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Clients in Queue: 1'), findsOneWidget);
  });
}
