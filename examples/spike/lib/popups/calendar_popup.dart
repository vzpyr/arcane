import 'package:flutter/material.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/glass_card.dart';

class CalendarPopup extends StatefulWidget {
  final VoidCallback onClose;

  const CalendarPopup({super.key, required this.onClose});

  @override
  State<CalendarPopup> createState() => _CalendarPopupState();
}

class _CalendarPopupState extends State<CalendarPopup> {
  DateTime _selectedDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;

        return Material(
          type: MaterialType.transparency,
          child: Container(
            width: 360,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ShellTheme.bgDark.withValues(alpha: 0.95),
              borderRadius: ShellTheme.radiusLg,
              border: Border.all(color: ShellTheme.borderLight, width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xAA000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
                BoxShadow(
                  color: Color(0x2289B4FA),
                  blurRadius: 16,
                  offset: Offset(0, 0),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_month,
                        size: 16, color: ShellTheme.accentSecondary),
                    const SizedBox(width: 8),
                    Text(
                      _formatMonthYear(_selectedDate),
                      style: const TextStyle(
                        color: ShellTheme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.chevron_left, size: 18),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      color: ShellTheme.textMuted,
                      onPressed: () {
                        setState(() {
                          _selectedDate = DateTime(
                              _selectedDate.year, _selectedDate.month - 1, 1);
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.chevron_right, size: 18),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      color: ShellTheme.textMuted,
                      onPressed: () {
                        setState(() {
                          _selectedDate = DateTime(
                              _selectedDate.year, _selectedDate.month + 1, 1);
                        });
                      },
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      color: ShellTheme.textMuted,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children:
                      const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'].map((d) {
                    return SizedBox(
                      width: 38,
                      child: Text(
                        d,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: ShellTheme.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                _buildCalendarGrid(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.notifications_active_outlined,
                        size: 15, color: ShellTheme.accentPink),
                    const SizedBox(width: 6),
                    const Text(
                      'Notifications',
                      style: TextStyle(
                        color: ShellTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (state.notifications.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: ShellTheme.accentPink.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${state.notifications.length}',
                          style: const TextStyle(
                            color: ShellTheme.accentPink,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (state.notifications.isNotEmpty)
                      GestureDetector(
                        onTap: state.clearAllNotifications,
                        child: Text(
                          'Clear All',
                          style: TextStyle(
                            color: ShellTheme.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: state.notifications.isEmpty
                      ? Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            decoration: BoxDecoration(
                              color: ShellTheme.bgSurface,
                              borderRadius: ShellTheme.radiusMd,
                            ),
                            child: const Center(
                              child: Text(
                                'No new notifications',
                                style: TextStyle(
                                    color: ShellTheme.textMuted, fontSize: 11),
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.zero,
                          itemCount: state.notifications.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final notif = state.notifications[index];
                            return GlassCard(
                              padding: const EdgeInsets.all(8),
                              borderRadius: ShellTheme.radiusSm,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: notif.iconColor
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(notif.icon,
                                        size: 14, color: notif.iconColor),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              notif.title,
                                              style: const TextStyle(
                                                color: ShellTheme.textPrimary,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const Spacer(),
                                            Text(
                                              notif.timeAgo,
                                              style: const TextStyle(
                                                color: ShellTheme.textMuted,
                                                fontSize: 9,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          notif.message,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: ShellTheme.textSecondary,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  GestureDetector(
                                    onTap: () =>
                                        state.dismissNotification(notif.id),
                                    child: const Icon(Icons.close,
                                        size: 12, color: ShellTheme.textMuted),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCalendarGrid() {
    final now = DateTime.now();
    final firstDayOfMonth =
        DateTime(_selectedDate.year, _selectedDate.month, 1);
    final daysInMonth =
        DateTime(_selectedDate.year, _selectedDate.month + 1, 0).day;
    final startingWeekday = (firstDayOfMonth.weekday - 1) % 7;

    final List<Widget> dayWidgets = [];

    for (int i = 0; i < startingWeekday; i++) {
      dayWidgets.add(const SizedBox(width: 38, height: 28));
    }

    for (int day = 1; day <= daysInMonth; day++) {
      final isToday = day == now.day &&
          _selectedDate.month == now.month &&
          _selectedDate.year == now.year;
      final hasEvent = (day == 19 || day == 24 || day == 5);

      dayWidgets.add(
        Container(
          width: 38,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? ShellTheme.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  color: isToday ? ShellTheme.bgDark : ShellTheme.textPrimary,
                  fontSize: 11,
                  fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              if (hasEvent && !isToday)
                Positioned(
                  bottom: 2,
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ShellTheme.accentSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      spacing: (328 - (38 * 7)) / 6,
      runSpacing: 4,
      children: dayWidgets,
    );
  }

  String _formatMonthYear(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December'
    ];
    return '${months[date.month - 1]} ${date.year}';
  }
}
