import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/queue_provider.dart';

class WaitingRoomScreen extends StatefulWidget {
  const WaitingRoomScreen({super.key});

  @override
  State<WaitingRoomScreen> createState() => _WaitingRoomScreenState();
}

class _WaitingRoomScreenState extends State<WaitingRoomScreen> {
  final TextEditingController _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _addClient() async {
    final provider = context.read<QueueProvider>();
    if (provider.isBusy) {
      return;
    }

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }

    final added = await provider.addClient(name);
    if (!mounted) {
      return;
    }
    if (added) {
      _nameController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Local Waiting Room')),
      body: Consumer<QueueProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Loading clients...'),
                ],
              ),
            );
          }

          final isBusy = provider.isBusy;
          final currentClient = provider.currentClient;
          final isMovingNext =
              currentClient != null && provider.isDeleting(currentClient.id);

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _nameController,
                  enabled: !isBusy,
                  decoration: const InputDecoration(
                    hintText: 'Client Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: isBusy ? null : () => unawaited(_addClient()),
                  icon: provider.isAdding
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add),
                  label: Text(provider.isAdding ? 'Adding...' : 'Add Client'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Clients in Queue: ${provider.clients.length}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (provider.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      provider.error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: provider.clients.isEmpty
                      ? const Center(child: Text('No clients in the queue.'))
                      : ListView.builder(
                          itemCount: provider.clients.length,
                          itemBuilder: (context, index) {
                            final client = provider.clients[index];
                            final isDeleting = provider.isDeleting(client.id);
                            return ListTile(
                              leading: CircleAvatar(
                                child: Text('${index + 1}'),
                              ),
                              title: Text(client.name),
                              trailing: IconButton(
                                icon: isDeleting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.delete),
                                tooltip: isDeleting
                                    ? 'Deleting client'
                                    : 'Delete client',
                                onPressed: isBusy
                                    ? null
                                    : () => unawaited(
                                          provider.removeClient(client.id),
                                        ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: currentClient == null || isBusy
                      ? null
                      : () => unawaited(provider.moveToNextClient()),
                  icon: isMovingNext
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.skip_next),
                  label: Text(isMovingNext ? 'Moving...' : 'Next Client'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
