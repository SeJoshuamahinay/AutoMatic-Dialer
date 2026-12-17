import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:lenderly_dialer/commons/models/loan_models.dart';
import 'package:lenderly_dialer/commons/widgets/loan_card_actions_menu.dart';

/// Stateless card for a single loan record in a bucket list.
/// Extracted so Flutter can skip rebuilds for unchanged items.
class BucketLoanCard extends StatelessWidget {
  final DialerLoanRecord record;
  final Color accent;
  final VoidCallback onViewDetails;
  final VoidCallback onFollowUp;
  final VoidCallback? onCallPhone;
  final VoidCallback? onCallMobile;
  final VoidCallback? onSendMessageBorrower;
  final VoidCallback? onSendMessageCoMaker;

  const BucketLoanCard({
    super.key,
    required this.record,
    required this.accent,
    required this.onViewDetails,
    required this.onFollowUp,
    this.onCallPhone,
    this.onCallMobile,
    this.onSendMessageBorrower,
    this.onSendMessageCoMaker,
  });

  static final _amtFmt = NumberFormat('#,##0.00', 'en_PH');

  String _fAmt(String? raw) {
    if (raw == null || raw.isEmpty) return '₱0.00';
    final clean = raw.replaceAll(',', '');
    final v = double.tryParse(clean);
    if (v == null) return '₱$raw';
    return '₱${_amtFmt.format(v)}';
  }

  String _fDate(String? raw) {
    if (raw == null || raw.isEmpty) return '—';
    try {
      return DateFormat('MMM d, yyyy').format(DateTime.parse(raw));
    } catch (_) {
      return raw;
    }
  }

  static const _green = Color(0xFF16A34A);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);

  /// "JUAN DELA CRUZ" -> "Juan Dela Cruz"
  static String _titleCase(String s) => s
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (parts.isEmpty) return '?';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  /// Amber under 30 days, orange under 90, red at 90+.
  static Color _severity(int days) => days >= 90
      ? const Color(0xFFDC2626)
      : days >= 30
      ? const Color(0xFFEA580C)
      : const Color(0xFFD97706);

  /// Both numbers present: let the agent pick who to call. Otherwise dial the one available.
  void _call(BuildContext context) {
    if (onCallPhone == null || onCallMobile == null) {
      (onCallPhone ?? onCallMobile)?.call();
      return;
    }
    final r = record;
    final coMaker = [
      (r.coMakerName ?? '').trim(),
      (r.coMakerPhone ?? '').trim(),
    ].where((s) => s.isNotEmpty).join(' — ');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.phone, color: _green),
              title: const Text('Call borrower'),
              subtitle: Text(
                [
                  _titleCase(r.fullName),
                  (r.hasPhone ? r.phone : r.mobile) ?? '',
                ].where((s) => s.isNotEmpty).join(' — '),
              ),
              onTap: () {
                Navigator.pop(sheet);
                onCallPhone!();
              },
            ),
            ListTile(
              leading: const Icon(Icons.phone_android, color: _green),
              title: const Text('Call co-maker'),
              subtitle: coMaker.isEmpty ? null : Text(coMaker),
              onTap: () {
                Navigator.pop(sheet);
                onCallMobile!();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = record;
    final dialable = onCallPhone != null || onCallMobile != null;
    final subject = (r.lastLafuSubject ?? '').trim();
    final sev = _severity(r.arrearsDays);
    final subline = [
      r.accountNumber,
      if ((r.borrowerCity ?? '').isNotEmpty) r.borrowerCity!,
    ].join(' · ');

    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onViewDetails,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: accent.withValues(alpha: 0.12),
                    child: Text(
                      _initials(r.fullName),
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _titleCase(r.fullName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: _muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _fAmt(r.outstandingBalance),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Outstanding',
                          style: TextStyle(fontSize: 12, color: _muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _pill('${r.arrearsDays} days overdue', sev, Icons.schedule),
                  _pill(
                    'Due ${_fDate(r.earliestDue)}',
                    _muted,
                    Icons.calendar_today_outlined,
                  ),
                  if (!dialable)
                    _pill('No phone', _muted, Icons.phone_disabled_outlined),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    r.lastLafuDate != null
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    size: 16,
                    color: r.lastLafuDate != null ? _green : _muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      r.lastLafuDate != null
                          ? 'Last follow-up ${_fDate(r.lastLafuDate)}'
                                '${subject.isNotEmpty ? ' · $subject' : ''}'
                          : 'No follow-up yet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: r.lastLafuDate != null
                            ? const Color(0xFF334155)
                            : _muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: dialable ? () => _call(context) : null,
                      icon: const Icon(Icons.phone, size: 18),
                      label: Text(
                        onCallPhone == null && onCallMobile != null
                            ? 'Call co-maker'
                            : 'Call',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onFollowUp,
                      icon: const Icon(Icons.edit_note, size: 20),
                      label: const Text('Follow-up'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _ink,
                        minimumSize: const Size.fromHeight(44),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  LoanCardActionsMenu(
                    themeColor: accent,
                    secondaryColor: _green,
                    onViewDetails: onViewDetails,
                    onFollowUp: onFollowUp,
                    onCallPhone: onCallPhone,
                    borrowerPhone: r.hasPhone ? r.phone : r.mobile,
                    onCallMobile: onCallMobile,
                    coMakerName: r.coMakerName,
                    coMakerPhone: r.coMakerPhone,
                    onSendMessageBorrower: onSendMessageBorrower,
                    onSendMessageCoMaker: onSendMessageCoMaker,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    // Swipe right = call, swipe left = follow-up (like Gmail/Outlook row actions).
    return RepaintBoundary(
      child: Dismissible(
        key: ValueKey('swipe-${r.loanId}'),
        direction: dialable
            ? DismissDirection.horizontal
            : DismissDirection.endToStart,
        dismissThresholds: const {
          DismissDirection.startToEnd: 0.3,
          DismissDirection.endToStart: 0.3,
        },
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.startToEnd) {
            _call(context);
          } else {
            onFollowUp();
          }
          return false; // action only, never remove the row
        },
        background: _swipeBg(_green, Icons.phone, 'Call', Alignment.centerLeft),
        secondaryBackground: _swipeBg(
          const Color(0xFF334155),
          Icons.edit_note,
          'Follow-up',
          Alignment.centerRight,
        ),
        child: card,
      ),
    );
  }

  Widget _pill(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _swipeBg(Color color, IconData icon, String label, Alignment align) {
    return Container(
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}
