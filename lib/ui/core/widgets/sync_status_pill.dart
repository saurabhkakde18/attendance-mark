import 'package:flutter/material.dart';

import '../../../data/services/sync_service.dart';
import '../theme/app_theme.dart';

/// Displays live network + offline queue sync status and triggers manual sync on tap.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({super.key, required this.syncService});

  final SyncService syncService;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: syncService,
      builder: (context, _) {
        final online = syncService.isOnline;
        final pending = syncService.pendingCount;
        final syncing = syncService.isSyncing;

        final Color color;
        final String label;
        final IconData icon;

        if (syncing) {
          color = AppTheme.todayHighlight;
          label = 'Syncing...';
          icon = Icons.sync;
        } else if (!online) {
          color = AppTheme.holidayOrange;
          label = pending > 0 ? 'Offline ($pending queued)' : 'Offline';
          icon = Icons.cloud_off_outlined;
        } else if (pending > 0) {
          color = AppTheme.paidLeaveBlue;
          label = 'Sync $pending';
          icon = Icons.cloud_upload_outlined;
        } else {
          color = AppTheme.greenAccent;
          label = 'Synced';
          icon = Icons.cloud_done_outlined;
        }

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            final res = await syncService.syncNow();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(res.message)),
              );
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
