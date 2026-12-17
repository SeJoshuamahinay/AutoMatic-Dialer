import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:intl/intl.dart';
import 'package:lenderly_dialer/blocs/bucket_list/bucket_list_bloc.dart';
import 'package:lenderly_dialer/blocs/bucket_list/bucket_list_event.dart';
import 'package:lenderly_dialer/blocs/bucket_list/bucket_list_state.dart';
import 'package:lenderly_dialer/commons/models/loan_models.dart';
import 'package:lenderly_dialer/commons/services/accounts_bucket_service.dart';
import 'package:lenderly_dialer/commons/services/call_log_service.dart';
import 'package:lenderly_dialer/commons/services/shared_prefs_storage_service.dart';
import 'package:lenderly_dialer/commons/widgets/bucket_loan_card.dart';
import 'package:lenderly_dialer/views/chat_template_picker_view.dart';
import 'package:lenderly_dialer/views/follow_up_form_view.dart';
import 'package:lenderly_dialer/views/loan_detail_view.dart';

// Same palette as DashboardView so the tabs read as one app.
const _kHeader = Color(0xFF0F3D3E);
const _kBackground = Color(0xFFF3F7FC);
const _kTextMuted = Color(0xFF64748B);

/// One list screen for every account bucket (frontend, hardcore).
class BucketListView extends StatelessWidget {
  /// Sent to the API as-is: 'frontend' or 'hardcore'.
  final String bucket;
  final String title;
  final String subtitle;
  final Color accent;

  const BucketListView({
    super.key,
    required this.bucket,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  const BucketListView.frontend({super.key})
    : bucket = 'frontend',
      title = 'Frontend Bucket',
      subtitle = 'Early intervention accounts',
      accent = const Color(0xFF2563EB);

  const BucketListView.hardcore({super.key})
    : bucket = 'hardcore',
      title = 'Hardcore Bucket',
      subtitle = 'High-priority overdue accounts',
      accent = const Color(0xFFDC2626);

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => BucketListBloc(),
      child: _BucketListBody(config: this),
    );
  }
}

enum _Filter { all, dialable, noFollowUp, over90 }

extension on _Filter {
  String get label => switch (this) {
    _Filter.all => 'All',
    _Filter.dialable => 'Has phone',
    _Filter.noFollowUp => 'No follow-up',
    _Filter.over90 => '90+ days',
  };

  bool test(DialerLoanRecord r) => switch (this) {
    _Filter.all => true,
    _Filter.dialable => r.hasValidPhone,
    _Filter.noFollowUp => r.lastLafuDate == null,
    _Filter.over90 => r.arrearsDays >= 90,
  };
}

class _BucketListBody extends StatefulWidget {
  final BucketListView config;
  const _BucketListBody({required this.config});

  @override
  State<_BucketListBody> createState() => _BucketListBodyState();
}

class _BucketListBodyState extends State<_BucketListBody> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final CallLogService _callLogService = CallLogService();
  Timer? _searchDebounce;
  _Filter _filter = _Filter.all;

  BucketListView get _cfg => widget.config;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onSearchChanged);
    _loadInitial();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final session = await SharedPrefsStorageService.getUserSession();
    if (!mounted) return;
    context.read<BucketListBloc>().add(
      BucketListLoad(
        bucket: _cfg.bucket,
        userId: session?.userId.toString() ?? '0',
      ),
    );
  }

  void _loadMore() =>
      context.read<BucketListBloc>().add(const BucketListLoadMore());

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 500), () {
      context.read<BucketListBloc>().add(
        BucketListSearch(_searchController.text),
      );
    });
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _openLoanDetail(DialerLoanRecord r) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => LoanDetailView(loanId: r.loanId)));
  }

  Future<void> _openFollowUp(DialerLoanRecord r) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Opening follow-up form…'),
        duration: Duration(seconds: 10),
        behavior: SnackBarBehavior.floating,
      ),
    );
    try {
      final borrowerId =
          r.borrowerId ??
          await AccountsBucketService.getBorrowerIdForLoan(r.loanId);
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      final result = await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FollowUpFormView(
            loanId: r.loanId,
            borrowerId: borrowerId,
            borrowerName: r.fullName,
          ),
        ),
      );
      if (result == true && mounted) _loadInitial();
    } catch (e) {
      debugPrint('[BucketListView] follow-up open failed: $e');
      if (!mounted) return;
      _showError('Could not open the follow-up form. Please try again.');
    }
  }

  Future<void> _makePhoneCall(
    String phone,
    String name, {
    required int loanId,
    int? borrowerId,
  }) async {
    if (!mounted) return;
    try {
      await Future.delayed(const Duration(milliseconds: 100));
      final called = await FlutterPhoneDirectCaller.callNumber(phone);
      if (called == true) {
        await _logManualCall(loanId: loanId, borrowerId: borrowerId);
      }
      if (!mounted) return;
      if (called == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Calling $name at $phone'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        _showError('Unable to call $phone');
      }
    } catch (e) {
      debugPrint('[BucketListView] call failed: $e');
      if (mounted) _showError('Call could not be started. Please try again.');
    }
  }

  void _openSendMessage(DialerLoanRecord r, {String? phone, String? name}) {
    final borrowerId = r.borrowerId;
    if (borrowerId == null) {
      _showError('Borrower ID missing for this record.');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatTemplatePickerView(
          loanId: r.loanId,
          borrowerId: borrowerId,
          borrowerName: name ?? r.fullName,
          borrowerPhone: phone ?? r.primaryPhone,
        ),
      ),
    );
  }

  Future<void> _logManualCall({required int loanId, int? borrowerId}) async {
    try {
      final session = await SharedPrefsStorageService.getUserSession();
      if (session == null) return;
      final resolvedBorrowerId =
          borrowerId ??
          await AccountsBucketService.getBorrowerIdForLoan(loanId);
      await _callLogService.createRemoteCallLog(
        userId: session.userId,
        borrowerId: resolvedBorrowerId,
        loanId: loanId,
        timeRendered: DateTime.now(),
        callStatus: 'called',
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BucketListBloc, BucketListState>(
      builder: (context, state) {
        final loaded = state is BucketListLoaded ? state : null;
        // Teal behind the status bar so the pinned search never sits under it.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            backgroundColor: _kHeader,
            body: SafeArea(
              bottom: false,
              child: ColoredBox(
                color: _kBackground,
                child: RefreshIndicator(
                  onRefresh: _loadInitial,
                  color: _cfg.accent,
                  edgeOffset: 180,
                  child: CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      _buildAppBar(loaded),
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _PinnedHeader(
                          height: 116,
                          child: _buildSearchAndFilters(loaded),
                        ),
                      ),
                      ..._buildBody(state),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAppBar(BucketListLoaded? loaded) {
    final count = loaded == null
        ? _cfg.subtitle
        : '${NumberFormat.decimalPattern().format(loaded.totalCount)} accounts · ${_cfg.subtitle}';
    return SliverAppBar(
      floating: true,
      snap: true,
      backgroundColor: _kHeader,
      foregroundColor: Colors.white,
      toolbarHeight: 64,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _cfg.title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
          Text(
            count,
            style: const TextStyle(fontSize: 13, color: Color(0xFFCBD5E1)),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters(BucketListLoaded? loaded) {
    final hasQuery = (loaded?.searchQuery ?? '').isNotEmpty;
    return Container(
      color: _kBackground,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 15),
            decoration: InputDecoration(
              hintText: 'Search name or account number',
              prefixIcon: const Icon(Icons.search, color: _kTextMuted),
              suffixIcon: hasQuery
                  ? IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close, color: _kTextMuted),
                      onPressed: () {
                        _searchController.clear();
                        context.read<BucketListBloc>().add(
                          const BucketListSearch(''),
                        );
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(color: _cfg.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _Filter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = _Filter.values[i];
                final selected = f == _filter;
                return ChoiceChip(
                  label: Text(f.label),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _filter = f),
                  selectedColor: _cfg.accent.withValues(alpha: 0.12),
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: selected ? _cfg.accent : const Color(0xFFE2E8F0),
                  ),
                  labelStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? _cfg.accent : const Color(0xFF334155),
                  ),
                  shape: const StadiumBorder(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBody(BucketListState state) {
    if (state is BucketListInitial || state is BucketListLoading) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          sliver: SliverList.separated(
            itemCount: 6,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, _) => const _SkeletonCard(),
          ),
        ),
      ];
    }

    if (state is BucketListError) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _Message(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load accounts',
            body: state.message,
            action: FilledButton.icon(
              onPressed: _loadInitial,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
              style: FilledButton.styleFrom(backgroundColor: _cfg.accent),
            ),
          ),
        ),
      ];
    }

    final s = state as BucketListLoaded;
    // shortcut: filters apply to pages already loaded, move to API params if buckets grow past a few pages.
    final records = s.records.where(_filter.test).toList();

    if (records.isEmpty && !s.hasMore) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _Message(
            icon: s.searchQuery.isNotEmpty
                ? Icons.search_off
                : Icons.inbox_outlined,
            title: s.searchQuery.isNotEmpty
                ? 'No matches for "${s.searchQuery}"'
                : _filter == _Filter.all
                ? 'No ${_cfg.bucket} accounts'
                : 'No accounts match "${_filter.label}"',
            body: 'Pull down to refresh.',
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        sliver: SliverList.separated(
          itemCount: records.length + (s.hasMore || s.isLoadingMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (i == records.length) return _buildFooter(s);
            final r = records[i];
            return BucketLoanCard(
              key: ValueKey(r.loanId),
              record: r,
              accent: _cfg.accent,
              onViewDetails: () => _openLoanDetail(r),
              onFollowUp: () => _openFollowUp(r),
              onCallPhone: (r.hasPhone || r.hasMobile)
                  ? () => _makePhoneCall(
                      r.hasPhone ? r.phone! : r.mobile!,
                      r.fullName,
                      loanId: r.loanId,
                      borrowerId: r.borrowerId,
                    )
                  : null,
              onCallMobile: r.hasCoMakerPhone
                  ? () => _makePhoneCall(
                      r.coMakerPhone!,
                      r.coMakerName ?? r.fullName,
                      loanId: r.loanId,
                      borrowerId: r.borrowerId,
                    )
                  : null,
              onSendMessageBorrower: (r.hasPhone || r.hasMobile)
                  ? () => _openSendMessage(
                      r,
                      phone: r.hasPhone ? r.phone : r.mobile,
                      name: r.fullName,
                    )
                  : null,
              onSendMessageCoMaker: r.hasCoMakerPhone
                  ? () => _openSendMessage(
                      r,
                      phone: r.coMakerPhone,
                      name: r.coMakerName ?? r.fullName,
                    )
                  : null,
            );
          },
        ),
      ),
    ];
  }

  Widget _buildFooter(BucketListLoaded s) {
    if (s.isLoadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _cfg.accent,
            ),
          ),
        ),
      );
    }
    // A short filtered list may never scroll, so offer an explicit button.
    return Center(
      child: TextButton(
        onPressed: _loadMore,
        child: Text('Load more', style: TextStyle(color: _cfg.accent)),
      ),
    );
  }
}

class _PinnedHeader extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;
  _PinnedHeader({required this.height, required this.child});

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      Material(color: _kBackground, elevation: overlaps ? 1 : 0, child: child);

  @override
  bool shouldRebuild(_PinnedHeader old) => true;
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 56, color: const Color(0xFF94A3B8)),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: _kTextMuted),
          ),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 22,
                backgroundColor: Color(0xFFE2E8F0),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(160, 14),
                    const SizedBox(height: 8),
                    bar(100, 12),
                  ],
                ),
              ),
              bar(70, 14),
            ],
          ),
          const SizedBox(height: 16),
          bar(120, 24),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: bar(double.infinity, 40)),
              const SizedBox(width: 10),
              Expanded(child: bar(double.infinity, 40)),
            ],
          ),
        ],
      ),
    );
  }
}
