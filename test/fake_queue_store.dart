import 'dart:async';

import 'package:workshop4_supabase_realtime/models/client.dart';
import 'package:workshop4_supabase_realtime/providers/queue_provider.dart';

class FakeQueueStore implements QueueStore {
  FakeQueueStore({List<Client>? clients}) : clients = clients ?? <Client>[];

  final List<Client> clients;
  Object? fetchError;
  Object? insertError;
  Object? deleteError;
  Completer<void>? insertGate;
  Completer<void>? deleteGate;
  int fetchCalls = 0;
  int insertCalls = 0;
  int deleteCalls = 0;
  bool disposed = false;

  void Function(Client client)? _onInsert;
  void Function(String id)? _onDelete;

  @override
  Future<List<Client>> fetchClients() async {
    fetchCalls++;
    final error = fetchError;
    if (error != null) {
      throw error;
    }
    return List<Client>.of(clients);
  }

  @override
  Future<void> insertClient(Client client) async {
    insertCalls++;
    final gate = insertGate;
    if (gate != null) {
      await gate.future;
    }
    final error = insertError;
    if (error != null) {
      throw error;
    }
    clients.add(client);
  }

  @override
  Future<void> deleteClient(String id) async {
    deleteCalls++;
    final gate = deleteGate;
    if (gate != null) {
      await gate.future;
    }
    final error = deleteError;
    if (error != null) {
      throw error;
    }
    clients.removeWhere((client) => client.id == id);
  }

  @override
  void subscribe({
    required void Function(Client client) onInsert,
    required void Function(String id) onDelete,
  }) {
    _onInsert = onInsert;
    _onDelete = onDelete;
  }

  void emitInsert(Client client) {
    _onInsert?.call(client);
  }

  void emitDelete(String id) {
    _onDelete?.call(id);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}
