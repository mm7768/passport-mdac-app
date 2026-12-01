import 'package:flutter/material.dart';

class VisitPassLaunchChoice {
  const VisitPassLaunchChoice({
    required this.confirmed,
    this.scheduledFor,
  });

  final bool confirmed;
  final DateTime? scheduledFor;
}

String formatScheduleDateTime(DateTime dateTime) {
  final local = dateTime.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}

String formatScheduleShort(DateTime dateTime) {
  final local = dateTime.toLocal();
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$m-$d $hh:$mm';
}

String formatScheduleCountdown(DateTime dateTime) {
  final diff = dateTime.toLocal().difference(DateTime.now());
  if (diff.inSeconds <= 30) return '即将触发执行';
  if (diff.inMinutes < 60) return '约 ${diff.inMinutes} 分钟后';
  final hours = diff.inHours;
  final mins = diff.inMinutes % 60;
  if (hours < 24) {
    return mins > 0 ? '约 $hours 小时 $mins 分钟后' : '约 $hours 小时后';
  }
  final days = diff.inDays;
  final remHours = hours % 24;
  return remHours > 0 ? '约 $days 天 $remHours 小时后' : '约 $days 天后';
}

DateTime defaultTomorrowMorning({int hour = 7, int minute = 0}) {
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
  return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, hour, minute);
}

Future<VisitPassLaunchChoice?> showVisitPassLaunchDialog(
  BuildContext context, {
  required int count,
}) {
  return showDialog<VisitPassLaunchChoice>(
    context: context,
    builder: (ctx) => _VisitPassScheduleDialog(
      title: '启动 Check Visit Pass',
      subtitle: '将为已选 $count 位客户执行 Visit Pass 自动查询（自动填表、滑块验证并保存截图）。',
      allowImmediateToggle: true,
      initialDateTime: defaultTomorrowMorning(hour: 7),
    ),
  );
}

Future<DateTime?> showRescheduleVisitPassDialog(
  BuildContext context, {
  required DateTime initialDateTime,
  required int count,
}) async {
  final choice = await showDialog<VisitPassLaunchChoice>(
    context: context,
    builder: (ctx) => _VisitPassScheduleDialog(
      title: '修改预约时间',
      subtitle: '当前预约批次共包含 $count 本护照，修改后将在新时间由电脑 Worker 自动执行。',
      allowImmediateToggle: false,
      initialDateTime: initialDateTime.toLocal().isAfter(DateTime.now())
          ? initialDateTime.toLocal()
          : defaultTomorrowMorning(hour: 7),
    ),
  );
  if (choice == null || !choice.confirmed) return null;
  return choice.scheduledFor;
}

class _VisitPassScheduleDialog extends StatefulWidget {
  const _VisitPassScheduleDialog({
    required this.title,
    required this.subtitle,
    required this.allowImmediateToggle,
    required this.initialDateTime,
  });

  final String title;
  final String subtitle;
  final bool allowImmediateToggle;
  final DateTime initialDateTime;

  @override
  State<_VisitPassScheduleDialog> createState() => _VisitPassScheduleDialogState();
}

class _VisitPassScheduleDialogState extends State<_VisitPassScheduleDialog> {
  late bool _isScheduled;
  late DateTime _selectedDateTime;

  @override
  void initState() {
    super.initState();
    _isScheduled = !widget.allowImmediateToggle;
    _selectedDateTime = widget.initialDateTime;
  }

  bool get _isValidFutureTime =>
      !_isScheduled || _selectedDateTime.isAfter(DateTime.now().add(const Duration(seconds: 30)));

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final maxDate = today.add(const Duration(days: 30));
    final initial = _selectedDateTime.isBefore(today)
        ? today
        : (_selectedDateTime.isAfter(maxDate) ? maxDate : _selectedDateTime);
    final picked = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: maxDate,
      initialDate: initial,
      helpText: '选择预约执行日期',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _selectedDateTime.hour,
        _selectedDateTime.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _selectedDateTime.hour,
        minute: _selectedDateTime.minute,
      ),
      helpText: '选择预约执行时间（24 小时制）',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDateTime = DateTime(
        _selectedDateTime.year,
        _selectedDateTime.month,
        _selectedDateTime.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dateLabel =
        '${_selectedDateTime.year}-${_selectedDateTime.month.toString().padLeft(2, '0')}-${_selectedDateTime.day.toString().padLeft(2, '0')}';
    final timeLabel =
        '${_selectedDateTime.hour.toString().padLeft(2, '0')}:${_selectedDateTime.minute.toString().padLeft(2, '0')}';

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            _isScheduled ? Icons.schedule_rounded : Icons.badge_outlined,
            color: const Color(0xFF0F766E),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(widget.title, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.subtitle,
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
            if (widget.allowImmediateToggle) ...[
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _isScheduled = false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: !_isScheduled ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '立即执行',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: !_isScheduled ? FontWeight.w700 : FontWeight.w500,
                              color: !_isScheduled
                                  ? const Color(0xFF0F766E)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _isScheduled = true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: _isScheduled ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '预约定时',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _isScheduled ? FontWeight.w700 : FontWeight.w500,
                              color: _isScheduled
                                  ? const Color(0xFF0F766E)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_isScheduled) ...[
              const SizedBox(height: 14),
              const Text(
                '快捷时间',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('明早 07:00', style: TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _selectedDateTime = defaultTomorrowMorning(hour: 7),
                    ),
                  ),
                  ActionChip(
                    label: const Text('明早 08:00', style: TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _selectedDateTime = defaultTomorrowMorning(hour: 8),
                    ),
                  ),
                  ActionChip(
                    label: const Text('明早 09:00', style: TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _selectedDateTime = defaultTomorrowMorning(hour: 9),
                    ),
                  ),
                  ActionChip(
                    label: const Text('1 小时后', style: TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final next = DateTime.now().add(const Duration(hours: 1));
                      setState(
                        () => _selectedDateTime = DateTime(
                          next.year,
                          next.month,
                          next.day,
                          next.hour,
                          next.minute,
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                '自定义日期与时间',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 15),
                      label: Text(dateLabel, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: OutlinedButton.icon(
                      onPressed: _pickTime,
                      icon: const Icon(Icons.access_time_rounded, size: 15),
                      label: Text(timeLabel, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: _isValidFutureTime
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _isValidFutureTime
                        ? const Color(0xFFA7F3D0)
                        : const Color(0xFFFECACA),
                  ),
                ),
                child: Text(
                  _isValidFutureTime
                      ? '将在 ${formatScheduleDateTime(_selectedDateTime)} 自动执行（${formatScheduleCountdown(_selectedDateTime)}）。预约期间如需对这些护照执行其他任务，可在「任务」页先取消预约。'
                      : '请选择晚于当前的时间（至少 1 分钟后）。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: _isValidFutureTime
                        ? const Color(0xFF065F46)
                        : colorScheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _isValidFutureTime
              ? () => Navigator.pop(
                    context,
                    VisitPassLaunchChoice(
                      confirmed: true,
                      scheduledFor: _isScheduled ? _selectedDateTime : null,
                    ),
                  )
              : null,
          icon: Icon(
            _isScheduled ? Icons.schedule_send_rounded : Icons.rocket_launch_rounded,
            size: 16,
          ),
          label: Text(
            _isScheduled
                ? (widget.allowImmediateToggle
                    ? '确认预约 (${formatScheduleShort(_selectedDateTime)})'
                    : '保存新时间')
                : '确认并立即排队',
          ),
        ),
      ],
    );
  }
}
