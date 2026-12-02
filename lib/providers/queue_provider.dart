import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../models/client.dart';

abstract interface class QueueStore {
  Future<List<Client>> fetchClients();

  Future<void> insertClient(Client client);

  Future<void> deleteClient(String id);

  void subscribe({
    required void Function(Client client) onInsert,
    required void Function(String id) onDelete,
  });

  Future<void> dispose();
}

class QueueProvider extends ChangeNotifier {
  QueueProvider({supabase.SupabaseClient? client, QueueStore? store})
      : _store = store ??
            _SupabaseQueueStore(
              client ?? supabase.Supabase.instance.client,
            ) {
    _initialization = _initialize();
  }

  final QueueStore _store;
  final List<Client> _clients = <Client>[];
  final Set<String> _deletedDuringFetch = <String>{};
  final Set<String> _deletingIds = <String>{};

  late final Future<void> _initialization;
  bool _isAdding = false;
  bool _isFetching = false;
  bool _isLoading = true;
  bool _disposed = false;
  String? _error;

  List<Client> get clients => List<Client>.unmodifiable(_clients);
  Client? get currentClient => _clients.isEmpty ? null : _clients.first;
  bool get isLoading => _isLoading;
  bool get isAdding => _isAdding;
  bool get isBusy => _isAdding || _deletingIds.isNotEmpty;
  bool isDeleting(String id) => _deletingIds.contains(id);
  String? get error => _error;
  Future<void> get initialized => _initialization;

  Future<void> _initialize() async {
    try {
      _store.subscribe(onInsert: _handleInsert, onDelete: _handleDelete);
      await _fetchClients();
    } catch (_) {
      _error = 'Unable to load clients.';
    } finally {
      _isLoading = false;
      _notifySafely();
    }
  }

  Future<void> _fetchClients() async {
    _isFetching = true;
    _deletedDuringFetch.clear();

    try {
      final rows = await _store.fetchClients();

      final merged = <String, Client>{
        for (final client in _clients) client.id: client,
      };

      for (final client in rows) {
        if (_deletedDuringFetch.contains(client.id)) {
          continue;
        }
        merged[client.id] = client;
      }

      _clients
        ..clear()
        ..addAll(merged.values);
      _sortClients();
      _error = null;
      _notifySafely();
    } finally {
      _isFetching = false;
      _deletedDuringFetch.clear();
    }
  }

  void _handleInsert(Client client) {
    _upsertClient(client);
    _error = null;
    _notifySafely();
  }

  void _handleDelete(String id) {
    if (_isFetching) {
      _deletedDuringFetch.add(id);
    }
    _removeClientById(id);
    _notifySafely();
  }

  Future<bool> addClient(String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || isBusy) {
      return false;
    }

    final client = Client(
      id: _newId(),
      name: trimmedName,
      createdAt: DateTime.now().toUtc(),
    );

    _isAdding = true;
    _notifySafely();

    try {
      await _store.insertClient(client);
      _upsertClient(client);
      _error = null;
      return true;
    } catch (error) {
      _error = _describeError(error, 'Unable to add client.');
      return false;
    } finally {
      _isAdding = false;
      _notifySafely();
    }
  }

  Future<bool> removeClient(String id) async {
    if (isBusy) {
      return false;
    }

    _deletingIds.add(id);
    _notifySafely();

    try {
      await _store.deleteClient(id);
      _removeClientById(id);
      _error = null;
      return true;
    } catch (error) {
      _error = _describeError(error, 'Unable to remove client.');
      return false;
    } finally {
      _deletingIds.remove(id);
      _notifySafely();
    }
  }

  Future<bool> moveToNextClient() async {
    final current = currentClient;
    if (current == null) {
      return false;
    }
    return removeClient(current.id);
  }

  String _newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  String _describeError(Object error, String fallback) {
    if (error is supabase.PostgrestException) {
      final code = error.code?.trim();
      final message = error.message.trim();
      final details = error.details?.toString().trim();
      final hint = error.hint?.toString().trim();
      final parts = <String>[
        if (code != null && code.isNotEmpty) '[$code]',
        if (message.isNotEmpty) message,
        if (details != null && details.isNotEmpty) details,
        if (hint != null && hint.isNotEmpty) hint,
      ];
      if (parts.isNotEmpty) {
        return '$fallback ${parts.join(' ')}';
      }
    }
    return '$fallback ${error.toString()}';
  }

  void _upsertClient(Client client) {
    final index = _clients.indexWhere((existing) => existing.id == client.id);
    if (index == -1) {
      _clients.add(client);
    } else {
      _clients[index] = client;
    }
    _sortClients();
  }

  void _removeClientById(String id) {
    _clients.removeWhere((client) => client.id == id);
  }

  void _sortClients() {
    _clients.sort((a, b) {
      final createdAtOrder = a.createdAt.compareTo(b.createdAt);
      return createdAtOrder != 0 ? createdAtOrder : a.id.compareTo(b.id);
    });
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_store.dispose().catchError((_) {}));
    super.dispose();
  }
}

class _SupabaseQueueStore implements QueueStore {
  _SupabaseQueueStore(this._client);

  final supabase.SupabaseClient _client;
  supabase.RealtimeChannel? _channel;

  @override
  Future<List<Client>> fetchClients() async {
    final rows = await _client
        .from('clients')
        .select()
        .order('created_at', ascending: true);

    return [
      for (final row in rows)
        Client.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  Future<void> insertClient(Client client) async {
    await _client.from('clients').insert(client.toJson());
  }

  @override
  Future<void> deleteClient(String id) async {
    await _client.from('clients').delete().eq('id', id);
  }

  @override
  void subscribe({
    required void Function(Client client) onInsert,
    required void Function(String id) onDelete,
  }) {
    final channel = _client.channel('public:clients');
    _channel = channel;

    channel
        .onPostgresChanges(
          event: supabase.PostgresChangeEvent.insert,
          schema: 'public',
          table: 'clients',
          callback: (payload) {
            try {
              onInsert(Client.fromJson(payload.newRecord));
            } catch (_) {
              return;
            }
          },
        )
        .onPostgresChanges(
          event: supabase.PostgresChangeEvent.delete,
          schema: 'public',
          table: 'clients',
          callback: (payload) {
            final id = payload.oldRecord['id'];
            if (id is String) {
              onDelete(id);
            }
          },
        )
        .subscribe();
  }

  @override
  Future<void> dispose() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await _client.removeChannel(channel);
      } catch (_) {
        return;
      }
    }
  }
}
